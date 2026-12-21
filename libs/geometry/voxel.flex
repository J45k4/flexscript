// Bake clipped, narrow-band signed distances into sparse bricks. Bounding
// boxes are in world Q16, inclusive. Sampling and CSG preserve material IDs.
import "graph.flex";

fn gx_bake_leaf(ctx,bx,by,bz) {
    let v=load64(ctx);let f=load64(ctx+8);let step=load64(v+8);let band=load64(v+16);
    let src=ctx+88;let t=0;
    while t<64 {
        let i=4*bx+(t&3);let j=4*by+((t>>2)&3);let k=4*bz+(t>>4);let p=src+t*16;
        if i>=load64(ctx+16) && j>=load64(ctx+24) && k>=load64(ctx+32) &&
           i<=load64(ctx+40) && j<=load64(ctx+48) && k<=load64(ctx+56) {
            let d=gx_eval(f,i*step,j*step,k*step,p+8);
            if d==geo_invalid() {return 0;}
            gx_pair(p,d,load64(p+8),band);store64(ctx+80,load64(ctx+80)+1);
        }else {gx_pair(p,band,0,band);}
        t=t+1;
    }
    return gx_pack_brick(v,bx,by,bz,src);
}
fn gx_bake_box(ctx,x,y,z,u,v,w) {
    if load64(ctx+64)>=8388608 || load64(ctx+80)>=33554432 {return 0;}
    store64(ctx+64,load64(ctx+64)+1);
    let field=load64(ctx+8);let step=geo_grid_step(load64(ctx));
    let lx=gx_max(4*x,load64(ctx+16))*step;let hx=gx_min(4*u+3,load64(ctx+40))*step;
    let ly=gx_max(4*y,load64(ctx+24))*step;let hy=gx_min(4*v+3,load64(ctx+48))*step;
    let lz=gx_max(4*z,load64(ctx+32))*step;let hz=gx_min(4*w+3,load64(ctx+56))*step;
    let r=gx_len((hx-lx+1)/2,(hy-ly+1)/2,(hz-lz+1)/2)+1;
    if gx_outside_grid(field,(lx+hx)/2,(ly+hy)/2,(lz+hz)/2,r,geo_grid_band(load64(ctx))) {
        store64(ctx+72,load64(ctx+72)+1);return 1;
    }
    let d=gx_eval(field,(lx+hx)/2,(ly+hy)/2,(lz+hz)/2,0);
    if d==geo_invalid() {return 0;}
    if d>=geo_grid_band(load64(ctx))+gx_reach(field,r) {
        store64(ctx+72,load64(ctx+72)+1);return 1;
    }
    let a=u-x;let b=v-y;let c=w-z;
    if !a && !b && !c {return gx_bake_leaf(ctx,x,y,z);}
    if a>=b && a>=c {
        let m=x+a/2;
        return gx_bake_box(ctx,x,y,z,m,v,w) && gx_bake_box(ctx,m+1,y,z,u,v,w);
    }
    if b>=c {
        let m=y+b/2;
        return gx_bake_box(ctx,x,y,z,u,m,w) && gx_bake_box(ctx,x,m+1,z,u,v,w);
    }
    let m=z+c/2;
    return gx_bake_box(ctx,x,y,z,u,v,m) && gx_bake_box(ctx,x,y,m+1,u,v,w);
}
// Optional output: tested regions, rejected exterior regions, lattice probes.
fn geo_voxelize_stats(f,step,band,x,y,z,u,v,w,stats) {
    if !f || !gx_size(step) || !gx_size(band) || !gx_xyz_ok(x,y,z) || !gx_xyz_ok(u,v,w) ||
        x>u || y>v || z>w {return 0;}
    let out=geo_grid_new(step,band);if !out {return 0;}
    x= -gx_floor(-x,step);y= -gx_floor(-y,step);z= -gx_floor(-z,step);
    u=gx_floor(u,step);v=gx_floor(v,step);w=gx_floor(w,step);
    let ctx=gx_alloc(1112);if !ctx {return geo_grid_free(out);}
    store64(ctx,out);store64(ctx+8,f);gx_xyz(ctx+16,x,y,z);gx_xyz(ctx+40,u,v,w);
    let ok=x>u || y>v || z>w || gx_bake_box(ctx,x>>2,y>>2,z>>2,u>>2,v>>2,w>>2);
    if stats {gx_copy(stats,ctx+64,24);}gx_drop(ctx,1112);
    if !ok {return geo_grid_free(out);}return out;
}
fn geo_voxelize(f,step,band,x,y,z,u,v,w) {
    return geo_voxelize_stats(f,step,band,x,y,z,u,v,w,0);
}
fn geo_mesh_voxels(triangles,count,solid,step,band) {
    if !gx_size(step) || !gx_size(band) {return 0;}
    let g=geo_graph_new(1);let f=geo_mesh_field(g,triangles,count,solid);
    if !f {return geo_graph_free(g);}
    let b=load64(load64(f+64)+16);
    let v=geo_voxelize(f,step,band,load64(b)-band,load64(b+8)-band,load64(b+16)-band,
        load64(b+24)+band,load64(b+32)+band,load64(b+40)+band);
    geo_graph_free(g);return v;
}

fn gx_merge_brick(out,a,b,kind,cut,src) {
    let x=load64(a);let y=load64(a+8);let z=load64(a+16);
    let other=gx_brick(b,x,y,z,0);
    if !other {
        if kind==11 {return 1;}return gx_copy_brick(out,a);
    }
    let t=0;let band=geo_grid_band(out);
    while t<64 {
        let p=gx_brick_pair(a,t);let q=gx_brick_pair(other,t);
        let d=load64(p);let m=load64(p+8);let e=load64(q);
        if kind==12 {e= -e;}
        if (kind==10 && e<d) || (kind!=10 && e>d) {
            d=e;m=load64(q+8);if kind==12 && cut {m=cut;}
        }
        gx_pair(src+t*16,d,m,band);t=t+1;
    }
    return gx_pack_brick(out,x,y,z,src);
}
fn gx_grid_combine(a,b,kind,cut) {
    if !a || !b || geo_grid_step(a)!=geo_grid_step(b) || geo_grid_band(a)!=geo_grid_band(b) || cut<0 {return 0;}
    let out=geo_grid_new(geo_grid_step(a),geo_grid_band(a));if !out {return 0;}
    let src=gx_take(load64(out),1024);if !src {return geo_grid_free(out);}
    let p=load64(a+40);
    while p {
        if !gx_merge_brick(out,p,b,kind,cut,src) {return geo_grid_free(out);}
        p=load64(p+32);
    }
    if kind==10 {
        p=load64(b+40);
        while p {
            if !gx_brick(a,load64(p),load64(p+8),load64(p+16),0) && !gx_copy_brick(out,p) {
                return geo_grid_free(out);
            }
            p=load64(p+32);
        }
    }
    return out;
}
fn geo_grid_union(a,b) {return gx_grid_combine(a,b,10,0);}
fn geo_grid_intersection(a,b) {return gx_grid_combine(a,b,11,0);}
fn geo_grid_difference(a,b,cut) {return gx_grid_combine(a,b,12,cut);}
