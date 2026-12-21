import "metrics.flex";
import "../../libs/geometry/assets.flex";
import "../../libs/assets/geometry.flex";
import "../../libs/render/rdna_mesh/builder.flex";

// Only the CPU tree builder is linked. No device or display is needed.
fn main() {
    let a=asset_torus(49152,16384,32,12);
    check(a && asset_is_closed(a),"asset torus source");
    let g=geo_graph_new(4);let f=geo_asset_field(g,a,1);
    asset_free(a);
    check(geo_distance(f,0,0,0)>31000 && geo_distance(f,49152,0,0)< -15000,"parity through a torus");
    let s=geo_difference(g,f,geo_sphere(g,49152,14000,0,12300,1),2);
    let m=geo_tessellate(s,0,0,0,6000,5);
    check(m && closed(m) && material_faces(m,2),"remeshed torus cut");
    let tree=mesh_build(geo_triangles(m),geo_count(m));
    check(tree && mesh_bytes(tree)==8+(geo_count(m)*2-1)*80,"renderer BVH accepts native triangle stream");
    syscall(11,tree,mesh_bytes(tree)+16*geo_count(m),0,0,0,0);
    check(!geo_asset(m,1),"undersized asset material table");
    let output=geo_asset(m,2);
    check(asset_count(output)==geo_count(m) && asset_is_closed(output),"asset topology agrees");
    check(asset_volume_q16(output)==volume(m),"asset volume agrees");
    let i=0;while i<geo_count(m) {
        let src=geo_triangle(m,i);let dst=asset_triangle(output,i);let k=0;
        while k<80 {h_assert(load64(src+k)==load64(dst+k),"triangle word roundtrip");k=k+8;}
        i=i+1;
    }
    check(asset_box_uv(output) && asset_smooth_normals(output,50000),"asset shading tools accept surface");
    asset_free(output);
    let grouped=geo_asset_grouped(m,2);let prev=0;let runs=0;
    check(grouped && asset_is_closed(grouped) && asset_volume_q16(grouped)==volume(m),"grouped geometry");
    i=0;while i<asset_count(grouped) {
        let id=load64(asset_triangle(grouped,i)+72);
        if id!=prev {prev=id;runs=runs+1;}i=i+1;
    }
    check(runs==2 && !geo_asset_grouped(m,1),"one run per material and invalid table");
    asset_free(grouped);geo_mesh_free(m);geo_graph_free(g);
    return checked("asset and renderer interop");
}
