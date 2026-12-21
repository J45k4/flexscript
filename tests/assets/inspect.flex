// Compile with build/flexscript-rt tests/assets/inspect.flex -o build/asset-test/inspect
// Pass OBJ, glTF or GLB paths. With no arguments this loads the bundled panel.
import "../../libs/assets/import.flex";
import "../../scripts/lib/host.flex";
fn inspect_file(path) {
    let err=h_take(8);let a=asset_read_ex(path,-1,err);
    if !a {h_print(2,h_cat3(path,"  ",load64(err)));h_print(2,"\n");return 0;}
    let bounds=h_take(48);asset_bounds(a,bounds);
    h_print(1,h_cat3(path,"  triangles ",h_int(asset_count(a))));
    h_print(1,h_cat3("  materials ",h_int(asset_material_count(a)),"  bounds Q16"));
    let i=0;while i<6 {h_print(1,h_cat(" ",h_int(load64(bounds+i*8))));i=i+1;}
    h_print(1,"\n");asset_free(a);return 1;
}
fn main(argc,argv) {
    if argc==1 {return !inspect_file("tests/assets/fixtures/panel.gltf");}
    let i=1;let failed=0;
    while i<argc {if !inspect_file(load64(argv+i*8)) {failed=1;}i=i+1;}return failed;
}
