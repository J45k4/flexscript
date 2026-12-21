import "observatory.flex";

fn tide_int(argc,argv,key,def) {return h_number(b_option(argc,argv,key,def));}
fn tide_flag(argc,argv,key) {
    let i=1;while i<argc {if h_equal(load64(argv+i*8),key) {return 1;}i=i+1;}return 0;
}
fn tide_sample(w,c,layers,frame,ms,step,dx,photons,spectral,shot) {
    tide_scene(w,c,layers,frame,ms,step,dx,photons);
    let old=ms;if frame {old=ms-step;}
    h_assert(tide_camera(w,shot,load64(c+56),ms) && tide_camera(w+128,shot,load64(c+56),old),
        "choose dial, crown, basin or glide");
    if spectral {h_assert(scene_dispersion(w,9,38),"water spectrum");}
    return 1;
}
// Each third of a 270-degree shutter gets its own real simulation state.
// Other samples in that third reuse exactly the same geometry and photon map.
fn tide_expose(d,w,c,cache,frame,ms,step,dx,photons,spectral,shot,blur,width,height,rgba,bits) {
    if rdna_mode(d)==RDNA_PREVIEW {
        tide_sample(w,c,cache,frame,ms,step,dx,0,0,shot);
        return rdna_draw(d,w,width,height,rgba,0);
    }
    let slices=1+2*blur;let count=load64(d+40)/slices;
    if !rdna_begin(d,width,height,0) {return 0;}
    let i=0;
    while i<slices {
        let offset=i-blur;let layers=cache;
        if offset<0 {layers=cache+24;}else if offset>0 {layers=cache+48;}
        tide_sample(w,c,layers,frame,ms+offset,step,dx,photons,spectral,shot);
        let j=0;let world=w;
        while j<count {
            if !rdna_sample(d,world) {return 0;}
            world=0;j=j+1;
        }
        if photons {
            h_print(2,h_cat3("Receiver deposits ",h_int(path_photon_hits(load64(d+16))),"\n"));
        }
        i=i+1;
    }
    return rdna_resolve(d,rgba,0,bits,0,0,4096);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let width=tide_int(argc,argv,"--width","960");let height=tide_int(argc,argv,"--height","512");
    let samples=tide_int(argc,argv,"--samples","8");let depth=tide_int(argc,argv,"--depth","6");
    let ms=tide_int(argc,argv,"--time","416");let dx=tide_int(argc,argv,"--cell","16");
    let path=b_option(argc,argv,"--capture","build/orbit/tide.png");let exr=b_option(argc,argv,"--exr",0);
    let dir=b_option(argc,argv,"--kernels","build/orbit/");
    let model=b_option(argc,argv,"--glb",0);let clock=b_option(argc,argv,"--clock-glb",0);
    let water=b_option(argc,argv,"--water-glb",0);let casePath=b_option(argc,argv,"--case-glb",0);
    let raster=tide_flag(argc,argv,"--raster");let wide=tide_flag(argc,argv,"--raw16");
    let raw=wide || tide_flag(argc,argv,"--raw");let spectral=tide_flag(argc,argv,"--spectral");
    let source=b_option(argc,argv,"--cache",0);let blur=tide_flag(argc,argv,"--blur");
    let frame=tide_int(argc,argv,"--frame","0");let frames=tide_int(argc,argv,"--frames","1");
    let step=tide_int(argc,argv,"--step","4");let photons=tide_int(argc,argv,"--photons","32768");
    let shot=b_option(argc,argv,"--shot","dial");
    let edit=b_option(argc,argv,"--edit",0);let save=b_option(argc,argv,"--save-edit",0);
    if !tide_flag(argc,argv,"--shot") && (frames>1 || edit) {shot="glide";}
    h_assert(width>0 && width<=8192 && height>0 && height<=8192 && width*height<=16777216 &&
        ms<=500 && dx>=10 && dx<=32,"invalid time, cell size or output dimensions");
    h_assert(frames>=1 && frames<=AB_MAX_SAMPLES && frame<AB_MAX_SAMPLES &&
        step>=1 && step<=500,"invalid frame range or step");
    h_assert(!raster || (!wide && !exr && !spectral && !blur && !tide_flag(argc,argv,"--variance") &&
        !tide_flag(argc,argv,"--learned")),"--raster needs 8-bit output without film options");
    h_assert(!spectral || samples%16==0,"spectral paths need groups of 16 samples");
    h_assert(!raw || !tide_flag(argc,argv,"--capture"),"choose a PNG file or raw output");
    h_assert(frames==1 || (raw && !exr && !clock && !water && !casePath),"sequences need --raw or --raw16 without per-frame exports");
    h_assert(!blur || (source && step==4 && !(samples%3) && !clock && !water && !casePath),
        "--blur needs three caches, 4 ms steps, samples divisible by 3 and no frame geometry export");
    let cache=0;
    if source {
        h_assert(!tide_flag(argc,argv,"--time") && !tide_flag(argc,argv,"--cell"),"use --frame with --cache");
        ms=tide_int(argc,argv,"--origin","2");
        cache=tide_cache_open(source,blur);
        h_assert(cache && frame+frames<=asset_abc_frames(load64(cache)) && ms>=blur && ms<=500 &&
            ms+(frame+frames-1)*step+blur<=500,"missing or mismatched cache, or frame outside its range");
    }else {
        h_assert(!frame && frames==1 && !tide_flag(argc,argv,"--origin") && !tide_flag(argc,argv,"--step"),
            "use --time for a live simulation or --cache for a sequence");
    }
    let rail=0;if edit {rail=cine_load(edit);}else {rail=tide_rail();}
    h_assert(rail && load64(rail+8)>=CINE_RIG_CHANNELS,"lens rail");
    if save {h_assert(cine_save(rail,save),"save lens rail");}
    let mode=RDNA_FILM;if raster {mode=RDNA_PREVIEW;}
    let w=scene_new(8192,64,8);h_assert(w && hsa_open(),"HSA and scene");
    let d=rdna_create(dir,mode);h_assert(d,"gfx1201 required");
    let denoise=tide_int(argc,argv,"--denoise","2");
    if tide_flag(argc,argv,"--learned") {denoise=RDNA_LEARNED;}
    if tide_flag(argc,argv,"--variance") {
        h_assert(denoise!=RDNA_LEARNED,"choose either --variance or --learned");
        denoise=RDNA_VARIANCE;
    }
    h_assert(rdna_quality(d,samples,depth,denoise,tide_int(argc,argv,"--exposure","3800")),"film settings");
    let c=tide_open(model,clock,water,casePath,rail);
    let bytes=width*height*(4<<wide);let rgba=alloc(bytes);h_assert(rgba>0,"frame buffer");
    let i=0;
    while i<frames {
        let mark=h_mark();let at=frame+i;
        h_assert(tide_expose(d,w,c,cache,at,ms+at*step,step,dx,photons,spectral,shot,blur,
            width,height,rgba,8<<wide),"exposure");
        if raw {h_assert(h_write(1,rgba,bytes)==bytes,"RGBA pipe failed");}
        else {h_assert(path_png(path,rgba,width,height),"PNG");}
        if exr {h_assert(rdna_exr(d,exr,COMP_REC709,COMP_EXR_RLE),"EXR");}
        if frames>1 {h_print(2,h_cat3("frame ",h_int(at),"\n"));}
        h_reset(mark);i=i+1;
    }
    rdna_destroy(d);scene_drop(w);tide_close(c);tide_cache_close(cache);
    ax_drop(rgba,bytes);hsa_close();return 0;
}
