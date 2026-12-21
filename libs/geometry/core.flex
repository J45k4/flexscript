// Q16 world metres, right-handed, Y up. Vectors are three consecutive words.
// Triangle records are (A.xyz, B.xyz, C.xyz, material), as in assets and scene.
import "../math/fixed3.flex";

fn gx_min(a,b) {if a<b {return a;}return b;}
fn gx_max(a,b) {if a>b {return a;}return b;}
fn gx_abs(a) {if a<0 {return -a;}return a;}
fn gx_clamp(a,lo,hi) {return gx_min(hi,gx_max(lo,a));}
fn gx_coord(x) {return x>=-268435456 && x<=268435456;}
fn gx_xyz_ok(x,y,z) {return gx_coord(x) && gx_coord(y) && gx_coord(z);}
fn gx_point_ok(p) {return p && gx_xyz_ok(load64(p),load64(p+8),load64(p+16));}
fn gx_size(s) {return s>0 && s<=268435456;}
fn gx_round(a,b) {
    // All denominators here are positive. Round halfway away from zero.
    if a<0 {return (a-b/2)/b;}return (a+b/2)/b;
}
fn gx_floor(a,b) {return a/b-(a%b<0);}
fn gx_sqrt(n) {
    let q=fixed3_root(n);
    return q+(n-q*q>q);
}
fn gx_len(x,y,z) {return gx_sqrt(x*x+y*y+z*z);}
fn gx_largest(x,y,z) {return gx_max(gx_abs(x),gx_max(gx_abs(y),gx_abs(z)));}
fn gx_xyz(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return p;}
fn gx_copy(dst,src,bytes) {
    let k=0;
    while k<bytes {store64(dst+k,load64(src+k));k=k+8;}
    return dst;
}
fn gx_same(a,b) {
    return load64(a)==load64(b) && load64(a+8)==load64(b+8) && load64(a+16)==load64(b+16);
}
fn gx_nonzero_face(a,b,c) {
    let x=load64(b)-load64(a);let y=load64(b+8)-load64(a+8);let z=load64(b+16)-load64(a+16);
    let u=load64(c)-load64(a);let v=load64(c+8)-load64(a+8);let w=load64(c+16)-load64(a+16);
    return y*w!=z*v || z*u!=x*w || x*v!=y*u;
}
fn gx_unit(p,x,y,z,scale) {
    // Scale before squaring. Preserve precision for tiny lattice vectors, too.
    let m=gx_largest(x,y,z);
    if !m {gx_xyz(p,0,0,0);return 0;}
    while m>1073741824 {x=x/2;y=y/2;z=z/2;m=m/2;}
    while m<536870912 {x=x*2;y=y*2;z=z*2;m=m*2;}
    let n=gx_len(x,y,z);
    return gx_xyz(p,gx_round(x*scale,n),gx_round(y*scale,n),gx_round(z*scale,n));
}
fn gx_dot(p,x,y,z) {return load64(p)*x+load64(p+8)*y+load64(p+16)*z;}
// Exact sign of a plane test, including when a cross product times a
// coordinate exceeds an i64. Each coordinate delta is less than 2^30.
fn gx_sign_dot(nx,ny,nz,x,y,z) {
    let mask=1073741823;
    let lo=(nx&mask)*x+(ny&mask)*y+(nz&mask)*z;
    let hi=(nx>>30)*x+(ny>>30)*y+(nz>>30)*z+(lo>>30);
    if hi<0 {return -1;}return hi>0 || (lo&mask)!=0;
}
// Rounded fraction of a segment, Q30. Reduce large squared-length pairs
// together so that multiplying by the fixed-point scale cannot overflow.
fn gx_fraction(a,b) {
    if a<=0 {return 0;}if a>=b {return 1073741824;}
    while b>4294967295 {a=a>>1;b=b>>1;}
    return gx_round(a*1073741824,b);
}
fn gx_lerp(a,b,t) {return a+gx_round((b-a)*t,1073741824);}
fn gx_segment2(x,y,z,u,v,w) {
    let dot=x*u+y*v+z*w;
    if dot<=0 {return x*x+y*y+z*z;}
    let t=gx_fraction(dot,u*u+v*v+w*w);
    x=x-gx_round(t*u,1073741824);y=y-gx_round(t*v,1073741824);z=z-gx_round(t*w,1073741824);
    return x*x+y*y+z*z;
}
fn gx_hash(x,y,z) {
    let h=x*0x9e3779b97f4a7c15+y*0x517cc1b727220a95+z*0xbf58476d1ce4e5b9;
    h=(h^(h>>27))*0x94d049bb133111eb;return h^(h>>31);
}

fn gx_alloc(bytes) {
    if bytes<=0 || bytes>536870912 {return 0;}
    let p=alloc(bytes);if p<=0 {return 0;}return p;
}
fn gx_drop(p,bytes) {if p {syscall(11,p,bytes,0,0,0,0);}return 0;}
// Native host arena for groups of objects with the same lifetime. New
// mappings come zero-filled. Each allocation is word aligned and stable.
fn gx_pool() {return gx_alloc(32);}
fn gx_take(pool,bytes) {
    if !pool || bytes<1 || bytes>536870896 {return 0;}
    bytes=(bytes+7)&-8;
    let p=load64(pool+8);
    if bytes>load64(pool+16)-p {
        let n=gx_max(65536,(bytes+4111)&-4096);
        if n>536870912-load64(pool+24) {return 0;}
        p=gx_alloc(n);if !p {return 0;}
        store64(p,load64(pool));store64(p+8,n);store64(pool,p);
        store64(pool+16,p+n);store64(pool+24,load64(pool+24)+n);
        p=p+16;
    }
    store64(pool+8,p+bytes);return p;
}
fn gx_release(pool) {
    if !pool {return 0;}
    let p=load64(pool);
    while p {let next=load64(p);gx_drop(p,load64(p+8));p=next;}
    return gx_drop(pool,32);
}

// Owned, growable triangle buffer. On failure a producing operation drops
// its partial output. A non-null mesh with zero faces is a valid result.
fn geo_mesh_new(capacity) {
    if capacity<0 || capacity>4194304 {return 0;}
    let m=gx_alloc(32);if !m {return 0;}
    if capacity {
        let data=gx_alloc(capacity*80);if !data {return gx_drop(m,32);}
        store64(m,data);store64(m+16,capacity);
    }
    return m;
}
fn geo_triangles(m) {if !m {return 0;}return load64(m);}
fn geo_count(m) {if !m {return 0;}return load64(m+8);}
fn geo_triangle(m,i) {if i<0 || i>=geo_count(m) {return 0;}return load64(m)+80*i;}
fn geo_collapsed(m) {if !m {return 0;}return load64(m+24);}
fn geo_mesh_free(m) {
    if m {gx_drop(load64(m),load64(m+16)*80);gx_drop(m,32);}
    return 0;
}
fn gx_emit(m,a,b,c,material) {
    if !gx_nonzero_face(a,b,c) {store64(m+24,load64(m+24)+1);return 1;}
    let count=load64(m+8);let cap=load64(m+16);
    if count==cap {
        if cap>=4194304 {return 0;}
        let n=gx_min(4194304,gx_max(64,2*cap));let p=gx_alloc(n*80);
        if !p {return 0;}
        gx_copy(p,load64(m),count*80);gx_drop(load64(m),cap*80);
        store64(m,p);store64(m+16,n);
    }
    let p=load64(m)+count*80;
    gx_copy(p,a,24);gx_copy(p+24,b,24);gx_copy(p+48,c,24);store64(p+72,material);
    store64(m+8,count+1);return 1;
}
fn geo_mesh_append(m,a,b,c,material) {
    if !m || !gx_point_ok(a) || !gx_point_ok(b) || !gx_point_ok(c) ||
        material<1 || !gx_nonzero_face(a,b,c) {return 0;}
    // A caller can use vertices already in this buffer, even across growth.
    if load64(m+8)==load64(m+16) {
        let p=gx_alloc(72);if !p {return 0;}
        gx_copy(p,a,24);gx_copy(p+24,b,24);gx_copy(p+48,c,24);
        let ok=gx_emit(m,p,p+24,p+48,material);gx_drop(p,72);return ok;
    }
    return gx_emit(m,a,b,c,material);
}
fn gx_triangle_ok(t) {
    return gx_point_ok(t) && gx_point_ok(t+24) && gx_point_ok(t+48) && load64(t+72)>0;
}
fn geo_mesh_bounds(m,out) {
    if !out || !geo_count(m) {return 0;}
    let t=geo_triangles(m);gx_copy(out,t,24);gx_copy(out+24,t,24);
    let end=t+geo_count(m)*80;
    while t<end {
        let k=0;while k<72 {
            let v=load64(t+k);let p=out+k%24;
            store64(p,gx_min(load64(p),v));store64(p+24,gx_max(load64(p+24),v));k=k+8;
        }
        t=t+80;
    }
    return 1;
}
