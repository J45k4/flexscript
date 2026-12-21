import "base.flex";

// Element +0..24 corner pointers, +32 material, +40 arity, +48 reference
// volume, +56 shell thickness (0 for solids), +64 surviving mass,
// +72 phase/topology (0 FEM, 1 rigid shard, 2 melt bead, 3 vapor).
// +80 specific enthalpy, +88 T, +96 liquid fraction, +104 pending joules,
// +112 equivalent plastic strain, +120 damage, +128 symmetric plastic strain,
// +176 second Piola stress (xx yy zz xy yz zx), +224 four shape gradients,
// +320 adjacent elements opposite each vertex, +352 fragment, +360 sum G,
// +368 minimum altitude, +376 current stiffness factor, +384 von Mises stress,
// +392 full surface area, +400 local fracture strength multiplier,
// +408 exposed reference area (updated only when topology changes).
fn fem_arity(e) { return load64(e+40); }
fn fem_corner(e,i) {
    if i<0 || i>=fem_arity(e) { return 0; }
    return load64(e+i*8);
}
fn fem_neighbor(e,i) {
    if i<0 || i>=fem_arity(e) { return 0; }
    return load64(e+320+i*8);
}
fn fem_volume(e) { return load64(e+48); }
fn fem_remaining(e) { return load64(e+64); }
fn fem_state(e) { return load64(e+72); }
fn fem_energy(e) { return f64_mul(load64(e+64),load64(e+80)); }
fn fem_temperature(e) { return load64(e+88); }
fn fem_liquid(e) { return load64(e+96); }
fn fem_plastic_strain(e) { return load64(e+112); }
fn fem_damage(e) { return load64(e+120); }
fn fem_stress(e) { return e+176; }
fn fem_mises(e) { return load64(e+384); }
fn fem_fragment(e) { return load64(e+352); }
fn fem_strength(e,multiplier) {
    if !fem_positive(multiplier) { return 0; }
    store64(e+400,multiplier); return 1;
}
fn fem_node_valid(w,p) {
    let i=p-load64(w);
    return i>=0 && i<160*fem_node_count(w) && i%160==0;
}
fn fem_element_valid(w,e) {
    let i=e-load64(w+24);
    return i>=0 && i<416*fem_element_count(w) && i%416==0;
}
fn fem_material_valid(w,m) {
    let i=m-load64(w+320);
    return i>=0 && i<192*load64(w+328) && i%192==0;
}
fn fem_lump(e,sign) {
    let n=fem_arity(e);
    let per=f64_div(fem_remaining(e),fem_i(n));
    if sign<0 { per=fem_neg(per); }
    let i=0;
    while i<n {
        let p=load64(e+i*8);
        store64(p+144,load64(p+144)+sign);
        fem_acc(p+96,per); fem_inverse(p);
        i=i+1;
    }
    return 0;
}

// Barycentric gradients in reference space. The shell's first material
// direction follows AB. Its second direction lies in the ABC rest plane.
fn fem_build_element(w,a,b,c,d,thickness,m) {
    let k=fem_element_count(w);
    if load64(w+120) || k>=load64(w+40) || !fem_material_valid(w,m) ||
       !fem_node_valid(w,a) || !fem_node_valid(w,b) || !fem_node_valid(w,c) ||
       (d && !fem_node_valid(w,d)) { return 0; }
    let e=fem_zero(load64(w+24)+k*416,416);
    let s=load64(w+104);
    let u=fem_diff(s,b+72,a+72);
    let v=fem_diff(s+24,c+72,a+72);
    let cross=fem_cross(s+48,u,v);
    let ga=e+224; let gb=ga+24; let gc=gb+24; let gd=gc+24;
    let vol=0; let n=3;
    if d {
        n=4;
        let z=fem_diff(s+72,d+72,a+72);
        let det=fem_dot(cross,z);
        if !fem_positive(f64_magnitude(det)) { return 0; }
        let inv=f64_div(fem_one(),det);
        fem_scale(gb,fem_cross(gb,v,z),inv);
        fem_scale(gc,fem_cross(gc,z,u),inv);
        fem_scale(gd,cross,inv);
        vol=f64_div(f64_magnitude(det),0x4018000000000000);
    } else {
        let area2=fem_length(cross);
        let len=fem_length(u);
        if !fem_positive(area2) || !fem_positive(len) { return 0; }
        fem_vec(gb,f64_div(fem_one(),len),fem_neg(f64_div(fem_dot(u,v),f64_mul(len,area2))),0);
        fem_vec(gc,0,f64_div(len,area2),0);
        vol=fem_half(f64_mul(area2,thickness));
    }
    fem_axpy(ga,fem_neg(fem_one()),gb);
    fem_axpy(ga,fem_neg(fem_one()),gc);
    if d { fem_axpy(ga,fem_neg(fem_one()),gd); }
    let invAltitude=0; let surface=0; let i=0;
    while i<n {
        let norm=fem_length(ga+i*24);
        if !fem_positive(norm) { return 0; }
        invAltitude=fem_max(invAltitude,norm);
        surface=f64_add(surface,f64_mul(f64_mul(vol,fem_i(n-1)),norm));
        i=i+1;
    }
    if !d { surface=f64_add(surface,f64_div(fem_twice(vol),thickness)); }
    let mass=f64_mul(vol,load64(m));
    if !fem_positive(mass) || !fem_positive(surface) { return 0; }
    store64(e,a); store64(e+8,b); store64(e+16,c); store64(e+24,d);
    store64(e+32,m); store64(e+40,n); store64(e+48,vol);
    store64(e+56,thickness); store64(e+64,mass);
    store64(e+80,f64_mul(load64(m+88),load64(m+96))); store64(e+88,load64(m+96));
    store64(e+368,f64_div(fem_one(),invAltitude)); store64(e+376,fem_one());
    store64(e+392,surface); store64(e+400,fem_one());
    store64(m+176,1); store64(w+32,k+1);
    fem_lump(e,1);
    return e;
}
fn fem_add_shell(w,a,b,c,thickness,m) {
    if !fem_positive(thickness) { return 0; }
    return fem_build_element(w,a,b,c,0,thickness,m);
}
fn fem_add_tet(w,a,b,c,d,m) {
    if !d { return 0; }
    return fem_build_element(w,a,b,c,d,0,m);
}

// Interface +0,+8 elements, +16,+24 opposite local indices, +32 W/K,
// +40 stress-free dihedral, +48 torsion coefficient, +56 plastic moment,
// +64 plastic rotation, +72..96 a,b,c,d, +104 edge length.
// Angle from the ABC normal to BAD around AB. Also save the shape data
// needed for its exact four-vertex gradient. Returns zero on collapse.
fn fem_dihedral(h,s,offset) {
    let a=load64(h+72)+offset; let b=load64(h+80)+offset;
    let c=load64(h+88)+offset; let d=load64(h+96)+offset;
    let edge=fem_diff(s,b,a);
    let ac=fem_diff(s+24,c,a); let ad=fem_diff(s+48,d,a);
    let len=fem_unit(edge);
    if !len { return 0; }
    let nc=fem_cross(s+72,edge,ac); let nd=fem_cross(s+96,ad,edge);
    let hc=fem_unit(nc); let hd=fem_unit(nd);
    if !hc || !hd { return 0; }
    let sine=fem_dot(fem_cross(s+120,nc,nd),edge);
    store64(s+144,f64_atan2(sine,fem_dot(nc,nd)));
    store64(s+152,f64_div(fem_dot(edge,ac),len));
    store64(s+160,f64_div(fem_dot(edge,ad),len));
    store64(s+168,hc); store64(s+176,hd);
    return len;
}
fn fem_plate(e) {
    let m=load64(e+32); let t=load64(e+56);
    let rigidity=f64_mul(f64_mul(load64(m+8),t),fem_sq(t));
    let denom=f64_mul(0x4028000000000000,f64_sub(fem_one(),fem_sq(load64(m+16))));
    return f64_mul(load64(m+160),f64_div(rigidity,denom));
}
fn fem_bend_yield(e) {
    let sy=load64(load64(e+32)+40);
    if !sy { return 0; }
    return fem_half(fem_half(f64_mul(sy,fem_sq(load64(e+56)))));
}
fn fem_hinge_init(h,s) {
    let a=load64(h); let b=load64(h+8);
    let i=load64(h+16); let j=load64(h+24);
    let da=fem_plate(a); let db=fem_plate(b);
    if !da || !db { return 1; }
    store64(h+72,load64(a+((i+1)%3)*8)); store64(h+80,load64(a+((i+2)%3)*8));
    store64(h+88,load64(a+i*8)); store64(h+96,load64(b+j*8));
    let len=fem_dihedral(h,s,72);
    if !len { return 0; }
    let compliance=f64_add(f64_div(load64(s+168),da),f64_div(load64(s+176),db));
    let stiffness=f64_div(f64_mul(0x4008000000000000,len),compliance);
    let ya=fem_bend_yield(a); let yb=fem_bend_yield(b);
    let limit=fem_min(ya,yb);
    if !limit { limit=fem_max(ya,yb); }
    store64(h+40,load64(s+144)); store64(h+48,stiffness);
    store64(h+56,f64_mul(limit,len)); store64(h+104,len);
    return 1;
}

// Distance from simplex centroid to face = altitude / arity.
// Area normal to the flux = (arity-1) V / altitude (includes shell depth).
fn fem_resistance(e,i) {
    let k=load64(load64(e+32)+80);
    if !k { return 0; }
    let g=e+224+i*24; let n=fem_arity(e);
    let den=f64_mul(f64_mul(k,fem_volume(e)),f64_mul(fem_i(n*(n-1)),fem_dot(g,g)));
    return f64_div(fem_one(),den);
}
fn fem_connect(w,e,i,f,j) {
    let k=load64(w+56);
    // Sharing the opposite corner too means both simplices are identical.
    if load64(e+i*8)==load64(f+j*8) || load64(f+320+j*8) || k>=load64(w+64) { return 0; }
    let h=fem_zero(load64(w+48)+112*k,112);
    store64(h,e); store64(h+8,f); store64(h+16,i); store64(h+24,j);
    let ra=fem_resistance(e,i); let rb=fem_resistance(f,j);
    if ra && rb {
        let g=f64_div(fem_one(),f64_add(ra,rb));
        store64(h+32,g); fem_acc(e+360,g); fem_acc(f+360,g);
    }
    if fem_arity(e)==3 && !fem_hinge_init(h,load64(w+104)) { return 0; }
    store64(e+320+i*8,f); store64(f+320+j*8,e); store64(w+56,k+1);
    return 1;
}
fn fem_face_equal(e,i,f,j) {
    let n=fem_arity(e);
    if n!=fem_arity(f) { return 0; }
    let k=0;
    while k<n {
        if i!=k {
            let p=load64(e+k*8);
            let l=0; let found=0;
            while l<n {
                if l!=j && load64(f+l*8)==p { found=1; }
                l=l+1;
            }
            if !found { return 0; }
        }
        k=k+1;
    }
    return 1;
}
fn fem_face_insert(w,e,index,i) {
    let hash=0; let k=0;
    while k<fem_arity(e) {
        if i!=k {
            let id=(load64(e+k*8)-load64(w))/160+1;
            hash=hash^(id*2654435761+id*id*2246822519);
        }
        k=k+1;
    }
    let base=load64(w+384); let mask=load64(w+392);
    let slot=(hash^(hash>>16))&mask;
    while load64(base+slot*8) {
        let code=load64(base+slot*8)-1;
        let other=fem_element(w,code/4);
        if fem_face_equal(e,i,other,code%4) { return fem_connect(w,e,i,other,code%4); }
        slot=(slot+1)&mask;
    }
    store64(base+slot*8,index*4+i+1); return 1;
}

// Conservative first estimate based on longitudinal wave transit. For a
// Kelvin time tau the damped bound uses dt*(dt+2*tau) <= transit^2.
fn fem_wave_step(e) {
    let m=load64(e+32);
    let speed=f64_sqrt(f64_div(f64_add(load64(m+24),load64(m+32)),load64(m)));
    let t=f64_div(f64_mul(0x3fd0000000000000,load64(e+368)),speed);
    let tau=load64(m+152);
    return f64_div(fem_sq(t),f64_add(tau,f64_sqrt(f64_add(fem_sq(tau),fem_sq(t)))));
}
fn fem_update_area(e) {
    let area=load64(e+392); let i=0; let n=fem_arity(e);
    let scale=f64_mul(fem_volume(e),fem_i(n-1));
    while i<n {
        let neighbor=load64(e+320+i*8);
        if neighbor && !fem_state(neighbor) {
            area=f64_sub(area,f64_mul(scale,fem_length(e+224+i*24)));
        }
        i=i+1;
    }
    return store64(e+408,fem_max(0,area));
}
fn fem_prepare(w) {
    if load64(w+120) { return 1; }
    fem_zero(load64(w+384),(load64(w+392)+1)*8); store64(w+56,0);
    let i=0;
    while i<fem_element_count(w) {
        fem_zero(fem_element(w,i)+320,48); i=i+1;
    }
    i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i); let j=0;
        while j<fem_arity(e) {
            if !fem_face_insert(w,e,i,j) { return 0; }
            j=j+1;
        }
        i=i+1;
    }
    let mech=0; let thermal=0; i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);
        fem_update_area(e);
        let dt=fem_wave_step(e);
        if !fem_positive(dt) { return 0; }
        if !mech || dt<mech { mech=dt; }
        let sum=load64(e+360);
        if sum {
            let cap=f64_mul(fem_remaining(e),load64(load64(e+32)+88));
            dt=f64_div(cap,sum);
            if !thermal || dt<thermal { thermal=dt; }
        }
        i=i+1;
    }
    store64(w+216,mech); store64(w+368,thermal);
    store64(w+120,1); return 1;
}
