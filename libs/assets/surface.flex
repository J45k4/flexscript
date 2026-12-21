// In-place normals and texture coordinates. Crease-preserving smoothing welds
// exact world positions within each source node. UV seams stay independent.
import "topology.flex";

fn asset_flat_normals(a) {
    if !a {return 0;}
    let i=0;while i<asset_count(a) {
        let t=asset_triangle(a,i);let n=asset_normal(a,i,0);ax_face(n,t,t+24,t+48);
        ax_copy(n+24,n,24);ax_copy(n+48,n,24);
        store64(load64(a+56)+16*i+8,asset_attributes(a,i)&5);i=i+1;
    }
    return 1;
}
fn aw_smooth_group(head,faces,result,crease) {
    let v=head;
    while v {
        let f=faces+48*(load64(v+8)/3);let x=0;let y=0;let z=0;let p=head;
        while p {
            let g=faces+48*(load64(p+8)/3);
            if crease<= -65536 || p==v || aw_dot(f,g)>=crease*65536 {
                x=f64_add(x,load64(g+24));y=f64_add(y,load64(g+32));z=f64_add(z,load64(g+40));
            }
            p=load64(p);
        }
        let dst=result+24*load64(v+8);
        let nonzero=ax_unit64(dst,x,y,z);if !nonzero {ax_copy(dst,f,24);}
        v=load64(v);
        if crease<= -65536 {
            while v {
                let src=dst;if !nonzero {src=faces+48*(load64(v+8)/3);}
                ax_copy(result+24*load64(v+8),src,24);v=load64(v);
            }
        }
    }
    return 1;
}
fn aw_smooth(a,pool,crease) {
    let n=asset_count(a);let table=aw_table(pool,n,16);
    let links=ax_take(pool,n*48);let faces=ax_take(pool,n*48);let result=ax_take(pool,n*72);
    if !table || !links || !faces || !result {return 0;}
    let i=0;while i<n {
        let t=asset_triangle(a,i);let f=faces+i*48;
        ax_face(f,t,t+24,t+48);aw_cross(f+24,t,t+24,t+48);
        let j=0;while j<3 {
            let v=aw_position(table,t+j*24,asset_source_node(a,i));if !v {return 0;}
            let link=links+(3*i+j)*16;store64(link,load64(v+56));store64(link+8,3*i+j);
            store64(v+56,link);store64(v+64,load64(v+64)+1);j=j+1;
        }
        i=i+1;
    }
    let v=load64(table+16);let budget=134217728;
    while v {
        if crease> -65536 {budget=budget-load64(v+64)*load64(v+64);if budget<0 {return 0;}}
        aw_smooth_group(load64(v+56),faces,result,crease);
        v=load64(v+40);
    }
    ax_copy(asset_normals(a),result,n*72);i=0;
    while i<n {store64(load64(a+56)+16*i+8,asset_attributes(a,i)|2);i=i+1;}return 1;
}
fn asset_smooth_normals(a,crease) {
    if !asset_count(a) || crease< -65536 || crease>65536 {return 0;}
    let pool=ax_pool();if !pool {return 0;}let ok=aw_smooth(a,pool,crease);ax_release(pool);return ok;
}
fn aw_project(v,bounds,k) {
    let size=load64(bounds+k+24)-load64(bounds+k);if !size {return 32768;}
    return ax_round((load64(v+k)-load64(bounds+k))*65536,size);
}
fn aw_uv(a,axisU,axisV,box) {
    if !asset_count(a) {return 0;}let bounds=alloc(72);if bounds<=0 {return 0;}asset_bounds(a,bounds);
    let i=0;while i<asset_count(a) {
        let t=asset_triangle(a,i);let u=axisU*8;let v=axisV*8;let flip=0;
        if box {
            let n=bounds+48;ax_face(n,t,t+24,t+48);let axis=0;
            if ax_abs(load64(n+8))>ax_abs(load64(n)) {axis=8;}
            if ax_abs(load64(n+16))>ax_abs(load64(n+axis)) {axis=16;}
            u=(axis+8)%24;v=(axis+16)%24;flip=load64(n+axis)<0;
        }
        let k=0;while k<3 {
            let p=t+24*k;let uv=asset_uv(a,i,k);let x=aw_project(p,bounds,u);
            if flip {x=65536-x;}store64(uv,x);store64(uv+8,aw_project(p,bounds,v));k=k+1;
        }
        store64(load64(a+56)+16*i+8,asset_attributes(a,i)|1);i=i+1;
    }
    ax_drop(bounds,72);return 1;
}
fn asset_planar_uv(a,axisU,axisV) {
    if axisU<0 || axisU>2 || axisV<0 || axisV>2 || axisU==axisV {return 0;}
    return aw_uv(a,axisU,axisV,0);
}
fn asset_box_uv(a) {return aw_uv(a,0,1,1);}
fn asset_spherical_uv(a,cx,cy,cz) {
    if !asset_count(a) || !ax_coord(cx) || !ax_coord(cy) || !ax_coord(cz) {return 0;}
    let i=0;while i<asset_count(a) {
        let tri=asset_triangle(a,i);let j=0;let low=65536;let high=0;let poles=0;
        while j<3 {
            let p=tri+j*24;let x=load64(p)-cx;let y=load64(p+8)-cy;let z=load64(p+16)-cz;
            while ax_size3(x,y,z)>1000000000 {x=x/2;y=y/2;z=z/2;}
            let az=fixed3_atan2_mdeg(z,x);if az<0 {az=az+360000;}
            let el=fixed3_atan2_mdeg(y,fixed3_root(x*x+z*z));
            let u=ax_round(az*65536,360000);let uv=asset_uv(a,i,j);
            if !x && !z {poles=poles|(1<<j);}else {low=ax_min(low,u);high=ax_max(high,u);}
            store64(uv,u);store64(uv+8,ax_round((el+90000)*65536,180000));j=j+1;
        }
        j=0;let sum=0;let count=0;
        while j<3 {
            if !(poles&(1<<j)) {
                let uv=asset_uv(a,i,j);let u=load64(uv);
                if high-low>32768 && u<32768 {u=u+65536;store64(uv,u);}
                sum=sum+u;count=count+1;
            }
            j=j+1;
        }
        if poles && count {
            j=0;while j<3 {if poles&(1<<j) {store64(asset_uv(a,i,j),sum/count);}j=j+1;}
        }
        store64(load64(a+56)+16*i+8,asset_attributes(a,i)|1);i=i+1;
    }
    return 1;
}
// Orthogonalized per-corner derivative and handedness, four Q16 words. A
// collapsed UV triangle has no meaningful tangent and reports failure.
fn asset_tangent_set(a,i,corner,set,out) {
    let t=asset_triangle(a,i);let n=asset_normal(a,i,corner);
    let uv=asset_uv_set(a,i,0,set);
    if !out || !t || !n || !uv {return 0;}
    let u1=f64_from_i64(load64(uv+16)-load64(uv));let v1=f64_from_i64(load64(uv+24)-load64(uv+8));
    let u2=f64_from_i64(load64(uv+32)-load64(uv));let v2=f64_from_i64(load64(uv+40)-load64(uv+8));
    let det=ax_product_diff(u1,v2,u2,v1);if !f64_magnitude(det) {return 0;}
    let sign=1;if det<0 {sign=-1;}
    if !ax_face(out,t,t+24,t+48) {return 0;}
    let hand=sign;if aw_dot(out,n)<0 {hand=-hand;}
    let k=0;while k<24 {
        let p=t+k;
        store64(out+k,ax_product_diff(f64_from_i64(load64(p+24)-load64(p)),v2,
            f64_from_i64(load64(p+48)-load64(p)),v1));k=k+8;
    }
    if !ax_unit64(out,load64(out),load64(out+8),load64(out+16)) {return 0;}
    let d=ax_round(aw_dot(out,n),65536);
    k=0;while k<24 {store64(out+k,sign*(load64(out+k)-ax_round(d*load64(n+k),65536)));k=k+8;}
    store64(out+24,hand*65536);return ax_normalize(out);
}
fn asset_tangent(a,i,corner,out) {return asset_tangent_set(a,i,corner,0,out);}
