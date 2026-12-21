// Adaptive conforming edge refinement. The decision and new point depend
// exclusively on the edge endpoints, field and thresholds. Neighbours split
// their common edge identically, even when they have different materials.
import "graph.flex";

fn gx_edge2(a,b) {
    let x=load64(a)-load64(b);let y=load64(a+8)-load64(b+8);let z=load64(a+16)-load64(b+16);
    return x*x+y*y+z*z;
}
fn gx_midpoint(p,a,b) {
    return gx_xyz(p,gx_round(load64(a)+load64(b),2),gx_round(load64(a+8)+load64(b+8),2),
        gx_round(load64(a+16)+load64(b+16),2));
}
// Return -1 on invalid projection, 0 to keep this edge, 1 to split it.
fn gx_refine_edge(p,a,b,f,maxEdge,tolerance,normal) {
    let length2=gx_edge2(a,b);let split=maxEdge && length2>maxEdge*maxEdge;
    if !split && !f {return 0;}
    gx_midpoint(p,a,b);
    if gx_same(p,a) || gx_same(p,b) {return 0;}
    if !f {return 1;}
    let x=load64(p);let y=load64(p+8);let z=load64(p+16);
    let d=geo_distance(f,x,y,z);if d==geo_invalid() {return -1;}
    if !split && gx_abs(d)<=tolerance {return 0;}
    let length=gx_sqrt(length2);let step=gx_clamp(length/128,4,512);let iter=0;
    while iter<6 && gx_abs(d)>1 {
        if gx_abs(d)>length || !geo_normal(f,x,y,z,step,normal) {return -1;}
        // Smooth CSG and noise can change the gradient magnitude. Backtrack
        // a projection that would take us farther from the zero level.
        let delta=d;let accepted=0;let tries=0;
        while !accepted && delta && tries<8 {
            let nx=x-gx_round(delta*load64(normal),65536);
            let ny=y-gx_round(delta*load64(normal+8),65536);
            let nz=z-gx_round(delta*load64(normal+16),65536);
            let value=geo_distance(f,nx,ny,nz);
            if gx_abs(value)<gx_abs(d) {x=nx;y=ny;z=nz;d=value;accepted=1;}
            delta=delta/2;tries=tries+1;
        }
        if !accepted {iter=6;}else {iter=iter+1;}
    }
    if gx_abs(d)>gx_max(2,tolerance) {return -1;}
    gx_xyz(p,x,y,z);
    if gx_same(p,a) || gx_same(p,b) {return -1;}return 1;
}
fn gx_refine_face(out,t,mid,mask) {
    let id=load64(t+72);
    if !mask {return gx_emit(out,t,t+24,t+48,id);}
    if mask==7 {
        let j=0;while j<72 {
            if !gx_emit(out,t+j,mid+j,mid+(j+48)%72,id) {return 0;}j=j+24;
        }
        return gx_emit(out,mid,mid+24,mid+48,id);
    }
    // Rotate the triangle so marked edges are AB, or AB and BC.
    let i=0;
    if mask==2 || mask==6 {i=24;}if mask==4 || mask==5 {i=48;}
    let a=t+i;let b=t+(i+24)%72;let c=t+(i+48)%72;let u=mid+i;let v=mid+(i+24)%72;
    if mask==1 || mask==2 || mask==4 {
        return gx_emit(out,a,u,c,id) && gx_emit(out,u,b,c,id);
    }
    if !gx_emit(out,u,b,v,id) {return 0;}
    if gx_edge2(a,v)<gx_edge2(u,c) {return gx_emit(out,a,u,v,id) && gx_emit(out,a,v,c,id);}
    return gx_emit(out,a,u,c,id) && gx_emit(out,u,v,c,id);
}
fn gx_refine_pass(out,triangles,n,f,maxEdge,tolerance,tmp) {
    let i=0;let changed=0;
    while i<n {
        let t=triangles+i*80;
        if !gx_triangle_ok(t) || !gx_nonzero_face(t,t+24,t+48) {return -1;}
        let j=0;let mask=0;
        while j<3 {
            let split=gx_refine_edge(tmp+j*24,t+j*24,t+((j+1)%3)*24,f,maxEdge,tolerance,tmp+72);
            if split<0 {return -1;}
            mask=mask|(split<<j);j=j+1;
        }
        if mask {changed=1;}
        if !gx_refine_face(out,t,tmp,mask) || geo_collapsed(out) {return -1;}
        i=i+1;
    }
    return changed;
}
// maxEdge==0 disables the length test. With a field, refine whenever the
// existing chord midpoint is farther than tolerance from the level set.
// Passing field 0 preserves the original piecewise-linear surface.
fn geo_refine(f,triangles,count,maxEdge,tolerance,passes) {
    if !triangles || count<1 || count>4194304 || maxEdge<0 || !gx_coord(maxEdge) ||
        tolerance<0 || !gx_coord(tolerance) || (!f && !maxEdge) || passes<1 || passes>12 {return 0;}
    let tmp=gx_alloc(96);if !tmp {return 0;}
    let current=0;let i=0;
    while i<passes {
        let out=geo_mesh_new(count);if !out {gx_drop(tmp,96);return geo_mesh_free(current);}
        let status=gx_refine_pass(out,triangles,count,f,maxEdge,tolerance,tmp);
        geo_mesh_free(current);
        if status<0 {gx_drop(tmp,96);return geo_mesh_free(out);}
        current=out;
        if !status {gx_drop(tmp,96);return current;}
        triangles=geo_triangles(current);count=geo_count(current);i=i+1;
    }
    gx_drop(tmp,96);return current;
}
