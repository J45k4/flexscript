import "../../scripts/lib/build.flex";
import "../../libs/render/path/assets.flex";
import "../../libs/render/path/export.flex";
import "../../libs/cinema/cinema.flex";
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc>1 && hsa_open(),"expected asset");
    let file=asset_read(load64(argv+8));h_assert(file,"asset import");
    let w=scene_new(128,2048,4);
    let ctx=path_create("build/orbit/");let a=path_asset(file);h_assert(a,"device mesh");
    asset_free(file);
    scene_material(w,sc_rgb(4096,0,0),0,100,0);
    let first=path_asset_bind(w,a);
    h_assert(first==2 && path_asset_instance(w,a,first,0,0,0,0,0,0,65536),"asset instance");
    scene_sun(w,1,2,4,sc_rgb(4096,4000,4000),5300,500);
    cine_look(w,0,0,240000,0,0,0,0,35000,0,0);
    let rgba=alloc(641*381*4);
    path_render(ctx,w,641,381,3,1,0,4000,rgba);
    h_assert(path_png("build/orbit/asset.png",rgba,641,381),"png");
    h_assert(path_exr(ctx,"build/orbit/asset.exr"),"exr");
    path_asset_drop(a);scene_drop(w);path_destroy(ctx);hsa_close();return 0;
}
