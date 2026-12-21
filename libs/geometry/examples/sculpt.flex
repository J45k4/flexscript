// Build porous stone, carve a fresh cut and write both the surface and a
// soft-edged fog volume on the same lattice. Run from the repository root.
import "../assets.flex";
import "../../assets/glb-write.flex";
import "../../assets/vdb.flex";
import "../../assets/surface.flex";
import "../../../scripts/lib/host.flex";

fn stone_fog(v) {
    let count=geo_grid_fog(v,4096,0,0);
    h_assert(count>0 && count<=16777216,"fog sample count");
    let records=alloc(count*32);h_assert(records>0,"fog storage");
    h_assert(geo_grid_fog(v,4096,records,count)==count,"fog raster");
    h_assert(asset_vdb_write("build/geometry-test/stone.vdb",records,count,geo_grid_step(v)),"fog export");
    syscall(11,records,count*32,0,0,0,0);return count;
}
fn main() {
    let g=geo_graph_new(16);
    let rock=geo_sphere(g,-19000,0,0,53000,1);
    let lobe=geo_capsule(g,6000,-14000,0,49000,8000,-12000,33000,1);
    let body=geo_smooth_union(g,rock,lobe,21000);
    let detail=geo_noise(g,geo_noise(g,body,32000,9300,321),12700,2600,41);
    let bore=geo_capsule(g,-22000,8000,-98000,-14000,26000,98000,14000,2);
    let field=geo_smooth_difference(g,detail,bore,3800,2);
    h_assert(field,"stone graph");
    let source=geo_voxelize(field,4096,16384,-98304,-98304,-98304,98304,98304,98304);
    geo_graph_free(g);
    let cut=geo_brush_cut(source,42000,19000,20000,20800,2500,2);
    let painted=geo_brush_paint(cut,29000,-2000,11000,14200,3);
    let final=geo_brush_smooth(painted,42000,19000,20000,31000,42000);
    geo_grid_free(source);geo_grid_free(cut);geo_grid_free(painted);
    let mesh=geo_grid_surface(final);let a=geo_asset_grouped(mesh,3);
    h_assert(a && asset_is_closed(a),"closed stone");
    ax_xyz(asset_material(a,1),720,490,300);
    ax_xyz(asset_material(a,2),1980,1300,755);
    ax_xyz(asset_material(a,3),246,1710,1370);
    h_assert(asset_box_uv(a) && asset_smooth_normals(a,44000),"stone shading");
    h_assert(asset_write_glb(a,"build/geometry-test/stone.glb"),"stone export");
    let fog=stone_fog(final);
    h_print(1,h_cat3("stone.glb has ",h_int(geo_count(mesh))," faces, "));
    h_print(1,h_cat3("stone.vdb has ",h_int(fog)," density samples\n"));
    asset_free(a);geo_mesh_free(mesh);geo_grid_free(final);return 0;
}
