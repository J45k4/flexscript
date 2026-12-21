import "../../libs/assets/import.flex";
import "../../libs/assets/geometry.flex";
import "check.flex";

fn check_mesh(a,count,closed) {
    check(a && asset_count(a)==count,"procedural triangle count");
    let stats=h_take(56);check(asset_topology(a,stats) && !load64(stats+24) && !load64(stats+32) &&
        !load64(stats+40) && load64(stats+48)==1,"manifold orientation, no degeneracies, one component");
    check((load64(stats+16)==0)==closed && asset_is_closed(a)==closed,"closed or expected boundary");
    if closed {check(asset_volume_q16(a)>0,"positive signed volume");}
    let f=h_take(24);let i=0;
    while i<count {
        let t=asset_triangle(a,i);h_assert(ax_face(f,t,t+24,t+48),"nondegenerate triangle");
        let j=0;while j<3 {
            let n=asset_normal(a,i,j);let uv=asset_uv(a,i,j);
            h_assert(aw_dot(n,f)>0 && near(aw_dot(n,n),4294967296,150000),"normal length and hemisphere");
            h_assert(load64(uv)>=0 && load64(uv)<=65536 && load64(uv+8)>=0 && load64(uv+8)<=65536,"generated UV range");
            j=j+1;
        }
        i=i+1;
    }
    return 1;
}
fn generators() {
    let a=asset_box(65536,131072,196608);check_mesh(a,12,1);
    check(asset_volume_q16(a)==6*65536 && asset_area_q16(a)==22*65536,"box dimensions, area and volume");asset_free(a);
    a=asset_grid(4,5,131072,65536);check_mesh(a,40,0);
    let s=h_take(56);check(asset_topology(a,s) && xyz_is(s,30,69,18),"grid topology");asset_free(a);
    a=asset_sphere(65536,32,16);check_mesh(a,960,1);
    check(near(asset_volume_q16(a),274517,6000),"sphere volume");
    check(load64(asset_uv(a,0,1))==0 && load64(asset_uv(a,31,2))==65536,"closed sphere UV seam");asset_free(a);
    a=asset_torus(65536,16384,24,16);check_mesh(a,768,1);
    check(near(asset_volume_q16(a),80852,4000),"torus volume");asset_free(a);
    a=asset_cylinder(65536,65536,32);check_mesh(a,128,1);check(near(asset_volume_q16(a),205887,2000),"cylinder volume");asset_free(a);
    a=asset_cone(65536,65536,32);check_mesh(a,64,1);asset_free(a);
    a=asset_frustum(32768,65536,65536,24);check_mesh(a,96,1);asset_free(a);
    let h=h_take(72);let i=0;while i<9 {store64(h+8*i,(i%3)*32768);i=i+1;}
    a=asset_heightfield(h,2,2,65536,65536);check_mesh(a,8,0);
    check(xyz_is(asset_normal(a,0,0),-46341,46341,0) && load64(asset_triangle(a,0)+56)==32768,"height gradient");asset_free(a);
    check(!asset_sphere(1,128,64) && !asset_sphere(65536,2,10) && !asset_torus(0,1,8,8) &&
        !asset_grid(0,1,1,1) && !asset_box(1,-1,1) && !asset_frustum(0,0,12,9),"invalid generator parameters");
    return 1;
}
fn shading() {
    let a=asset_box(65536,65536,65536);
    check(asset_smooth_normals(a,32768) && xyz_is(asset_normal(a,0,0),-65536,0,0),"crease threshold");
    check(asset_smooth_normals(a,-65536) && xyz_is(asset_normal(a,0,0),-37837,-37837,-37837),"full smoothing");
    check(asset_flat_normals(a) && asset_attributes(a,0)==1 && xyz_is(asset_normal(a,0,0),-65536,0,0),"regenerate flat normals");
    check(asset_box_uv(a) && !asset_planar_uv(a,1,1),"box projection and rejected degenerate plane");
    let tangent=h_take(32);check(asset_tangent(a,0,0,tangent) && load64(tangent+24)==65536,"box tangent");
    asset_free(a);a=asset_grid(2,2,65536,65536);
    check(asset_planar_uv(a,0,2) && asset_tangent(a,0,1,tangent) && xyz_is(tangent,65536,0,0) &&
        load64(tangent+24)== -65536,"planar UV handedness");
    let samples=h_zero(h_take(32),32);store64(samples+24,65536);
    let b=asset_displace(a,samples,2,2,65536,0);
    check(b && load64(asset_triangles(b)+56)==16384 && load64(asset_triangle(b,6)+56)==65536 &&
        !load64(asset_triangles(a)+56),"bilinear displacement, clamped last texel and immutable source");
    check(asset_count(b)==8 && asset_attributes(b,0)==1 && !asset_displace(a,samples,0,2,65536,0),"displacement guards");
    asset_free(a);asset_free(b);a=asset_sphere(65536,16,8);
    check(asset_spherical_uv(a,0,0,0),"spherical projection");
    let i=0;while i<asset_count(a) {
        let uv=asset_uv(a,i,0);
        h_assert(ax_abs(load64(uv)-load64(uv+16))<=16384 && ax_abs(load64(uv)-load64(uv+32))<=16384,"longitude seam unwrapped");
        i=i+1;
    }
    asset_free(a);return 1;
}
fn refinement() {
    let a=asset_box(65536,65536,65536);let b=asset_subdivide(a,2);check_mesh(b,192,1);
    check(asset_volume_q16(b)==65536 && asset_area_q16(b)==393216,"linear refinement preserves shape");
    check(load64(asset_uv(b,0,1))==16384 && load64(asset_uv(b,0,2)+8)==16384,"face-varying interpolation");
    asset_free(b);b=asset_loop_subdivide(a,2);check_mesh(b,192,1);
    check(asset_volume_q16(b)<65536 && asset_volume_q16(b)>10000,"Loop smoothing");
    check(!asset_subdivide(a,10) && !asset_subdivide(a,-1),"subdivision allocation limits");asset_free(a);asset_free(b);
    a=asset_grid(1,1,65536,65536);b=asset_loop_subdivide(a,1);
    check(xyz_is(asset_triangles(b),-24576,0,-24576) && asset_count(b)==8,"Loop boundary rule");
    asset_free(b);b=asset_join(a,a);
    check(!asset_loop_subdivide(b,1) && !asset_is_closed(b),"non-manifold refinement rejected");asset_free(a);asset_free(b);
    a=asset_grid(16,16,65536,65536);b=asset_lod(a,16384);
    check(asset_count(b)==32 && asset_count(a)==512 && asset_attributes(b,0)==3,"vertex cluster LOD");asset_free(b);
    b=asset_lod_target(a,90);
    check(asset_count(b)>=50 && asset_count(b)<=90 && !asset_lod(a,0) && !asset_lod_target(a,0),"budgeted LOD");
    asset_free(a);asset_free(b);a=asset_sphere(65536,32,16);b=asset_lod(a,8192);
    check(asset_count(b)>0 && asset_count(b)<960 && asset_volume_q16(b)>220000,"sphere LOD retains bulk");
    asset_free(a);asset_free(b);return 1;
}
fn assembly() {
    let a=asset_read(fixture("panel.gltf"));let b=asset_translate(a,65536,0,0);let c=asset_join(a,b);
    asset_free(a);asset_free(b);
    check(asset_count(c)==8 && asset_material_count(c)==2 && load64(asset_triangle(c,4)+72)==2,"joined material remap");
    check(asset_source_node(c,4)==5 && asset_node_parent(c,5)==4 && load64(asset_triangle(c,4))==147456,"joined node remap");
    check(asset_texture_size(asset_material_texture(c,2,0))==70 && h_equal(asset_node_name(c,6),"Mirrored"),"independent joined resources");
    let m=h_zero(h_take(128),128);store64(m,-65536);store64(m+40,65536);store64(m+80,65536);store64(m+120,65536);
    a=asset_transform(c,m);check(a && load64(asset_triangles(a))== -81920 && load64(asset_triangles(a)+24)==114688 &&
        load64(asset_uv(a,0,1)+8)==65536,"affine reflection reorders all attributes");
    store64(m+24,123);check(!asset_transform(c,m),"reject perspective matrix");asset_free(a);asset_free(c);
    let p=h_zero(h_take(192),192);store64(p+64,65536);store64(p+136,65536);a=asset_create(1,1);
    check(!asset_append(a,p,0,0) && asset_append(a,p,1,0) && !asset_append(a,p,1,0) && asset_count(a)==1,
        "bounded public triangle constructor");
    check(!asset_displace(a,p,1,1,12,0) && !asset_tangent(a,0,0,p),"UV-dependent operations reject missing attributes");
    asset_free(a);return 1;
}
fn main() {generators();shading();refinement();assembly();return checked("Geometry");}
