import "../../scripts/lib/build.flex";
import "capture.flex";
import "project.flex";
import "cache.flex";

// For device capture, surface holds an optional queue target on entry and
// the completed device address on return. Otherwise resolve into rgba.
fn orb_picture(c,width,height,center,fps,shutter,samples,bits,deep,rgba,surface) {
    let w=load64(c);let frame=cine_frame_us(1,fps,1);let renderer=load64(c+8);
    let target=0;if surface {target=load64(surface);}
    if rdna_mode(renderer)==RDNA_PREVIEW {
        orb_sample(c,center,center,frame);
        if surface {
            if !bits && target {store64(surface,rdna_draw_linear_into(renderer,w,width,height,0,target,width*height*8));}
            else if !bits {store64(surface,rdna_draw_linear_surface(renderer,w,width,height,0));}
            else if target {store64(surface,rdna_draw_into(renderer,w,width,height,target,width*height*4));}
            else {store64(surface,rdna_draw_surface(renderer,w,width,height));}
            if !load64(surface) {return "raster surface";}
        }else if !rdna_draw(renderer,w,width,height,rgba,0) {return "raster frame";}
        return 0;
    }
    if !rdna_begin(renderer,width,height,deep) {return "invalid film size or deep sample budget";}
    let j=0;let gain=4096;
    while j<samples {
        let world=0;
        if !j || shutter {
            let us=cine_sample_us(center,shutter,j,samples);
            gain=orb_sample(c,center,us,frame);world=w;
            if load64(c+128) {scene_spectral(w,1);}
        }
        if !rdna_sample(renderer,world) {return "camera sample";}j=j+1;
    }
    let look=load64(c+184);let token=1;
    if look && !load64(c+56) && !load64(c+192) {token=cine_find_cut_us(load64(orb_show(c)),center);}
    if surface {
        if !bits && target {store64(surface,rdna_resolve_linear_into(renderer,look,token,gain,target,width*height*8));}
        else if !bits {store64(surface,rdna_resolve_linear_surface(renderer,look,token,gain));}
        else if target {store64(surface,rdna_resolve_into(renderer,look,token,gain,target,width*height*4));}
        else {store64(surface,rdna_resolve_surface(renderer,look,token,gain));}
        if !load64(surface) {return "film surface";}
    }else if !rdna_resolve(renderer,rgba,0,bits,look,token,gain) {return "film resolve";}
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);orb_check_source(argc,argv);
    let width=orb_arg(argc,argv,"--width","960");let height=orb_arg(argc,argv,"--height","400");
    let samples=orb_arg(argc,argv,"--samples","4");let bounces=orb_arg(argc,argv,"--depth","2");
    let denoise=orb_arg(argc,argv,"--denoise","1");let exposure=orb_arg(argc,argv,"--exposure","4096");
    let fps=orb_arg(argc,argv,"--fps","24");let angle=orb_arg(argc,argv,"--shutter","0");
    let frames=orb_arg(argc,argv,"--frames","1");let start=orb_arg(argc,argv,"--start","0");
    let path=b_option(argc,argv,"--capture","build/orbit/frame.png");let exr=b_option(argc,argv,"--exr",0);
    let mp4=orb_record_requested(argc,argv,path);
    if mp4 && !orb_flag(argc,argv,"--capture") {path=0;}
    let deep=b_option(argc,argv,"--deep",0);
    let only=orb_flag(argc,argv,"--exr-only");
    let space=COMP_REC709;if orb_flag(argc,argv,"--acescg") {space=COMP_ACESCG;}
    let compress=COMP_EXR_NONE;if orb_flag(argc,argv,"--compress-exr") {compress=COMP_EXR_RLE;}
    let asset=b_option(argc,argv,"--asset",0);
    let scene=orb_flag(argc,argv,"--raw-scene");
    let wide=scene || orb_flag(argc,argv,"--raw16");let raw=wide || orb_flag(argc,argv,"--raw");let raster=orb_flag(argc,argv,"--raster");
    h_assert(!scene || (!orb_flag(argc,argv,"--raw16") && !orb_flag(argc,argv,"--raw")),
             "choose --raw-scene, --raw16 or --raw");
    let t=orb_arg(argc,argv,"--time","0");
    if !orb_flag(argc,argv,"--time") && !raw && !mp4 && !asset &&
        !orb_flag(argc,argv,"--flight") && !orb_flag(argc,argv,"--start") {t=1700;}
    h_assert(frames>=1 && frames<=1000000 && start<=1000000 && t<=1000000000 && fps>=1 && fps<=1000 && angle<=360,"invalid timing");
    h_assert(width>0 && height>0 && width<=8192 && height<=8192 && width*height<=16777216,"invalid image size");
    h_assert(samples>0 && samples<=4096 && bounces<=32 && denoise<=5 && exposure<=1048576,"invalid quality");
    h_assert((!exr && !deep) || (!raster && frames==1),"EXR needs a single path-traced frame");
    h_assert(!only || ((exr || deep) && !raw && !orb_flag(argc,argv,"--capture")),"--exr-only needs EXR output without PNG or raw");
    h_assert(!deep || !orb_flag(argc,argv,"--spectral"),"deep capture needs RGB samples");
    h_assert(frames==1 || raw || mp4,"use --capture FILE.mp4 or --raw for sequences");
    h_assert(!mp4 || (!raw && !exr && !deep && !((width|height)&1)),
             "MP4 needs even dimensions without raw or EXR output");
    let dir=b_option(argc,argv,"--kernels","build/orbit/");
    h_assert(hsa_open(),"ROCm HSA required");h_assert(h_equal(hsa_device_name(),"gfx1201"),"RDNA4 gfx1201 required");
    let c=orb_project(dir,orb_arg(argc,argv,"--quality","1"),orb_arg(argc,argv,"--grid","64"),raster);
    if orb_flag(argc,argv,"--spectral") {h_assert(!raster && samples%16==0,"spectral paths need groups of 16 samples");store64(c+128,1);}
    h_assert(!wide || scene || !raster,"display-referred --raw16 needs path tracing");
    if orb_flag(argc,argv,"--learned") {
        h_assert(!raster,"learned filtering requires paths");denoise=RDNA_LEARNED;
    }
    if orb_flag(argc,argv,"--variance") {
        h_assert(!raster && denoise!=RDNA_LEARNED,"variance filtering needs paths without --learned");
        denoise=RDNA_VARIANCE;
    }
    h_assert(rdna_quality(load64(c+8),samples,bounces,denoise,exposure),"render settings");
    let history=orb_arg(argc,argv,"--temporal","0");let select=orb_arg(argc,argv,"--object","0");
    let saturation=orb_arg(argc,argv,"--saturation","4096");let contrast=orb_arg(argc,argv,"--contrast","4096");
    let cube=b_option(argc,argv,"--lut",0);
    if history || select || cube || saturation!=4096 || contrast!=4096 {
        h_assert(!raster,"linear grading needs the path renderer");
        let p=path_look_create(width,height,history,select,orb_arg(argc,argv,"--object-gain","4096"),saturation,contrast,cube);
        h_assert(p,"invalid grade or LUT");store64(c+184,p);
    }
    orb_inputs(c,argc,argv);
    let save=b_option(argc,argv,"--save-edit",0);let edit=b_option(argc,argv,"--edit",0);
    if edit {
        let s=orb_show(c);let q=cine_load(edit);h_assert(q,"timeline load");
        h_assert(load64(q+8)>=42,"timeline lacks Orbit channels");
        cine_sequence_free(load64(s));store64(s,q);
    }
    if save {h_assert(cine_save(load64(orb_show(c)),save),"timeline save");}
    let shutter=cine_shutter_us(fps,1,angle*1000);let f=0;
    let resume=b_option(argc,argv,"--resume",0);let bake=b_option(argc,argv,"--bake",0);
    if bake || resume {
        h_assert(!asset && !load64(c+192),"physics cache requires the orbital sequence");
        let s=orb_show(c);
        let at=orbit_cache_time(s,t*1000+cine_frame_us(start,fps,1),shutter,samples);
        if resume {
            h_assert(orbit_restore(s,resume,at),"invalid, incompatible or future physics checkpoint");
            h_print(2,h_cat3("Restored physics at ",h_int(load64(load64(load64(s+16))))," ms\n"));
        }
        if bake {
            h_assert(!raw && !exr && !deep && frames==1 && !orb_flag(argc,argv,"--capture"),"bake saves a checkpoint only");
            h_assert(damage_save(orbit_damage(s,at),bake),"physics checkpoint write failed");
            h_print(2,h_cat3("Saved physics at ",h_int(at)," ms\n"));
            orb_project_close(c);hsa_close();return 0;
        }
    }
    let bytes=width*height*(4<<wide);let rgba=0;
    let movie=0;let surface=0;
    if mp4 {
        movie=orb_record_open(argc,argv,dir,path,width,height,fps,1,frames,1,0);
        h_assert(movie,"MP4 recording options, format, kernels or destination");
    }
    if scene || orb_record_device(movie) {surface=h_take(8);}
    if scene || !surface {
        rgba=alloc(bytes);
        if rgba<=0 {orb_record_abort(movie);h_die("frame allocation");}
    }
    let bits=8<<wide;if scene || orb_record_hdr(movie) {bits=0;}
    while f<frames {
        let center=t*1000+cine_frame_us(f+start,fps,1);
        let mark=h_mark();
        if surface {store64(surface,orb_record_target(movie));}
        let error=orb_picture(c,width,height,center,fps,shutter,samples,bits,deep,rgba,surface);
        if error {orb_record_abort(movie);h_die(error);}
        if movie {
            let p=rgba;if surface {p=load64(surface);}
            if !orb_record_picture(movie,p,surface!=0) {orb_record_abort(movie);h_die("MP4 frame failed");}
        }else if raw {
            if scene {h_assert(!hsa_download(rgba,load64(surface),bytes),"linear readback");}
            h_assert(h_write(1,rgba,bytes)==bytes,"RGBA pipe failed");
        }
        else if !only {h_assert(path_png(path,rgba,width,height),"PNG failed");}
        if exr {h_assert(rdna_exr(load64(c+8),exr,space,compress),"EXR failed");}
        if deep {h_assert(rdna_deep(load64(c+8),deep,space),"deep EXR failed");}
        if frames>1 && (f%fps==0 || f+1==frames) {h_print(2,h_cat3("frame ",h_int(start+f),"\n"));}
        h_reset(mark);f=f+1;
    }
    if movie {h_assert(orb_record_close(movie),"MP4 publication failed");}
    if rgba {syscall(11,rgba,bytes,0,0,0,0);}
    orb_project_close(c);hsa_close();return 0;
}
