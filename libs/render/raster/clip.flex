import "common.flex";

// Each lane owns two banks of eight vertices in LDS. Transpose words across
// 64 lanes so concurrent accesses land in consecutive banks. A vertex holds
// homogeneous screen X,Y, camera depth Z and the two source barycentrics.
fn rz_put(p,xy,z,uv) {
    gpu_shared_store64(p,xy);
    gpu_shared_store64(p+512,z);
    gpu_shared_store64(p+1024,uv);return 0;
}
fn rz_vertex(p,o,src,k,cam,focal) {
    let x=0;let y=0;let z=0;
    if load64(o+184)==64 {
        let a=src+k*12;
        x=pt_int(gpu_load_u32(a));y=pt_int(gpu_load_u32(a+4));z=pt_int(gpu_load_u32(a+8));
    }else {
        let a=src+k*24;
        x=load64(a);y=load64(a+8);z=load64(a+16);
    }
    x=pt_mul(x,load64(o+136));y=pt_mul(y,load64(o+144));z=pt_mul(z,load64(o+152));
    let wx=pt_axis(o+64,x,y,z)+load64(o+40)-load64(cam);
    let wy=pt_axis(o+72,x,y,z)+load64(o+48)-load64(cam+8);
    let wz=pt_axis(o+80,x,y,z)+load64(o+56)-load64(cam+16);
    let u=gpu_f32_mul(rz_float(pt_dot(cam+24,wx,wy,wz)),focal);
    let v=gpu_f32_mul(rz_float(-pt_dot(cam+48,wx,wy,wz)),focal);
    let depth=rz_float(pt_dot(cam+72,wx,wy,wz));
    let uv=0;
    if k==1 {uv=0x3f800000;}
    if k==2 {uv=0x3f80000000000000;}
    rz_put(p,rz_pair(u,v),depth,uv);
    let mx=gpu_f32_mul(pt_small(gpu_launch_word(0)<<7),depth);
    let my=gpu_f32_mul(pt_small(gpu_launch_word(1)<<7),depth);
    let code=(gpu_f32_sub(depth,0x42800000)>>31);
    code=code|((gpu_f32_add(mx,u)>>31)<<1)|((gpu_f32_sub(mx,u)>>31)<<2);
    return code|((gpu_f32_add(my,v)>>31)<<3)|((gpu_f32_sub(my,v)>>31)<<4);
}
fn rz_distance(p,plane,extent) {
    let xy=gpu_shared_load64(p);let z=gpu_shared_load64(p+512);
    if !plane {return gpu_f32_sub(z,0x42800000);}
    let a=xy&4294967295;if plane>2 {a=(xy>>32)&4294967295;}
    let d=gpu_f32_mul(extent,z);
    if plane&1 {return gpu_f32_add(d,a);}
    return gpu_f32_sub(d,a);
}
fn rz_lerp(a,b,t) {return gpu_f32_fma(gpu_f32_sub(b,a),t,a);}
// Start at the endpoint closer to the plane (inside on ties). This keeps
// t <= 1/2, avoids cancellation and makes opposite traversals identical.
// Snap the constrained coordinate to the plane.
fn rz_intersect(dst,a,b,da,db,plane,extent) {
    if da>(db&0x7fffffff) {
        let tmp=a;a=b;b=tmp;tmp=da;da=db;db=tmp;
    }
    let t=gpu_f32_mul(da,gpu_f32_rcp_approx(gpu_f32_sub(da,db)));
    let aa=gpu_shared_load64(a);let bb=gpu_shared_load64(b);
    let x=rz_lerp(aa,bb,t);let y=rz_lerp(aa>>32,bb>>32,t);
    let z=rz_lerp(gpu_shared_load64(a+512),gpu_shared_load64(b+512),t);
    if !plane {z=0x42800000;}
    else {
        let edge=gpu_f32_mul(extent,z);if plane&1 {edge=edge^0x80000000;}
        if plane<3 {x=edge;}else {y=edge;}
    }
    let av=gpu_shared_load64(a+1024);let bv=gpu_shared_load64(b+1024);
    let u=rz_lerp(av,bv,t);let v=rz_lerp(av>>32,bv>>32,t);
    rz_put(dst,rz_pair(x,y),z,rz_pair(u,v));return 0;
}
// Sutherland-Hodgman in homogeneous coordinates. A triangle clipped by five
// half-spaces has at most eight vertices. Points on a plane are emitted once.
fn rz_clip(src,dst,n,plane) {
    let extent=pt_small(gpu_launch_word(0)<<7);
    if plane>2 {extent=pt_small(gpu_launch_word(1)<<7);}
    let a=src+(n-1)*1536;let da=rz_distance(a,plane,extent);
    let j=0;let k=0;
    while j<n {
        let b=src+j*1536;let db=rz_distance(b,plane,extent);
        if (da^db)&0x80000000 && (da&0x7fffffff) && (db&0x7fffffff) {
            if da&0x80000000 {rz_intersect(dst+k*1536,b,a,db,da,plane,extent);}
            else {rz_intersect(dst+k*1536,a,b,da,db,plane,extent);}
            k=k+1;
        }
        if !(db&0x80000000) {
            rz_put(dst+k*1536,gpu_shared_load64(b),gpu_shared_load64(b+512),gpu_shared_load64(b+1024));
            k=k+1;
        }
        a=b;da=db;j=j+1;
    }
    return k;
}
fn rz_project(p) {
    let xy=gpu_shared_load64(p);let inv=gpu_f32_rcp_approx(gpu_shared_load64(p+512));
    let w=gpu_launch_word(0)<<7;let h=gpu_launch_word(1)<<7;
    let x=pt_clamp(w+pt_round(gpu_f32_mul(xy,inv)),0,w*2);
    let y=pt_clamp(h+pt_round(gpu_f32_mul(xy>>32,inv)),0,h*2);
    gpu_shared_store64(p,rz_pair(x,y));gpu_shared_store64(p+512,inv);return 0;
}
