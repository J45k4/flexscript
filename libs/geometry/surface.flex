// Extract the zero level with a consistent six-tetrahedron cube split.
// The four corners of any shared square use the same diagonal on both sides.
import "voxel.flex";

// Scratch layout: mesh, source, visited/skipped/leaves, eight XYZ,D,ID
// samples, four sorted sample pointers, four edge intersections.
fn gx_iso_cross(p,a,b) {
    // Always interpolate from the negative end, independent of face order.
    let d= -load64(a+24);let t=gx_fraction(d,d+load64(b+24));
    return gx_xyz(p,gx_lerp(load64(a),load64(b),t),gx_lerp(load64(a+8),load64(b+8),t),
        gx_lerp(load64(a+16),load64(b+16),t));
}
fn gx_iso_face(m,a,b,c,flip,material) {
    if flip {return gx_emit(m,a,c,b,material);}return gx_emit(m,a,b,c,material);
}
fn gx_tetra(ctx,a,b,c,d) {
    let p=ctx+360;let n=0;let j=4;let nearest=geo_invalid();let id=0;let i=0;let flip=0;
    while i<4 {
        let q=a;if i==1 {q=b;}if i==2 {q=c;}if i==3 {q=d;}
        // Each tetrahedron starts positively oriented. Moving this sample
        // before all previous outside samples changes the permutation by
        // i-n transpositions. This gives a winding independent of rounding.
        flip=flip^((i-n)&1);
        let value=load64(q+24);
        if value<0 {store64(p+n*8,q);n=n+1;}
        else {j=j-1;store64(p+j*8,q);}
        if load64(q+32) && gx_abs(value)<nearest {nearest=gx_abs(value);id=load64(q+32);}
        i=i+1;
    }
    if !n || n==4 {return 1;}
    let m=load64(ctx);let v=ctx+392;
    a=load64(p);b=load64(p+8);c=load64(p+16);d=load64(p+24);
    if n==1 {
        gx_iso_cross(v,a,b);gx_iso_cross(v+24,a,c);gx_iso_cross(v+48,a,d);
        return gx_iso_face(m,v,v+24,v+48,flip,id);
    }
    if n==3 {
        gx_iso_cross(v,a,d);gx_iso_cross(v+24,b,d);gx_iso_cross(v+48,c,d);
        return gx_iso_face(m,v,v+24,v+48,flip,id);
    }
    gx_iso_cross(v,a,c);gx_iso_cross(v+24,a,d);gx_iso_cross(v+48,b,d);gx_iso_cross(v+72,b,c);
    return gx_iso_face(m,v,v+24,v+48,flip,id) && gx_iso_face(m,v,v+48,v+72,flip,id);
}
fn gx_iso_cube(ctx) {
    let p=ctx+40;let q=p+280;
    return gx_tetra(ctx,p,p+40,p+120,q) && gx_tetra(ctx,p,p+120,p+80,q) &&
        gx_tetra(ctx,p,p+80,p+240,q) && gx_tetra(ctx,p,p+240,p+160,q) &&
        gx_tetra(ctx,p,p+160,p+200,q) && gx_tetra(ctx,p,p+200,p+40,q);
}
fn gx_iso_leaf(ctx,x,y,z,step) {
    let f=load64(ctx+8);let i=0;let inside=0;
    while i<8 {
        let a=x+(i&1)*step;let b=y+((i>>1)&1)*step;let c=z+(i>>2)*step;
        let p=gx_xyz(ctx+40+i*40,a,b,c);let d=gx_eval(f,a,b,c,p+32);
        if d==geo_invalid() {return 0;}
        store64(p+24,d);inside=inside+(d<0);i=i+1;
    }
    store64(ctx+32,load64(ctx+32)+1);
    return !inside || inside==8 || gx_iso_cube(ctx);
}
// Subdivide only boxes in which the field could reach zero. All intersected
// leaves share a lattice resolution, avoiding transition cracks.
fn gx_octree(ctx,x,y,z,size,depth) {
    if load64(ctx+16)>=16777216 {return 0;}
    store64(ctx+16,load64(ctx+16)+1);
    if !depth {return gx_iso_leaf(ctx,x,y,z,size);}
    let h=size/2;let field=load64(ctx+8);
    if gx_outside_grid(field,x+h,y+h,z+h,h,0) {
        store64(ctx+24,load64(ctx+24)+1);return 1;
    }
    let d=gx_eval(field,x+h,y+h,z+h,0);
    if d==geo_invalid() {return 0;}
    if gx_abs(d)>gx_reach(field,gx_len(h,h,h)+1) {
        store64(ctx+24,load64(ctx+24)+1);return 1;
    }
    let i=0;
    while i<8 {
        if !gx_octree(ctx,x+h*(i&1),y+h*((i>>1)&1),z+h*(i>>2),h,depth-1) {return 0;}
        i=i+1;
    }
    return 1;
}
// Cubic window centred on x,y,z, side step*2^depth. No artificial lids.
// Optional stats: visited octree cells, skipped regions, tested finest cells.
fn geo_tessellate_stats(f,x,y,z,step,depth,stats) {
    if !f || !gx_xyz_ok(x,y,z) || !gx_size(step) || depth<1 || depth>24 {return 0;}
    let h=step<<(depth-1);
    if !gx_xyz_ok(x-h,y-h,z-h) || !gx_xyz_ok(x+h,y+h,z+h) {return 0;}
    let m=geo_mesh_new(0);if !m {return 0;}
    let ctx=gx_alloc(488);if !ctx {return geo_mesh_free(m);}
    store64(ctx,m);store64(ctx+8,f);
    let ok=gx_octree(ctx,x-h,y-h,z-h,2*h,depth);
    if stats {gx_copy(stats,ctx+16,24);}gx_drop(ctx,488);
    if !ok {return geo_mesh_free(m);}return m;
}
fn geo_tessellate(f,x,y,z,step,depth) {return geo_tessellate_stats(f,x,y,z,step,depth,0);}

// Every crossing cell has a negative corner. Let its first negative corner
// own the cell, even if the origin is in an absent brick. No dense scan or
// auxiliary visited set is needed, including on the negative side of zero.
fn gx_grid_cell(ctx,x,y,z,owner) {
    let v=load64(ctx+8);let step=load64(v+8);let i=0;let inside=0;
    while i<8 {
        let a=x+(i&1);let b=y+((i>>1)&1);let c=z+(i>>2);
        let p=ctx+40+i*40;let d=gx_voxel(v,a,b,c,p+32);
        if d<0 {
            if i<owner {return 1;}inside=inside+1;
        }
        gx_xyz(p,a*step,b*step,c*step);store64(p+24,d);i=i+1;
    }
    if inside==8 {return 1;}
    if !gx_point_ok(ctx+40) || !gx_point_ok(ctx+320) {return 0;}
    return gx_iso_cube(ctx);
}
fn gx_grid_surface(ctx) {
    let v=load64(ctx+8);let b=load64(v+40);let visits=0;
    while b {
        let i=0;while i<64 {
            if load64(gx_brick_pair(b,i))<0 {
                let x=load64(b)*4+(i&3);let y=load64(b+8)*4+((i>>2)&3);let z=load64(b+16)*4+(i>>4);
                let j=0;while j<8 {
                    if !gx_grid_cell(ctx,x-(j&1),y-((j>>1)&1),z-(j>>2),j) {return 0;}
                    j=j+1;
                }
                visits=visits+1;if visits>33554432 {return 0;}
            }
            i=i+1;
        }
        b=load64(b+32);
    }
    return 1;
}
fn geo_grid_surface(v) {
    if !v {return 0;}
    let m=geo_mesh_new(0);if !m {return 0;}
    let ctx=gx_alloc(488);if !ctx {return geo_mesh_free(m);}
    store64(ctx,m);store64(ctx+8,v);let ok=gx_grid_surface(ctx);gx_drop(ctx,488);
    if !ok {return geo_mesh_free(m);}return m;
}

// Re-establish metric samples after editing or combining fields. Measure
// against the extracted surface, including its finite-resolution error.
fn geo_grid_redistance(v) {
    let m=geo_grid_surface(v);if !m {return 0;}
    let out=0;
    if geo_count(m) {
        out=geo_mesh_voxels(geo_triangles(m),geo_count(m),1,geo_grid_step(v),geo_grid_band(v));
    }else {out=geo_grid_new(geo_grid_step(v),geo_grid_band(v));}
    geo_mesh_free(m);return out;
}
