import "../../scripts/lib/build.flex";
import "../../libs/render/path/export.flex";
import "../../libs/cinema/cinema.flex";
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(hsa_open(),"HSA");
    let w=scene_new(8,8,2);let c=path_create(b_option(argc,argv,"--kernels","build/orbit/"));
    let lens=scene_material(w,sc_rgb(4000,4000,4000),0,100,0);
    h_assert(scene_glass(w,lens,4096,6144),"glass");
    let floor=scene_material(w,sc_rgb(2700,2700,2700),0,3290,0);
    let ball=scene_sphere(w,lens,0,0,0,46530);
    let ground=scene_box(w,floor,0,-58000,0,655360,3000,655360);
    scene_environment(w,0,sc_rgb(180,200,270));
    let sun=scene_sun(w,-5,7,-4,sc_rgb(4096,4096,4096),3100,250);
    h_assert(ball && ground && sun,"bench geometry");
    h_assert(cine_look(w,0,87000,291000,14000,-26200,11000,0,42300,0,0),"camera");
    let width=h_number(b_option(argc,argv,"--width","192"));let height=width*3/5;
    let n=width*height;let rgb=alloc(n*4);let a=alloc(n*8);let b=alloc(n*8);
    let dir=b_option(argc,argv,"--output","build/orbit/");
    path_render(c,w,width,height,4,4,0,2680,rgb);
    film_check(hsa_download(a,load64(c+48),n*8));
    h_assert(path_png(h_cat(dir,"before.png"),rgb,width,height),"first PNG");
    h_assert(scene_caustics(w,sun,0,0,0,67700,2980,65536,5),"caustic map");
    path_render(c,w,width,height,4,4,0,2680,rgb);
    film_check(hsa_download(b,load64(c+48),n*8));
    h_assert(path_png(h_cat(dir,"after.png"),rgb,width,height),"second PNG");
    let i=0;let peak=0;let changed=0;
    while i<n {
        let v=(load64(b+i*8)&65535)-(load64(a+i*8)&65535);
        h_assert(v>=0,"negative flux");if v>256 {changed=changed+1;}
        if v>peak {peak=v;}i=i+1;
    }
    h_print(2,h_cat3("photon hits ",h_int(path_photon_hits(c)),h_cat3(" peak Q12 ",h_int(peak),h_cat3(" lit pixels ",h_int(changed),"\n"))));
    h_assert(peak>=4800 && changed>n/400 && changed<n/4,"focused light");
    h_assert(path_photon_hits(c)>10000 && path_photon_hits(c)<36000,"receiver count");
    // The water in Tidekeeper is 98% transmissive. A two-interface
    // specular path must still reach a diffuse surface through this lens.
    let clear=path_photon_hits(c);
    h_assert(scene_glass(w,lens,4020,6144),"mixed glass");path_begin(c,w,width,height);
    h_assert(path_photon_hits(c)>clear*9/10 && path_photon_hits(c)<clear*11/10,"mixed lens deposits");
    h_assert(scene_glass(w,lens,2048,6144),"half glass");path_begin(c,w,width,height);
    h_assert(path_photon_hits(c)>clear/5 && path_photon_hits(c)<clear*9/10,"partial transmission");
    // A mirror plane cannot be reached through a diffuse object.
    h_assert(scene_glass(w,lens,0,6144),"opaque");path_begin(c,w,width,height);
    h_assert(!path_photon_hits(c),"no specular path");
    syscall(11,rgb,n*4,0,0,0,0);syscall(11,a,n*8,0,0,0,0);syscall(11,b,n*8,0,0,0,0);
    scene_drop(w);path_destroy(c);hsa_close();return 0;
}
