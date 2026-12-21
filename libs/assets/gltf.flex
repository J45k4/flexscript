import "animation.flex";
import "scene.flex";
import "material.flex";

fn ag_import(pool,path,file,selection,animation,seconds) {
    let g=ax_take(pool,192);let scratch=ax_take(pool,512);if !g || !scratch {return 0;}
    store64(g,pool);store64(g+8,path);store64(g+144,scratch);
    if !ag_container(g,file) || !ag_buffers(g) || !ag_accessors(g) ||
        !ag_meshes(g) || !ag_nodes(g) || !ag_animate(g,animation,seconds) || !ag_select(g,selection) || !ag_palettes(g) {return ag_fail(g,"Invalid glTF document");}
    let count=aj_count(aj_get(load64(g+16),"materials"))+load64(g+96);
    let a=asset_create(load64(g+88),count);if !a {return ag_fail(g,"Cannot create glTF mesh");}
    store64(g+104,a);
    if !ag_metadata(g,a) || !ag_materials(g,a) || !ag_geometry(g) {
        asset_free(a);return ag_fail(g,"Cannot build glTF geometry");
    }
    return a;
}
