// From the repository root, create build/asset-test and compile with
// build/flexscript-rt tests/assets/cook.flex -o build/asset-test/cook
import "../../libs/assets/import.flex";
import "../../libs/assets/geometry.flex";
import "../../libs/assets/export.flex";
import "../../scripts/lib/host.flex";

fn write_level(a,path) {
    h_assert(asset_write_glb(a,path),"GLB export failed");
    let b=asset_read(path);
    h_assert(b && asset_count(a)==asset_count(b),"GLB readback failed");
    h_print(1,h_cat3(path,"  triangles ",h_int(asset_count(b))));h_print(1,"\n");
    asset_free(b);return 1;
}
fn terrain() {
    // An eight-unit tile and a five-by-five displacement map. The origin
    // of the map is the corner with the smallest X and Z.
    let tile=asset_grid(8,8,8*65536,8*65536);
    let grid=asset_subdivide(tile,2);asset_free(tile);
    let samples=h_take(25*8);let i=0;
    while i<25 {
        let x=i%5-2;let z=i/5-2;
        store64(samples+8*i,(4-x*x)*(4-z*z)*4096);i=i+1;
    }
    let hill=asset_displace(grid,samples,5,5,98304,0);asset_free(grid);
    h_assert(hill && asset_smooth_normals(hill,-65536),"terrain generation failed");
    let material=asset_material(hill,1);
    store64(material,1024);store64(material+8,2048);store64(material+16,768);
    store64(material+32,3584);
    let distant=asset_lod_target(hill,320);
    h_assert(distant && asset_count(distant)<=320 && asset_smooth_normals(distant,-65536),"LOD failed");
    write_level(hill,"build/asset-test/hill.glb");
    write_level(distant,"build/asset-test/hill-lod.glb");
    asset_free(hill);asset_free(distant);return 1;
}
fn bake_clip() {
    let file="tests/assets/fixtures/pose.gltf";
    let frames=h_take(49*8);let i=0;
    // Include both endpoints of the two-second clip at 24 frames per second.
    while i<49 {
        let a=asset_read_pose(file,-1,0,(i*65536+12)/24);
        h_assert(a,"pose sampling failed");store64(frames+8*i,a);i=i+1;
    }
    let path="build/asset-test/clip.abc";
    h_assert(asset_write_alembic_frames(frames,49,24,path),"Alembic export failed");
    i=0;while i<49 {asset_free(load64(frames+8*i));i=i+1;}
    h_print(1,h_cat(path,"  49 samples at 24 fps\n"));return 1;
}
fn main() {terrain();bake_clip();return 0;}
