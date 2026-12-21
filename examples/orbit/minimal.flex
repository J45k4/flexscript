// One scene, one ID buffer, a fast viewport and an offline exposure.
import "../../libs/render/rdna.flex";

fn main(argc,argv) {
    // Keep the example relocatable. Outputs sit alongside the device programs.
    let dir=h_dir(load64(argv));if argc>1 {dir=load64(argv+8);}
    h_assert(hsa_open(),"ROCm HSA required");
    let d=rdna_create(h_cat(dir,"/"),RDNA_PREVIEW);
    let w=scene_new(8,4,2);h_assert(d && w,"gfx1201 and scene required");
    let bronze=scene_material(w,sc_rgb(3330,1480,582),3920,610,0);
    let slate=scene_material(w,sc_rgb(115,201,310),320,1940,0);
    let ball=scene_sphere(w,bronze,0,0,0,65536);
    h_assert(scene_id(ball,42),"stable ID");
    scene_box(w,slate,0,-72089,0,8*65536,6553,8*65536);
    scene_environment(w,1,sc_rgb(1340,1590,2010));
    scene_sun(w,-3,5,4,sc_rgb(4096,3460,2590),9400,9200);
    scene_bulb(w,117000,183000,-98000,sc_rgb(1030,2940,4096),87500,43000);
    h_assert(cine_look(w,0,47300,5*65536,0,0,0,0,40600,0,0),"camera");

    let rgba=alloc(640*360*4);let ids=alloc(640*360*8);
    h_assert(rdna_draw(d,w,640,360,rgba,ids),"preview");
    h_assert(load64(ids+(180*640+320)*8)==42,"centre pick");
    h_assert(path_png(h_join(dir,"preview.png"),rgba,640,360),"preview PNG");
    h_assert(rdna_select(d,RDNA_FILM) && rdna_quality(d,16,3,2,4096),"film settings");
    h_assert(rdna_draw(d,w,640,360,rgba,ids),"exposure");
    h_assert(load64(ids+(180*640+320)*8)==42,"film pick");
    h_assert(path_png(h_join(dir,"beauty.png"),rgba,640,360),"film PNG");
    h_assert(rdna_exr(d,h_join(dir,"beauty.exr"),COMP_REC709,COMP_EXR_RLE),"linear EXR");
    rdna_destroy(d);scene_drop(w);hsa_close();
    syscall(11,rgba,640*360*4,0,0,0,0);syscall(11,ids,640*360*8,0,0,0,0);
    return 0;
}
