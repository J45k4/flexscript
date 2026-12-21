// A second camera on the archived service module. No simulation kernels,
// editor, live world or display server are needed for random access.
import "breach-clip.flex";
import "options.flex";
import "../../libs/render/rdna.flex";

fn breach_layers(name) {
    if h_equal(name,"all") {return BREACH_ALL;}
    if h_equal(name,"metal") {return BREACH_METAL|BREACH_LIGHT;}
    if h_equal(name,"plume") {return BREACH_PLUME;}
    return 0;
}
fn breach_world(w,c,frame,layers,angle,focal,distance) {
    let row=breach_seek(c,frame);if !row {return 0;}
    scene_reset(w);scene_glare(w,310);
    scene_environment(w,0,sc_rgb(5,9,16));
    if layers&BREACH_METAL {
        scene_sun(w,-43100,8200,-50400,sc_rgb(4096,2990,1870),20800,1024);
        scene_sun(w,33000,29100,44000,sc_rgb(1550,2440,4096),5600,0);
        scene_bulb(w,mm(-1980),mm(1020),mm(1020),sc_rgb(2050,3000,4096),35800,0);
    }
    let root=breach_put(w,c,0,0,0,0,0,0,layers);if !root {return 0;}
    if layers==BREACH_ALL {orb_hardware(w,root,2);}
    let a=angle*3141593/180;
    let x=sc_sin(a)*distance/1000;let z=sc_cos(a)*distance/1000;
    if !cine_look(w,x,mm(290),z,mm(45),0,mm(90),-125000,focal,0,183501) {return 0;}
    return row;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let dir=b_option(argc,argv,"--input",0);let grid=orb_arg(argc,argv,"--grid","96");
    let start=orb_arg(argc,argv,"--frame","0");let count=orb_arg(argc,argv,"--frames","1");
    let width=orb_arg(argc,argv,"--width","960");let height=orb_arg(argc,argv,"--height","540");
    let layer=breach_layers(b_option(argc,argv,"--layer","all"));
    let angle=orb_arg(argc,argv,"--angle","57");let focal=orb_arg(argc,argv,"--focal","45000");
    let distance=orb_arg(argc,argv,"--distance","3690");
    let raw=orb_flag(argc,argv,"--raw");let raster=orb_flag(argc,argv,"--raster");
    let path=b_option(argc,argv,"--capture","Breach.png");let exr=b_option(argc,argv,"--exr",0);
    let kernels=b_option(argc,argv,"--kernels",h_dir(load64(argv)));
    h_assert(dir && layer && angle<=360 && focal>=1000 && focal<=2000000 && distance>=100 && distance<=100000,"cache, layer or lens");
    h_assert(count>=1 && (raw || count==1) && (!exr || (count==1 && !raster)),"use --raw for a sequence or --exr for a single film sample");
    h_assert(width>0 && height>0 && width<=8192 && height<=8192 && width*height<=16777216,"invalid image size");
    h_assert(hsa_open() && h_equal(hsa_device_name(),"gfx1201"),"native Radeon HSA required");
    let clip=breach_open(dir,grid);h_assert(clip && start<=breach_frames(clip)-count,"invalid cache or range");
    let mode=RDNA_FILM;if raster {mode=RDNA_PREVIEW;}
    let renderer=rdna_create(kernels,mode);let w=scene_new(2048,64,8);
    let samples=orb_arg(argc,argv,"--samples","8");let depth=orb_arg(argc,argv,"--depth","2");
    let exposure=orb_arg(argc,argv,"--exposure","4096");
    h_assert(w && rdna_quality(renderer,samples,depth,RDNA_VARIANCE,exposure),"render settings");
    let bytes=width*height*4;let pixels=alloc(bytes);h_assert(pixels>0,"pixel allocation");
    let i=0;
    while i<count {
        let row=breach_world(w,clip,start+i,layer,angle,focal,distance);
        h_assert(row && rdna_draw(renderer,w,width,height,pixels,0),"cache playback");
        if raw {h_assert(h_write(1,pixels,bytes)==bytes,"frame output");}
        else {h_assert(path_png(path,pixels,width,height),"PNG");}
        if exr {h_assert(rdna_exr(renderer,exr,COMP_REC709,COMP_EXR_RLE),"EXR");}
        h_print(2,h_cat3("frame ",h_int(start+i),h_cat3("    exchange ms ",h_int(load64(row+32)),"\n")));
        i=i+1;
    }
    ax_drop(pixels,bytes);rdna_destroy(renderer);scene_drop(w);breach_drop(clip);hsa_close();return 0;
}
