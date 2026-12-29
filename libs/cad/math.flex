import "compute-math.flex";
import "../../lib/bytes.flex";
import "../../lib/lowering.flex";
import "../../lib/f64.flex";
import "json/tree.flex";
import "monolith/support.flex";
// Native CAD arithmetic. Coordinates are integer nanometres; normals use 1e9.
// Model input/output uses millimetres. Scalar arithmetic is shared by all CAD compute modes.
lowering cg_root_bits "f64.sqrt" "native-x86_64";
// Only a native host can install this pointer. No program or model
// needs a dynamic clock. Portable builds keep the ordinary syscall.
global cg_clock=0;
global cg_timespec=0;
global cg_error=0;
global cg_work=0;
global cg_deadline=0;
global cg_work_limit=2000000;
global cg_triangle_limit=10000;
global cg_vertex_limit=16000;
fn cg_now() {
    if cg_clock {
        let p=cg_timespec;
        // clock_gettime(CLOCK_MONOTONIC, &ts) returns a C int.
        if !(ffi_call(cg_clock,1,p,0,0,0,0)&4294967295) {
            return load64(p)*1000+load64(p+8)/1000000;
        }
    }
    return m_now();
}
fn cg_begin() {
    cg_error=0;
    cg_work=0;
    cg_work_limit=2000000;
    cg_triangle_limit=10000;
    cg_vertex_limit=16000;
    cg_deadline=cg_now()+1500;
    return 0;
}
// Budgets apply to one evaluation. Only a selected project item or an
// explicit imperative entry point can request the additional work.
fn cg_mesh_budget(name,smooth) {
    if m_eq(name,"large") {
        cg_work_limit=40000000;cg_triangle_limit=100000;cg_vertex_limit=65536;
        if smooth {cg_triangle_limit=131072;}
        cg_deadline=cg_now()+15000;
    }else if m_eq(name,"xl") {
        cg_work_limit=100000000;cg_triangle_limit=1048576;cg_vertex_limit=524288;
        cg_deadline=cg_now()+30000;
    }else if m_len(name) && !m_eq(name,"default") {return cg_fail("Choose a default, large or xl mesh budget");}
    if smooth && cg_vertex_limit<65536 {cg_vertex_limit=65536;}
    return 1;
}
fn cg_fail(message) {
    if !cg_error {
        cg_error=message;
    }
    return 0;
}
// Charge bounded loops once per block without skipping a deadline check.
fn cg_due() {
    if cg_now()>cg_deadline {
        return cg_fail("Geometry build exceeded its time budget");
    }
    return !cg_error;
}
fn cg_charge(n) {
    let old=cg_work;cg_work=old+n;
    if cg_work>cg_work_limit {
        return cg_fail("Geometry work limit exceeded; reduce segments or split the design");
    }
    if (cg_work>>8)!=(old>>8) {return cg_due();}
    return !cg_error;
}
fn cg_step() {
    cg_work=cg_work+1;
    if cg_work>cg_work_limit {
        return cg_fail("Geometry work limit exceeded; reduce segments or split the design");
    }
    if !(cg_work&255) {return cg_due();}
    return !cg_error;
}
// Reclaim only temporary allocations above a saved cursor. Never
// discard a diagnostic, which can refer to an arena-allocated string.
fn cg_release(mark) {
    if !cg_error {m_reset(load64(mark));m_restore(mark);}
    return 0;
}
fn cg_zero_words(n) {
    let data=m_take(n*8);let p=data;let end=data+n*8;
    while p+32<=end {
        store64(p,0);store64(p+8,0);store64(p+16,0);store64(p+24,0);p=p+32;
    }
    while p<end {store64(p,0);p=p+8;}
    return data;
}
// Arrays hold length, capacity, data and an optional tag. A shape may
// retain packed mesh storage. A clipped vertex ring retains a plane point.
// Reserve an exact number of entries for short rings. cg_push still checks
// the current limit and grows the array for polygons split more than once.
fn cg_reserve(n) {
    let a=m_take(32+n*8);store64(a,0);store64(a+8,n);store64(a+16,a+32);store64(a+24,0);return a;
}
fn cg_int(n) {
    if n<0 {
        return m_cat("-",m_int(-n));
    }
    return m_int(n);
}
fn cg_abs(n) {
    if n<0 {
        return -n;
    }
    return n;
}
// Normalize the positive integer into a binary64 significand, dropping
// at most ten low bits. The rounded root differs from the true root
// by less than 1e-6 even at the signed word limit. Check the neighbouring
// integers with exact products, guarding the largest representable square.
fn cg_root_bits(bits) {return f64_sqrt(bits);}
fn cg_sqrt(n) {
    if n<=0 {return 0;}
    if native_lowering_active() {
        let k=word_high_bit(n);let sig=0;
        if k>52 {sig=n>>(k-52);}else {sig=n<<(52-k);}
        let bits=cg_root_bits(((k+1022)<<52)+sig);
        let x=((bits&4503599627370495)|4503599627370496)>>(1075-(bits>>52));
        if x>3037000499 || x*x>n {return x-1;}
        if x<3037000499 && (x+1)*(x+1)<=n {return x+1;}
        return x;
    }
    // Start at the power of two just above the root. Integer Newton
    // iteration descends to floor(sqrt(n)) without a binary64 conversion
    // or an overflowing square, even at the signed word limit.
    let bits=n;let shift=1;
    if bits>=4294967296 {bits=bits>>32;shift=shift+16;}
    if bits>=65536 {bits=bits>>16;shift=shift+8;}
    if bits>=256 {bits=bits>>8;shift=shift+4;}
    if bits>=16 {bits=bits>>4;shift=shift+2;}
    if bits>=4 {shift=shift+1;}
    let x=1<<shift;let y=(x+n/x)>>1;
    while y<x {x=y;y=(x+n/x)>>1;}
    return x;
}
fn cg_array() {
    let a=m_take(32);store64(a+24,0);
    store64(a,0);
    store64(a+8,0);
    store64(a+16,0);
    return a;
}
fn cg_count(a) {
    if !a {
        return 0;
    }
    return load64(a);
}
fn cg_at(a,i) {
    if !a || i<0 || i>=load64(a) {
        return 0;
    }
    return load64(load64(a+16)+i*8);
}
fn cg_grow(a,n) {
    let size=n*2;if size<8 {size=8;}
    let data=m_take(size*8);
    if n {bytes_copy(data,load64(a+16),n*8);}
    store64(a+8,size);store64(a+16,data);
    return 0;
}
fn cg_push_limit(a,item,limit) {
    if !cg_step() || !item {return 0;}
    let n=load64(a);
    if n>=limit {return cg_fail("Geometry polygon/vertex limit exceeded");}
    if n==load64(a+8) {cg_grow(a,n);}
    store64(a+24,0);store64(load64(a+16)+n*8,item);
    store64(a,n+1);
    return item;
}
fn cg_push(a,item) {return cg_push_limit(a,item,cg_vertex_limit);}
// A closed triangular surface can have twice as many faces as points.
// Face lists and face queues must not consume the vertex-count allowance.
fn cg_push_face(a,item) {
    let limit=cg_vertex_limit;if limit<cg_triangle_limit {limit=cg_triangle_limit;}
    return cg_push_limit(a,item,limit);
}
fn cg_join(a,b) {
    let i=0;
    while i<cg_count(b) && !cg_error {
        cg_push(a,cg_at(b,i));
        i=i+1;
    }
    return a;
}
fn cg_join_faces(a,b) {
    let i=0;
    while i<cg_count(b) && !cg_error {
        cg_push_face(a,cg_at(b,i));i=i+1;
    }
    return a;
}
fn cg_v(x,y,z) {
    let p=m_take(24);
    store64(p,x);
    store64(p+8,y);
    store64(p+16,z);
    return p;
}
fn cg_sub(a,b) {
    return cg_v(load64(a)-load64(b),load64(a+8)-load64(b+8),load64(a+16)-load64(b+16));
}
fn cg_distance2(a,b) {
    let x=load64(a)-load64(b);let y=load64(a+8)-load64(b+8);let z=load64(a+16)-load64(b+16);
    if cg_abs(x)>1000000000 || cg_abs(y)>1000000000 || cg_abs(z)>1000000000 {
        return 0x3fffffffffffffff;
    }
    return x*x+y*y+z*z;
}
fn cg_distance(a,b) {
    let x=f64_from_i64(load64(a)-load64(b));
    let y=f64_from_i64(load64(a+8)-load64(b+8));
    let z=f64_from_i64(load64(a+16)-load64(b+16));
    return f64_to_i64_round(f64_sqrt(f64_add(f64_mul(x,x),f64_add(f64_mul(y,y),f64_mul(z,z)))));
}
fn cg_cross(a,b) {
    let ax=load64(a);let ay=load64(a+8);let az=load64(a+16);
    let bx=load64(b);let by=load64(b+8);let bz=load64(b+16);
    let ma=cg_abs(ax);
    if cg_abs(ay)>ma {ma=cg_abs(ay);}
    if cg_abs(az)>ma {ma=cg_abs(az);}
    let mb=cg_abs(bx);
    if cg_abs(by)>mb {mb=cg_abs(by);}
    if cg_abs(bz)>mb {mb=cg_abs(bz);}
    if ma>1000000000 {let da=ma/1000000000+1;ax=ax/da;ay=ay/da;az=az/da;}
    if mb>1000000000 {let db=mb/1000000000+1;bx=bx/db;by=by/db;bz=bz/db;}
    return cg_v(ay*bz-az*by,az*bx-ax*bz,ax*by-ay*bx);
}
fn cg_dot(a,b) {
    let ax=load64(a);let ay=load64(a+8);let az=load64(a+16);
    let bx=load64(b);let by=load64(b+8);let bz=load64(b+16);
    if cg_abs(ax)<=1000000000 && cg_abs(ay)<=1000000000 && cg_abs(az)<=1000000000
        && cg_abs(bx)<=1000000000 && cg_abs(by)<=1000000000 && cg_abs(bz)<=1000000000 {
        return (ax*bx+ay*by+az*bz)/1000000000;
    }
    let dot=f64_add(f64_mul(f64_from_i64(ax),f64_from_i64(bx)),
            f64_add(f64_mul(f64_from_i64(ay),f64_from_i64(by)),
                    f64_mul(f64_from_i64(az),f64_from_i64(bz))));
    return f64_to_i64_round(f64_div(dot,f64_from_i64(1000000000)));
}
fn cg_normal(a) {return cg_normal_xyz(load64(a),load64(a+8),load64(a+16));}
// Consume cross-product components directly. Only the resulting unit
// vector needs an arena allocation, even for an oblique triangle.
fn cg_normal_xyz(nx,ny,nz) {
    if !nx && !ny {
        if nz>0 {return cg_v(0,0,1000000000);}
        if nz<0 {return cg_v(0,0,-1000000000);}
        return 0;
    }
    if !nx && !nz {
        if ny>0 {return cg_v(0,1000000000,0);}
        return cg_v(0,-1000000000,0);
    }
    if !ny && !nz {
        if nx>0 {return cg_v(1000000000,0,0);}
        return cg_v(-1000000000,0,0);
    }
    let largest=cg_abs(nx);
    if cg_abs(ny)>largest {largest=cg_abs(ny);}
    if cg_abs(nz)>largest {largest=cg_abs(nz);}
    let divisor=largest/1000000000+1;
    let x=nx/divisor;let y=ny/divisor;let z=nz/divisor;
    let length=cg_sqrt(x*x+y*y+z*z);
    if !length {return 0;}
    return cg_v(x*1000000000/length,y*1000000000/length,z*1000000000/length);
}
// Compute a supporting plane without allocating three temporary vectors.
// Cross products for metre-scale edges use the scaled general path.
fn cg_triangle_normal(a,b,c) {
    let ux=load64(b)-load64(a);let uy=load64(b+8)-load64(a+8);let uz=load64(b+16)-load64(a+16);
    let vx=load64(c)-load64(a);let vy=load64(c+8)-load64(a+8);let vz=load64(c+16)-load64(a+16);
    let extent=cg_abs(ux);
    if cg_abs(uy)>extent {extent=cg_abs(uy);}
    if cg_abs(uz)>extent {extent=cg_abs(uz);}
    if cg_abs(vx)>extent {extent=cg_abs(vx);}
    if cg_abs(vy)>extent {extent=cg_abs(vy);}
    if cg_abs(vz)>extent {extent=cg_abs(vz);}
    if extent>1000000000 {
        return cg_normal(cg_cross(cg_v(ux,uy,uz),cg_v(vx,vy,vz)));
    }
    let nx=uy*vz-uz*vy;let ny=uz*vx-ux*vz;let nz=ux*vy-uy*vx;
    let limit=extent*4;
    if cg_abs(nx)<=limit && cg_abs(ny)<=limit && cg_abs(nz)<=limit {return 0;}
    return cg_normal_xyz(nx,ny,nz);
}
fn cg_poly(vertices) {
    if cg_error || cg_count(vertices)<3 {return 0;}
    let data=load64(vertices+16);let a=load64(data);let i=2;
    while i<load64(vertices) {
        let n=cg_triangle_normal(a,load64(data+i*8-8),load64(data+i*8));
        if n {return cg_v(vertices,n,cg_dot(n,a));}
        i=i+1;
    }
    return 0;
}
fn cg_face(out,a,b,c,d) {
    let n=3;if d {n=4;}
    if n>cg_vertex_limit {return cg_fail("Geometry polygon/vertex limit exceeded");}
    if !cg_charge(n) {return 0;}
    let vertices=cg_reserve(n);store64(vertices,n);
    store64(vertices+32,a);store64(vertices+40,b);store64(vertices+48,c);
    if d {store64(vertices+56,d);}
    cg_push_face(out,cg_poly(vertices));
    return 0;
}
fn cg_flip(poly) {
    let old=load64(poly);let count=load64(old);
    if !cg_charge(count) {return 0;}
    let vertices=cg_reserve(count);store64(vertices,count);
    let at=vertices+32;let source=load64(old+16);let i=count;
    while i {i=i-1;store64(at,load64(source+i*8));at=at+8;}
    store64(vertices+24,load64(old+24));
    let n=load64(poly+8);
    store64(poly,vertices);
    store64(poly+8,cg_v(-load64(n),-load64(n+8),-load64(n+16)));
    store64(poly+16,-load64(poly+16));
    return 0;
}
fn cg_copy(polys) {
    let out=cg_reserve(cg_count(polys));
    let i=0;
    while i<cg_count(polys) && !cg_error {
        let old=cg_at(polys,i);
        let p=m_take(24);
        store64(p,load64(old));
        store64(p+8,load64(old+8));
        store64(p+16,load64(old+16));
        cg_push_face(out,p);
        i=i+1;
    }
    return out;
}
fn cg_number(value) {return cg_number_bounded(value,5000);}
fn cg_number_bounded(value,limit) {
    if j_kind(value)==1 {
        let n=j_value(value);
        if n< -limit || n>limit {
            cg_fail(m_cat("CAD dimensions and coordinates must be within +/-",m_cat(m_int(limit)," mm")));
            return 0;
        }
        return n*1000000;
    }
    if j_kind(value)!=6 {
        cg_fail("CAD dimensions must be finite millimetre numbers");
        return 0;
    }
    let text=j_value(value);
    let at=0;
    let sign=1;
    if load8(text)==45 {
        sign=-1;
        at=1;
    }
    let n=0;
    while load8(text+at)>=48 && load8(text+at)<=57 {
        n=n*10+load8(text+at)-48;
        at=at+1;
        if n>limit {
            cg_fail(m_cat("CAD dimension exceeds ",m_cat(m_int(limit)," mm")));
            return 0;
        }
    }
    n=n*1000000;
    if load8(text+at)==46 {
        at=at+1;
        let scale=100000;
        while load8(text+at)>=48 && load8(text+at)<=57 {
            if scale {
                n=n+(load8(text+at)-48)*scale;
                scale=scale/10;
            }
            else if load8(text+at)!=48 {
                cg_fail("CAD dimensions support up to six decimal places in mm");
                return 0;
            }
            at=at+1;
        }
    }
    if load8(text+at) || n>limit*1000000 {
        cg_fail(m_cat("Use decimal CAD dimensions within +/-",m_cat(m_int(limit)," mm; exponent notation is unsupported")));
        return 0;
    }
    return sign*n;
}
fn cg_vector(value,optional) {
    if !value && optional {
        return cg_v(0,0,0);
    }
    if j_kind(value)!=3 || cg_j_count(value)!=3 {
        cg_fail("Expected three numbers for size, position or rotation");
        return cg_v(0,0,0);
    }
    let p=load64(value+16);
    let x=cg_number(p);
    p=load64(p+24);
    let y=cg_number(p);
    p=load64(p+24);
    let z=cg_number(p);
    return cg_v(x,y,z);
}
// A CAD decimal fits in 24 bytes including sign and terminator. Emit the
// fixed six-digit fraction in one word for the common integral case.
fn cg_format_nm(buffer,n) {
    let p=buffer+16;let negative=n<0;
    if !negative {n= -n;}
    let whole=n/1000000;let fraction=whole*1000000-n;
    store64(p,0x003030303030302e);
    if fraction {
        let q=fraction/1000;let r=fraction-q*1000;
        store8(p+1,48+q/100);store8(p+2,48+(q/10)%10);store8(p+3,48+q%10);
        store8(p+4,48+r/100);store8(p+5,48+(r/10)%10);store8(p+6,48+r%10);
    }
    p=p-1;store8(p,48-whole%10);whole=whole/10;
    while whole {p=p-1;store8(p,48-whole%10);whole=whole/10;}
    if negative {p=p-1;store8(p,45);}
    return p;
}
fn cg_decimal(n) {return cg_format_nm(m_take(24),n);}
fn cg_json_number(n) {
    return j_new(6,cg_decimal(n));
}
// Owned output arrays retain a tail outside the standard 40-byte JSON header.
// Only pass arrays created here; parsed document arrays remain ordinary JSON.
fn cg_json_array() {
    return j_new(3,0);
}
// Copy the node links directly. Formatting a dense edit as intermediate
// JSON would couple the model size to the UI response buffer. Strings,
// decimal spellings and field names are immutable.
fn cg_json_copy(src) {
    if !src {return 0;}
    let dest=j_new(j_kind(src),j_value(src));let p=load64(src+16);
    while p {
        j_add(dest,load64(p+32),cg_json_copy(p));p=load64(p+24);
    }
    return dest;
}
fn cg_json_push(array,value) {
    store64(value+32,0);let tail=load64(array+40);
    if tail {store64(tail+24,value);}else {store64(array+16,value);}
    store64(array+40,value);return value;
}
// Volume uses micrometre coordinates to keep the determinant within i64.
// Displayed volumes are approximate to 0.001 mm3 per triangle.
fn cg_volume(a,b,c) {
    let ax=load64(a)/1000;
    let ay=load64(a+8)/1000;
    let az=load64(a+16)/1000;
    let bx=load64(b)/1000;
    let by=load64(b+8)/1000;
    let bz=load64(b+16)/1000;
    let cx=load64(c)/1000;
    let cy=load64(c+8)/1000;
    let cz=load64(c+16)/1000;
    return (ax*(by*cz-bz*cy)+ay*(bz*cx-bx*cz)+az*(bx*cy-by*cx))/6000000;
}
fn cg_j_count(rows) {
    if !rows {
        return 0;
    }
    let count=0;
    let p=load64(rows+16);
    while p {
        count=count+1;
        p=load64(p+24);
    }
    return count;
}
fn cg_j_set(row,key,value) {
    let p=j_get(row,key);
    if p {
        store64(p,j_kind(value));
        store64(p+8,j_value(value));
        store64(p+16,load64(value+16));
        store64(p+40,load64(value+40));
        return row;
    }
    j_add(row,key,value);
    return row;
}
fn cg_j_text(row,key,value) {
    return cg_j_set(row,key,j_text(value));
}
fn cg_j_int(row,key,value) {
    return cg_j_set(row,key,j_number(value));
}
