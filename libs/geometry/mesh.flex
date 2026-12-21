// Nearest-triangle distance and winding-independent inside tests. Copy the
// input once, precompute planes, then build a threaded median-split BVH.
import "core.flex";

// A prepared triangle stores its original 80 bytes, a unit face normal,
// three inward edge-plane normals (all Q30), then the exact cross product.
fn gx_prepare(t,src) {
    gx_copy(t,src,80);
    let x=load64(t+24)-load64(t);let y=load64(t+32)-load64(t+8);let z=load64(t+40)-load64(t+16);
    let u=load64(t+48)-load64(t);let v=load64(t+56)-load64(t+8);let w=load64(t+64)-load64(t+16);
    let n=gx_xyz(t+176,y*w-z*v,z*u-x*w,x*v-y*u);
    if !gx_unit(t+80,load64(n),load64(n+8),load64(n+16),1073741824) {return 0;}
    let nx=load64(t+80);let ny=load64(t+88);let nz=load64(t+96);
    let k=0;
    while k<72 {
        let a=t+k;let b=t+(k+24)%72;
        x=load64(b)-load64(a);y=load64(b+8)-load64(a+8);z=load64(b+16)-load64(a+16);
        gx_unit(t+104+k,ny*z-nz*y,nz*x-nx*z,nx*y-ny*x,1073741824);
        k=k+24;
    }
    return 1;
}
fn gx_tri_distance2(t,x,y,z) {
    let a=x-load64(t);let b=y-load64(t+8);let c=z-load64(t+16);
    let d=x-load64(t+24);let e=y-load64(t+32);let f=z-load64(t+40);
    let h=x-load64(t+48);let i=y-load64(t+56);let j=z-load64(t+64);
    if gx_dot(t+104,a,b,c)>=0 && gx_dot(t+128,d,e,f)>=0 && gx_dot(t+152,h,i,j)>=0 {
        let s=gx_round(gx_dot(t+80,a,b,c),1073741824);return s*s;
    }
    return gx_min(gx_segment2(a,b,c,a-d,b-e,c-f),
        gx_min(gx_segment2(d,e,f,d-h,e-i,f-j),gx_segment2(h,i,j,h-a,i-b,j-c)));
}
// Half-open rasterization of the projection onto YZ assigns edge and
// vertex hits consistently. Opposite windings use the same coverage rule.
fn gx_covered(a,b,y,z) {
    let dy=load64(b+8)-load64(a+8);let dz=load64(b+16)-load64(a+16);
    let side=dy*(z-load64(a+16))-dz*(y-load64(a+8));
    if side {return side>0;}return dz>0 || (!dz && dy<0);
}
fn gx_ray_hit(t,x,y,z) {
    let nx=load64(t+176);if !nx {return 0;}
    let b=t+24;let c=t+48;
    if nx<0 {b=t+48;c=t+24;}
    if !gx_covered(t,b,y,z) || !gx_covered(b,c,y,z) || !gx_covered(c,t,y,z) {return 0;}
    let side=gx_sign_dot(nx,load64(t+184),load64(t+192),x-load64(t),y-load64(t+8),z-load64(t+16));
    if nx>0 {return side<0;}return side>0;
}

fn gx_centroid3(p,axis) {return load64(p+axis)+load64(p+24+axis)+load64(p+48+axis);}
fn gx_mesh_sort(ids,tmp,n,axis) {
    if n<2 {return 0;}
    let m=n/2;gx_mesh_sort(ids,tmp,m,axis);gx_mesh_sort(ids+m*8,tmp,n-m,axis);
    let i=0;let j=m;let k=0;
    while k<n {
        if j==n || (i<m && gx_centroid3(load64(ids+8*i),axis)<=gx_centroid3(load64(ids+8*j),axis)) {
            store64(tmp+8*k,load64(ids+8*i));i=i+1;
        }else {store64(tmp+8*k,load64(ids+8*j));j=j+1;}
        k=k+1;
    }
    return gx_copy(ids,tmp,n*8);
}
// Nodes hold bounds, a leaf pointer and count, or zero and a skip pointer.
// With four triangles per leaf, at most n nodes are needed for n triangles.
fn gx_mesh_tree(node,ids,tmp,n) {
    let axis=0;let span=0;let k=0;
    while k<24 {
        let lo=load64(load64(ids)+k);let hi=lo;let j=0;
        while j<n {
            let t=load64(ids+j*8)+k;
            lo=gx_min(lo,gx_min(load64(t),gx_min(load64(t+24),load64(t+48))));
            hi=gx_max(hi,gx_max(load64(t),gx_max(load64(t+24),load64(t+48))));
            j=j+1;
        }
        store64(node+k,lo);store64(node+24+k,hi);
        if hi-lo>span {axis=k;span=hi-lo;}k=k+8;
    }
    if n<=4 {store64(node+48,ids);store64(node+56,n);return node+64;}
    gx_mesh_sort(ids,tmp,n,axis);
    let m=n/2;let right=gx_mesh_tree(node+64,ids,tmp,m);
    let end=gx_mesh_tree(right,ids+m*8,tmp,n-m);
    store64(node+56,end);return end;
}
fn gx_mesh_drop(index) {if index {gx_drop(index,load64(index));}return 0;}
fn gx_mesh_build(triangles,count,solid) {
    if !triangles || count<1 || count>1572864 || (solid!=0 && solid!=1) {return 0;}
    let bytes=32+count*272;let index=gx_alloc(bytes);if !index {return 0;}
    store64(index,bytes);store64(index+8,solid);
    let ids=index+32+count*200;let tree=ids+count*8;let i=0;let n=0;
    while i<count {
        let src=triangles+i*80;let t=index+32+n*200;
        if !gx_triangle_ok(src) {return gx_mesh_drop(index);}
        if gx_prepare(t,src) {store64(ids+8*n,t);n=n+1;}
        i=i+1;
    }
    if !n {return gx_mesh_drop(index);}
    let tmp=gx_alloc(n*8);if !tmp {return gx_mesh_drop(index);}
    store64(index+16,tree);store64(index+24,gx_mesh_tree(tree,ids,tmp,n));
    gx_drop(tmp,n*8);return index;
}
fn gx_axis_gap(x,lo,hi) {if x<lo {return lo-x;}if x>hi {return x-hi;}return 0;}
fn gx_bounds2(node,x,y,z) {
    let a=gx_axis_gap(x,load64(node),load64(node+24));
    let b=gx_axis_gap(y,load64(node+8),load64(node+32));
    let c=gx_axis_gap(z,load64(node+16),load64(node+40));
    return a*a+b*b+c*c;
}
fn gx_mesh_eval(index,x,y,z,material) {
    let node=load64(index+16);let end=load64(index+24);let solid=load64(index+8);
    // Descend to a nearby leaf before the stackless pass to get a useful
    // initial distance bound even near the rightmost leaf of a large tree.
    let p=node;
    while !load64(p+48) {
        let l=p+64;let r=l+64;if !load64(l+48) {r=load64(l+56);}
        p=l;if gx_bounds2(r,x,y,z)<gx_bounds2(l,x,y,z) {p=r;}
    }
    let nearest=load64(load64(p+48));let best=gx_tri_distance2(nearest,x,y,z);let inside=0;
    while node<end {
        let ray=solid && x<=load64(node+24) && y>=load64(node+8) && y<=load64(node+32) &&
            z>=load64(node+16) && z<=load64(node+40);
        let near=gx_bounds2(node,x,y,z)<=best;let ids=load64(node+48);
        if !near && !ray && !ids {node=load64(node+56);}
        else {
            if ids && (near || ray) {
                let stop=ids+load64(node+56)*8;
                while ids<stop {
                    let t=load64(ids);
                    if near {
                        let d=gx_tri_distance2(t,x,y,z);
                        if d<best || (d==best && t<nearest) {nearest=t;best=d;}
                    }
                    if ray {inside=inside^gx_ray_hit(t,x,y,z);}ids=ids+8;
                }
            }
            node=node+64;
        }
    }
    if material {store64(material,load64(nearest+72));}
    let d=gx_sqrt(best);if inside {return -d;}return d;
}
