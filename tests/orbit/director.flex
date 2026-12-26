// CPU-only coverage of the film source, edit and the SDL scancode path.
// The optional --output DIR/ also supplies test fixtures to director.sh.
import "../../libs/test.flex";
import "../../examples/orbit/director-game.flex";

fn trial_history(h,s) {
    pilot_reset(s);if !director_tick(h,s) {return 0;}
    while !pilot_state(s) {pilot_auto(s);if !director_tick(h,s) {return 0;}}
    return pilot_state(s)==1;
}
fn trial_source(r) {return director_source_decode(game_replay_bytes(r),game_replay_size(r));}
fn trial_fixture(r,dir,file) {
    if dir {ft_require(pilot_record_save(r,h_cat(dir,file)),"save flight fixture");}
    return 0;
}
fn test_history(dir) {
    let h=director_history();let s=pilot_create();let ordinary=pilot_recorder();
    ft_ok(!director_reel(h) && !cine_history_push(h,2,0,0),"reject empty history and tick gaps");
    while !pilot_state(s) {
        pilot_auto(s);h_assert(director_tick(h,s) && pilot_record_step(ordinary,s),"capture both histories");
    }
    let count=load64(s+48);
    ft_ok(director_tick(h,s) && cine_history_count(h)==count,"held finish does not evict action");
    let one=director_reel(h);ft_require(one,"first snapshot");
    ft_eq(game_replay_size(one),game_replay_size(ordinary),"normal FXRP size");
    ft_bytes_eq(game_replay_bytes(one),game_replay_bytes(ordinary),game_replay_size(one),"normal FXRP compatibility");
    trial_fixture(one,dir,"auto.fxrp");
    let i=1;
    while i<7 {ft_ok(trial_history(h,s),"retry");i=i+1;}
    let reel=director_reel(h);ft_require(reel,"wrapped snapshot");
    ft_eq(load64(game_replay_bytes(reel)+8),ORB_DIRECTOR_PROTOCOL,"original series format at default length");
    let src=trial_source(reel);ft_require(src,"checked series");
    ft_eq(load64(src+8),3600,"exactly thirty seconds of motion");
    ft_eq(load64(src),4,"three complete attempts and a partial first run");
    let run=director_run(src,0);let skip=4*count-3600;
    ft_eq(load64(run+16),skip,"preroll ticks are hidden");
    let a=load64(run+24);
    pilot_take_sample(s,a,director_local_us(run,0));
    ft_eq(load64(s+48),skip,"first visible state");
    pilot_take_sample(s,a,director_local_us(run,director_ms(load64(run+8))*1000));
    ft_eq(load64(s+48),count,"segment endpoint is exact");
    let q=director_plan(src,0,0);ft_require(director_valid(src,q),"wrapped edit");
    i=1;
    while i<4 {
        let next=director_run(src,i);let ms=director_ms(load64(next));
        ft_eq(director_run_at(src,ms),next,"new take at retry");
        ft_eq(director_run_at(src,ms-1),director_run(src,i-1),"old take until retry");
        ft_eq(director_local_us(next,ms*1000),0,"reset camera and simulation clock");
        i=i+1;
    }
    let bad=cine_sequence(1,1,1);cine_cut(bad,0,10,0,0,30000,-1);
    ft_ok(!director_valid(src,bad),"reject a shutter that spans a restart");
    cine_sequence_free(bad);cine_sequence_free(q);
    trial_fixture(reel,dir,"thirty.fxrp");
    let blob=game_replay_bytes(reel);let bytes=game_replay_size(reel);
    ft_ok(!director_source_decode(blob,bytes-1),"truncated last event");
    store64(blob+64,skip+1);ft_ok(!trial_source(reel),"invalid preroll");store64(blob+64,skip);
    store64(blob+152,load64(blob+152)^1);
    ft_ok(!trial_source(reel),"hidden tick checksum mismatch");
    ft_bytes_eq(game_replay_bytes(one),game_replay_bytes(ordinary),game_replay_size(one),"snapshot survived ring reuse");
    director_source_close(src);cine_record_free(reel);cine_record_free(one);
    cine_history_free(h);pilot_record_close(ordinary);pilot_close(s);return 0;
}
fn test_window(dir) {
    let args=h_args("game",0,0,0,0,0);
    let job=director_game_open(h_count(args),args+8,1);
    ft_require(job,"windowed director enabled by default");
    ft_eq(load64(load64(job)),3600,"default window");director_game_finish(job);
    args=h_args("game","--director-seconds","0",0,0,0);
    job=director_game_open(h_count(args),args+8,1);
    ft_ok(!job && !director_watch(job,0,1) && !director_button(job,0,1) &&
          !director_watch(job,0,0) && !director_game_finish(job),"zero disables history and F10");
    ft_ok(!director_history_seconds(-1) && !director_history_seconds(0) &&
          !director_history_seconds(121),"history allocation bounds");
    args=h_args("game","--director-seconds","1","--director-preset","draft",0);
    ft_ok(!director_game_open(h_count(args),args+8,0),"duration alone does not start a headless director");
    job=director_game_open(h_count(args),args+8,1);ft_require(job,"one second window");
    let h=load64(job);let s=pilot_create();ft_require(trial_history(h,s),"one full run");
    let count=load64(s+48);let r=director_reel(h);ft_require(r,"short snapshot");
    let p=game_replay_bytes(r);let src=trial_source(r);ft_require(src,"decode a single trimmed flight");
    ft_eq(load64(src+8),120,"one second visible");ft_eq(load64(src),1,"single run");
    let run=director_run(src,0);
    pilot_take_sample(s,load64(run+24),director_local_us(run,0));
    ft_eq(load64(s+48),count-120,"first tick after hidden preroll");
    pilot_take_sample(s,load64(run+24),director_local_us(run,1000000));
    ft_eq(load64(s+48),count,"short window ends at the saved tick");
    trial_fixture(r,dir,"one.fxrp");director_source_close(src);
    bytes_store32(p+68,240);ft_ok(!trial_source(r),"reject incorrect whole-second preroll");
    bytes_store32(p+68,120);bytes_store32(p+64,count-240);
    ft_ok(!trial_source(r),"reject preroll changed by one second");
    cine_record_free(r);director_game_finish(job);

    args=h_args("game","--director-seconds","120",0,0,0);
    job=director_game_open(h_count(args),args+8,1);ft_require(job,"two minute window");
    h=load64(job);let i=0;
    while i<2 {ft_require(trial_history(h,s),"retry before filling the window");i=i+1;}
    r=director_reel(h);src=trial_source(r);ft_require(src,"decode partially filled history");
    ft_eq(load64(src+8),2*count,"no padding before the first run");
    p=game_replay_bytes(r);
    bytes_store32(p+68,14399);ft_ok(!trial_source(r),"reject fractional window");
    bytes_store32(p+68,14520);ft_ok(!trial_source(r),"reject oversized window");
    director_source_close(src);cine_record_free(r);
    while i<20 {ft_require(trial_history(h,s),"long history retry");i=i+1;}
    r=director_reel(h);src=trial_source(r);ft_require(src,"read two minute snapshot");
    ft_eq(load64(src+8),14400,"full two minute window");
    ft_eq(load64(src),14,"wrapped history spans fourteen attempts");
    let q=director_plan(src,0,0);ft_require(director_valid(src,q),"long automatic edit");
    ft_ok(cine_cut_count(q)>load64(src)+64,"edit can exceed the old cut capacity");
    let slow=director_recut(q,0,-1,20);
    ft_require(director_valid(src,slow),"slowest full-length retime");
    ft_eq(director_end(slow),600000,"retimed duration");
    trial_fixture(r,dir,"long.fxrp");
    cine_sequence_free(slow);cine_sequence_free(q);director_source_close(src);
    cine_record_free(r);director_game_finish(job);pilot_close(s);return 0;
}
fn test_clocks(src) {
    let q=director_plan(src,0,0);let short=director_plan(src,1,0);
    ft_require(director_valid(src,q) && director_valid(src,short),"valid full and highlight edits");
    ft_ok(cine_cut_count(short)>=2 && director_end(short)<director_end(q),"automatic highlight selection");
    let run=director_run(src,0);let k=0;let exact=1;
    while k<load64(src+8) {
        let us=cine_frame_us(k,120,1);
        if director_local_us(run,us)!=us {exact=0;}k=k+1;
    }
    ft_ok(exact,"normal speed preserves every game tick before the rounded edit endpoint");
    ft_eq(director_local_us(run,director_ms(k)*1000),cine_frame_us(k,120,1),"precise final tick");
    let last=0;let seen=0;let slow=0;let at=0;let continuous=1;let i=0;
    while i<cine_cut_count(q) {
        let c=cine_cut_at(q,i);let rig=cine_shot(c);seen=seen|(1<<rig);
        ft_eq(load64(c+24),last,"continuous source endpoints");
        ft_eq(cine_source_us(q,c,load64(c)*1000-25000),last*1000,"open shutter held in this shot");
        ft_ok(sc_abs(cine_source_us(q,c,load64(c+8)*1000+25000)-load64(c+32)*1000)<45,
              "close shutter held in this shot");
        if i {ft_ne(rig,cine_shot(cine_cut_at(q,i-1)),"alternate angles");}
        last=load64(c+32);i=i+1;
    }
    ft_eq(seen,31,"five distinct rigs");ft_eq(last,director_ms(load64(src+8)),"full source covered");
    last=0;
    while at<director_end(q)*1000 {
        let c=cine_find_cut_us(q,at);let t=cine_source_us(q,c,at);let rate=cine_source_rate(q,c,at);
        if !c || t<last || t-last>1100 {continuous=0;}
        if rate>0 && rate<32768 {slow=slow+1;}
        last=t;at=at+1000;
    }
    ft_ok(continuous && slow>300,"smooth motion with a slow pass and no jump at a cut");
    ft_eq(last,director_ms(load64(src+8))*1000,"hold exact finish");
    let alt=director_recut(q,2,1,50);ft_require(director_valid(src,alt),"retimed edit");
    let c=cine_cut_at(alt,1);
    ft_eq(cine_shot(c),1,"per-shot rig");ft_eq(cine_source_rate(alt,c,load64(c)*1000),32768,"half speed");
    ft_bytes_eq(cine_cut_at(alt,0),cine_cut_at(q,0),48,"prior shot preserved");
    ft_bytes_eq(cine_cut_at(alt,2)+16,cine_cut_at(q,2)+16,32,"following camera and action preserved");
    ft_ok(!director_recut(q,999,1,0) && !director_recut(q,1,5,0) && !director_recut(q,1,2,4000),"edit bounds");
    let args=h_args("director","--preset","4k",0,0,0);let p=director_settings(h_count(args),args+8,q);
    ft_require(p,"4K preset");ft_eq(load64(p),3840,"UHD width");ft_eq(load64(p+8),2160,"UHD height");
    ft_ok(load64(p+16)>=24 && load64(p+24)>=3 && load64(p+64)>0,"multi-bounce moving shutter");
    cine_sequence_free(alt);cine_sequence_free(q);cine_sequence_free(short);return 0;
}
fn trial_in_frame(cam,pose,tmp,x,y,z) {
    let size=mm(PILOT_HULL_MM);
    sc_apply(tmp,pose+64,x*size/1000,y*size/1000,z*size/1000);
    return cine_project(tmp,cam,load64(pose+40)+load64(tmp),load64(pose+48)+load64(tmp+8),load64(pose+56)+load64(tmp+16)) &&
        sc_abs(load64(tmp))<54000 && sc_abs(load64(tmp+8))<30200;
}
fn test_angles(src) {
    let take=load64(director_run(src,0)+24);let s=pilot_create();
    let cam=cine_camera();let prev=cine_camera();let pose=h_zero(h_take(256),256);let tmp=h_take(24);
    let rig=0;
    while rig<5 {
        let ms=0;let swing=0;let framed=1;
        while ms*120<=load64(take+8)*1000 {
            let t=pilot_take_sample(s,take,ms*1000);
            pilot_pose(pose,s);pilot_view(cam,s,rig,t);director_optics(cam,rig,1920,1080);
            if !trial_in_frame(cam,pose,tmp,2460,24,0) || !trial_in_frame(cam,pose,tmp,-1850,251,-2140) ||
               !trial_in_frame(cam,pose,tmp,-1850,251,2140) {framed=0;}
            if ms%42==0 {
                if ms {
                    swing=gas_max(swing,sc_length(load64(cam+72)-load64(prev+72),
                        load64(cam+80)-load64(prev+80),load64(cam+88)-load64(prev+88)));
                }
                sc_words(prev,cam,120);
            }
            ms=ms+3;
        }
        ft_ok(framed && swing<7000,h_cat("both wings in frame and a continuous pan for ",director_angle(rig)));
        rig=rig+1;
    }
    pilot_close(s);cine_camera_free(cam);cine_camera_free(prev);return 0;
}
fn test_miss() {
    let s=pilot_create();let h=director_history();
    while !pilot_state(s) {pilot_tick(s,3270,0,1);director_tick(h,s);}
    let r=director_reel(h);let src=trial_source(r);let q=director_plan(src,1,0);
    ft_require(director_valid(src,q),"failed run remains filmable");
    let c=cine_cut_at(q,cine_cut_count(q)-1);
    ft_ok(pilot_state(s)<0 && load64(c+40)>=0 && load64(c+32)==director_ms(load64(s+48)),
        "highlight the actual missed gate");
    cine_sequence_free(q);director_source_close(src);cine_record_free(r);cine_history_free(h);pilot_close(s);return 0;
}
fn test_button(dir) {
    let args=h_args("game","--director",h_cat(dir,"key.mp4"),"--director-preset","draft",0);
    let job=director_game_open(h_count(args),args+8,1);let keys=h_zero(h_take(512),512);
    let s=pilot_create();let h=load64(job);pilot_auto(s);director_tick(h,s);
    store8(keys+66,1);ft_ok(!director_button(job,keys,1),"F9 independent");
    store8(keys+67,1);ft_ok(director_button(job,keys,2),"F10 saves the displayed tick");
    pilot_auto(s);director_tick(h,s);ft_ok(!director_button(job,keys,3),"held F10 ignored");
    let src=director_source_open(load64(job+16));ft_require(src,"read button snapshot");
    ft_eq(load64(src+8),1,"queued clip is immutable while playing");director_source_close(src);
    store8(keys+67,0);director_button(job,keys,4);store8(keys+67,1);
    ft_ok(director_button(job,keys,5),"second edge replaces snapshot");
    src=director_source_open(load64(job+16));ft_require(src,"second snapshot");
    ft_eq(load64(src+8),2,"new action included");director_source_close(src);
    cine_history_free(h);pilot_close(s);return 0;
}
fn test_events(dir) {
    let lib=ffi_open("libSDL3.so.0");
    ft_require(lib && (ffi_call(ffi_symbol(lib,"SDL_Init"),0x4000,0,0,0,0,0)&255),"SDL events");
    let push=ffi_symbol(lib,"SDL_PushEvent");let event=h_zero(h_take(128),128);
    let args=h_args("game","--director",h_cat(dir,"tap.mp4"),0,0,0);
    let job=director_game_open(h_count(args),args+8,1);let s=pilot_create();
    pilot_auto(s);director_tick(load64(job),s);ft_require(director_watch(job,lib,1),"install SDL watch");
    // Both events arrive before the next presentation, with no keyboard
    // state bit left set. Key repeat must not produce another request.
    store64(event,0x300);store64(event+24,67);store8(event+36,1);
    ft_require(ffi_call(push,event,0,0,0,0,0)&255,"push F10");
    store64(event,0x301);store8(event+36,0);
    ft_require(ffi_call(push,event,0,0,0,0,0)&255,"push release");
    ft_ok(director_button(job,0,1) && !director_button(job,0,2),"one queued render for a short tap");
    store64(event,0x300);store8(event+36,1);store8(event+37,1);
    ffi_call(push,event,0,0,0,0,0);ft_ok(!director_button(job,0,3),"ignore SDL key repeat");
    director_watch(job,lib,0);store8(event+37,0);ffi_call(push,event,0,0,0,0,0);
    ft_ok(!director_button(job,0,4),"remove SDL watch on shutdown");
    ffi_call(ffi_symbol(lib,"SDL_Quit"),0,0,0,0,0,0);ffi_close(lib);
    cine_history_free(load64(job));pilot_close(s);return 0;
}
fn main(argc,argv) {
    ft_init(argc,argv);let dir=b_option(argc,argv,"--output",0);
    if ft_case("thirty second input history across restarts") {test_history(dir);ft_end();}
    if ft_case("configurable director history and disabled F10") {test_window(dir);ft_end();}
    let s=pilot_create();let h=director_history();trial_history(h,s);let r=director_reel(h);let src=trial_source(r);
    if ft_case("highlight selection, shutter, source clock and recut") {test_clocks(src);ft_end();}
    if ft_case("camera framing and pan") {test_angles(src);ft_end();}
    if ft_case("missed gate") {test_miss();ft_end();}
    if dir && ft_case("F10 scancode and held-key debounce") {test_button(dir);ft_end();}
    if dir && orb_flag(argc,argv,"--sdl") && ft_case("short F10 tap through SDL") {test_events(dir);ft_end();}
    director_source_close(src);cine_record_free(r);cine_history_free(h);pilot_close(s);return ft_summary();
}
