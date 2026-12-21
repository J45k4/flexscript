// Position welding and geometric measurements. A short-lived chained hash
// table maps four integer keys to user records. All entries use stable pointers.
import "matrix.flex";

// Table: pool, mask, list, length, payload size, buckets.
// Entry: x, y, z, group, bucket link, list link, ordinal, payload.
fn aw_table(pool,estimate,extra) {
    let n=64;while n<estimate && n<4194304 {n=n*2;}
    let t=ax_take(pool,40+n*8);if !t {return 0;}
    store64(t,pool);store64(t+8,n-1);store64(t+32,extra);return t;
}
fn aw_mix(n) {
    n=(n^(n>>30))*0xbf58476d1ce4e5b9;n=(n^(n>>27))*0x94d049bb133111eb;return n^(n>>31);
}
fn aw_entry(t,x,y,z,group,create) {
    let h=aw_mix(x+0x9e3779b97f4a7c15);h=aw_mix(h+y);h=aw_mix(h+z);h=aw_mix(h+group);
    let slot=t+40+8*(h&load64(t+8));let p=load64(slot);let probes=0;
    while p {
        if load64(p)==x && load64(p+8)==y && load64(p+16)==z && load64(p+24)==group {return p;}
        p=load64(p+32);probes=probes+1;if probes>1024 {return 0;}
    }
    if !create {return 0;}
    p=ax_take(load64(t),56+load64(t+32));if !p {return 0;}
    ax_xyz(p,x,y,z);store64(p+24,group);ax_xyz(p+32,load64(slot),load64(t+16),load64(t+24));
    store64(slot,p);store64(t+16,p);store64(t+24,load64(t+24)+1);return p;
}
fn aw_position(t,v,group) {return aw_entry(t,load64(v),load64(v+8),load64(v+16),group,1);}
fn aw_edge(t,a,b) {return aw_entry(t,ax_min(a,b),ax_max(a,b),0,0,1);}
fn aw_face(t,a,b,c,group) {
    let lo=ax_min(a,ax_min(b,c));let hi=ax_max(a,ax_max(b,c));
    return aw_entry(t,lo,a+b+c-lo-hi,hi,group,1);
}
fn aw_cross(out,a,b,c) {
    let x=f64_from_i64(load64(b)-load64(a));let y=f64_from_i64(load64(b+8)-load64(a+8));
    let z=f64_from_i64(load64(b+16)-load64(a+16));let u=f64_from_i64(load64(c)-load64(a));
    let v=f64_from_i64(load64(c+8)-load64(a+8));let w=f64_from_i64(load64(c+16)-load64(a+16));
    return ax_xyz(out,ax_product_diff(y,w,z,v),ax_product_diff(z,u,x,w),ax_product_diff(x,v,y,u));
}
fn aw_dot(a,b) {return load64(a)*load64(b)+load64(a+8)*load64(b+8)+load64(a+16)*load64(b+16);}
fn aw_join(v,w) {
    let a=v;while load64(a+56) {a=load64(a+56);}
    let b=w;while load64(b+56) {b=load64(b+56);}
    if a==b {return 0;}
    if load64(a+64)<load64(b+64) {let tmp=a;a=b;b=tmp;}
    store64(b+56,a);if load64(a+64)==load64(b+64) {store64(a+64,load64(a+64)+1);}return 1;
}
fn aw_scan(a,pool,out) {
    let n=asset_count(a);let vertices=aw_table(pool,n*2,16);let edges=aw_table(pool,n*2,16);
    let temp=ax_take(pool,48);if !vertices || !edges || !temp {return 0;}
    let i=0;let joined=0;let bad=0;
    while i<n {
        let t=asset_triangle(a,i);let k=0;
        while k<24 {
            let v=aw_position(vertices,t+3*k,0);if !v {return 0;}store64(temp+k,v);k=k+8;
        }
        if !ax_face(temp+24,t,t+24,t+48) {bad=bad+1;}
        k=0;while k<24 {
            let v=load64(temp+k);let w=load64(temp+(k+8)%24);
            let e=aw_edge(edges,v,w);if !e {return 0;}
            store64(e+56,load64(e+56)+1);store64(e+64,load64(e+64)+(v<w)*2-1);
            joined=joined+aw_join(v,w);k=k+8;
        }
        i=i+1;
    }
    let p=load64(edges+16);let open=0;let flipped=0;let many=0;
    while p {
        let count=load64(p+56);
        if count==1 {open=open+1;}else if count>2 {many=many+1;}else if load64(p+64) {flipped=flipped+1;}
        p=load64(p+40);
    }
    ax_xyz(out,load64(vertices+24),load64(edges+24),open);ax_xyz(out+24,flipped,many,bad);
    store64(out+48,load64(vertices+24)-joined);return 1;
}
// Seven words: positions, edges, boundary, inconsistent orientation, edges
// shared by >2 faces, degenerate triangles, vertex-connected components.
fn asset_topology(a,out) {
    if !a || !out {return 0;}let pool=ax_pool();if !pool {return 0;}
    let ok=aw_scan(a,pool,out);ax_release(pool);return ok;
}
fn asset_is_closed(a) {
    if !asset_count(a) {return 0;}let p=alloc(56);if p<=0 {return 0;}
    let ok=asset_topology(a,p) && !load64(p+16) && !load64(p+24) && !load64(p+32) && !load64(p+40);
    ax_drop(p,56);return ok;
}
// Signed volume for closed meshes. Subtract a common local origin before the
// scalar triple product to avoid cancellation for translated objects.
fn asset_volume_q16(a) {
    if !asset_count(a) {return 0;}
    let origin=asset_triangles(a);let p=alloc(24);if p<=0 {return 0;}
    let i=0;let sum=0;
    while i<asset_count(a) {
        let t=asset_triangle(a,i);aw_cross(p,t,t+24,t+48);
        let k=0;while k<24 {
            let d=f64_from_i64(load64(t+k)-load64(origin+k));
            sum=f64_add(sum,f64_mul(d,load64(p+k)));k=k+8;
        }
        i=i+1;
    }
    ax_drop(p,24);return f64_to_i64_round(f64_div(sum,f64_from_i64(6*65536*65536)));
}
fn asset_area_q16(a) {
    if !asset_count(a) {return 0;}
    let p=alloc(24);if p<=0 {return 0;}let i=0;let sum=0;
    while i<asset_count(a) {
        let t=asset_triangle(a,i);aw_cross(p,t,t+24,t+48);
        let k=0;let len=0;while k<24 {
            let v=load64(p+k);len=f64_add(len,f64_mul(v,v));k=k+8;
        }
        sum=f64_add(sum,f64_sqrt(len));i=i+1;
    }
    ax_drop(p,24);return f64_to_i64_round(f64_div(sum,f64_from_i64(2*65536)));
}
