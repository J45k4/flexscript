import "../../libs/render/path/export.flex";
import "../../scripts/lib/build.flex";
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(hsa_open(),"HSA");let c=path_create("build/orbit/");
    let w=scene_new(32,16,4);
    let ivory=scene_material(w,sc_rgb(3380,3380,3300),0,3300,0);
    let red=scene_material(w,sc_rgb(3030,160,50),0,2300,0);
    let blue=scene_material(w,sc_rgb(40,770,2820),0,2300,0);
    let metal=scene_material(w,sc_rgb(3900,2590,1050),4096,520,0);
    let glass=scene_material(w,sc_rgb(3400,3960,4096),0,80,0);scene_glass(w,glass,4096,6150);
    scene_environment(w,0,sc_rgb(90,110,130));
    scene_box(w,ivory,0,-140000,0,200000,9000,240000);
    scene_box(w,ivory,0,165000,0,200000,9000,240000);
    scene_box(w,ivory,0,0,-205000,200000,185000,9000);
    scene_box(w,red,-205000,0,0,9000,185000,240000);
    scene_box(w,blue,205000,0,0,9000,185000,240000);
    scene_sphere(w,metal,-80000,-52000,0,78000);
    scene_sphere(w,glass,78000,-65000,55000,65000);
    scene_rotate(scene_box(w,ivory,87000,-23000,-103000,46000,108000,46000),0,510000,0);
    scene_bulb(w,0,123000,17000,sc_rgb(4096,3800,3310),50000,24000);
    sc_v(w,0,12000,489000);sc_identity(w+24);store64(w+88,-65536);store64(w+96,75000);
    let width=640;let height=400;let rgb=alloc(width*height*4);
    path_render(c,w,width,height,h_number(b_option(argc,argv,"--samples","8")),h_number(b_option(argc,argv,"--depth","3")),2,3000,rgb);
    if b_option(argc,argv,"--debug",0) {
        let i=16;
        while i<=32 {
            let bytes=width*height*160;if i==24 {bytes=width*height*64;}if i==32 {bytes=width*height*40;}
            let ptr=alloc(bytes);film_check(hsa_download(ptr,load64(c+i),bytes));
            h_save_bytes(h_cat("build/orbit/debug",h_int(i)),ptr,bytes,420);i=i+8;
        }
    }
    h_assert(path_png("build/orbit/room.png",rgb,width,height),"room PNG");
    scene_drop(w);path_destroy(c);hsa_close();return 0;
}
