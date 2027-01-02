// Build through scripts/build.py to resolve the current checkout's host library.
import "engine";
import "human";
import "stage.flex";
import "@BUILD_LIB@";

fn look_number(argc,argv,key,default_value) {
    let value=b_option(argc,argv,key,default_value);
    if load8(value)==45 {return -h_number(value+1);}
    return h_number(value);
}
fn look_stat(e,label,id) {h_print(1,h_cat(label,h_int(engine_stat(e,id))));}
fn look_stats(e,label) {
    h_print(1,h_cat3(label," ",engine_preview_method_name(e)));
    look_stat(e,"  triangles ",ENGINE_TRIANGLES);look_stat(e,"  transforms ",ENGINE_TRANSFORMS);
    look_stat(e,"  draws ",ENGINE_DRAW_CALLS);look_stat(e,"  dispatches ",ENGINE_DISPATCHES);
    look_stat(e,"  builds ",ENGINE_AS_BUILDS);look_stat(e,"  geometry B ",ENGINE_GEOMETRY_BYTES);
    look_stat(e,"  uploaded B ",ENGINE_UPLOAD_BYTES);look_stat(e,"  present B ",ENGINE_PRESENT_BYTES);
    look_stat(e,"  GPU B ",ENGINE_GPU_BYTES);look_stat(e,"  frame us ",ENGINE_FRAME_US);
    look_stat(e,"  grid ",ENGINE_RAY_WIDTH);look_stat(e," x ",ENGINE_RAY_HEIGHT);
    h_print(1,"\n");
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let path=b_option(argc,argv,"--cast",0);h_assert(path,"pass --cast FILE.fcast");
    // Keep a single immutable mapping alive for all retained surfaces.
    // Large casts can exceed the host helper's 64 MiB text-file limit.
    let fd=syscall(2,path,0x80000,0,0,0,0);h_assert(fd>=0,h_cat("cannot open ",path));
    let size=syscall(8,fd,0,2,0,0,0);h_assert(size>=32 && size<=1073741800,"invalid cast size");
    let bytes=syscall(9,0,size,1,2,fd,0);h_close(fd);h_assert(bytes>0,"cannot map .fcast");
    let photo=0;let bench=0;let i=1;
    while i<argc {
        let arg=load64(argv+i*8);
        if h_equal(arg,"--photo") {photo=1;}
        if h_equal(arg,"--stats") {bench=1;}
        if h_equal(arg,"--validate") {
            h_assert(likeness_validate(bytes,size),"invalid .fcast");syscall(11,bytes,size,0,0,0,0);return 0;
        }
        i=i+1;
    }
    let w=look_number(argc,argv,"--width",h_int(lk_u32(bytes+16)));
    let h=look_number(argc,argv,"--height",h_int(lk_u32(bytes+20)));
    let actor=look_number(argc,argv,"--actor","0");let view=look_number(argc,argv,"--view","0");
    let mode=look_number(argc,argv,"--mode","0");let turn=look_number(argc,argv,"--turn","0")*1000;
    let pitch=look_number(argc,argv,"--pitch","0")*1000;let zoom=look_number(argc,argv,"--zoom","1000");
    let action=look_number(argc,argv,"--action","0");let ms=look_number(argc,argv,"--ms","0");
    let gaze=look_number(argc,argv,"--gaze","0")*1000;
    let out=b_option(argc,argv,"--out","likeness.png");
    let frames=look_number(argc,argv,"--frames","1");
    let duration=look_period(view,action);
    h_assert(frames>0 && (frames==1 || (duration && frames<=duration)),
        "--frames needs an animated clip and at most one frame per millisecond");
    h_assert(en_dimensions(w,h),"unsupported viewport, pass --width and --height within the SDK limits");
    let e=engine_open(0,w,h,4096,ENGINE_AUTO);h_assert(e,"cannot open engine");
    let s=look_open(e,bytes,size);h_assert(s,"invalid .fcast");
    // Sample exactly one loop on the retained scene. Omit the duplicated
    // endpoint so looping the numbered frames never pauses at the seam.
    let frame=0;
    while frame<frames {
        let name=out;let time=ms;
        if frames>1 {
            name=h_cat3(out,h_int(frame),".png");
            time=ms+(duration*frame+frames/2)/frames;
        }
        h_assert(look_frame(s,actor,view,mode,turn,pitch,zoom,action,time,gaze),"cannot stage actor");
        if photo {
            h_assert(engine_photo(e,name,ENGINE_AUTO,0,0,0),"photo failed");
            h_print(1,h_cat3(engine_photo_method_name(e),"  ",name));
            look_stat(e,"  samples ",ENGINE_SAMPLES);h_print(1,"\n");
        }else {
            h_assert(engine_render(e),"render failed");
            while engine_refining(e) {h_assert(engine_render(e),"refine failed");}
            h_assert(engine_capture(e,name),"capture failed");
            if !frame || bench {look_stats(e,"Preview");}
        }
        frame=frame+1;
    }
    if bench {
        let skin=look_skin(s,actor,0);let p=likeness_person(skin);
        h_assert(human_play(p,HUMAN_WALK) && likeness_step(skin,162) && engine_render(e),"warmup failed");
        h_assert(likeness_step(skin,23) && engine_render(e),"warmup failed");
        while engine_refining(e) {h_assert(engine_render(e),"refine failed");}
        h_assert(engine_render(e),"idle failed");look_stats(e,"Settled");
        h_assert(likeness_step(skin,17) && engine_render(e),"walk failed");look_stats(e,"Walking");
    }
    look_free(s);engine_close(e);syscall(11,bytes,size,0,0,0,0);return 0;
}
