// flexscript examples/render/atelier.flex --live
// Drag to turn, wheel to zoom, Space to pause. 1–4 select a person,
// V changes view, A cycles actions, L changes light, H hair and T tops.
// B varies the build, R shuffles, Backspace resets and S writes a .human file.
import "engine";
import "atelier-scene.flex";
import "../../scripts/lib/build.flex";

fn atelier_save(p,path) {
    let n=human_profile_bytes();let buf=engine_buffer(n);
    h_assert(human_pack(p,buf,n)==n,"profile encoding failed");
    h_save_bytes(path,buf,n,420);engine_buffer_free(buf,n);return 1;
}
fn atelier_stat(e,label,stat) {
    h_print(1,h_cat(label,h_int(engine_stat(e,stat))));return 0;
}
fn atelier_info(s,label) {
    let e=atelier_engine(s);
    h_print(1,h_cat3(label,"  ",engine_preview_method_name(e)));
    atelier_stat(e,"  triangles ",ENGINE_TRIANGLES);atelier_stat(e,"  transforms ",ENGINE_TRANSFORMS);
    atelier_stat(e,"  draws ",ENGINE_DRAW_CALLS);atelier_stat(e,"  dispatches ",ENGINE_DISPATCHES);
    atelier_stat(e,"  builds ",ENGINE_AS_BUILDS);atelier_stat(e,"  geometry B ",ENGINE_GEOMETRY_BYTES);
    atelier_stat(e,"  uploaded B ",ENGINE_UPLOAD_BYTES);atelier_stat(e,"  present B ",ENGINE_PRESENT_BYTES);
    atelier_stat(e,"  GPU B ",ENGINE_GPU_BYTES);atelier_stat(e,"  frame us ",ENGINE_FRAME_US);
    atelier_stat(e,"  grid ",ENGINE_RAY_WIDTH);atelier_stat(e," x ",ENGINE_RAY_HEIGHT);
    h_print(1,"\n");return 1;
}
fn atelier_live(s,ms,path) {
    let e=atelier_engine(s);let last=gui_ticks();let play=1;let down=0;let mx=0;let my=0;let dirty=1;
    let turn=load64(s+48);let pitch=load64(s+56);let zoom=load64(s+64);let view=load64(s+40);
    while engine_running(e) {
        let ev=engine_poll(e);
        while ev {
            let kind=gui_event_kind(ev);let k=gui_event_code(ev);
            if kind==GUI_EXPOSE || kind==GUI_RESIZE {dirty=1;}
            if kind==GUI_MOUSE_DOWN {down=1;mx=gui_event_x(ev);my=gui_event_y(ev);}
            if kind==GUI_MOUSE_MOVE && down {
                turn=turn+(gui_event_x(ev)-mx)*275;pitch=game_clamp(pitch+(gui_event_y(ev)-my)*130,-12000,48000);
                mx=gui_event_x(ev);my=gui_event_y(ev);dirty=1;
            }
            if kind==GUI_MOUSE_UP || (kind==GUI_FOCUS && !k) {down=0;dirty=1;}
            if kind==GUI_WHEEL {zoom=game_clamp(zoom+gui_event_dy(ev)*75,600,2200);dirty=1;}
            if kind==GUI_KEY_DOWN && !gui_event_repeat(ev) {
                let p=atelier_person(s);dirty=1;
                if k==41 {return 1;}
                if k>=30 && k<=33 {atelier_select(s,k-30);}
                if k==44 {play=!play;}
                if k==25 {view=(view+1)%5;zoom=1000;}
                if k==4 {
                    let clip=(load64(s+72)+1)%5;
                    if clip==HUMAN_WALK || clip==HUMAN_JOG {
                        if view==ATELIER_FACE {view=ATELIER_BODY;}
                        if view==ATELIER_SHEET {view=ATELIER_CAST;}
                        if !turn || turn==351500 {turn=45000;}
                        play=1;zoom=930;pitch=1100;
                    }
                    ms=0;atelier_action(s,clip,play*190);
                }
                if k==15 {atelier_light(s,(load64(s+88)+1)%3);}
                if k==11 {human_hair(p,(human_get(p,HUMAN_HAIR)+1)%8);}
                if k==23 {human_wear(p,HUMAN_TEE+(human_get(p,HUMAN_TOP)-HUMAN_TEE+1)%7);}
                if k==5 {human_vary_build(p,gui_ticks(),125);}
                if k==21 {human_seed(p,gui_ticks());}
                if k==42 {atelier_reset(s);}
                if k==22 {atelier_save(p,path);}
                if k==GUI_KEY_LEFT {turn=turn-12000;}
                if k==GUI_KEY_RIGHT {turn=turn+12000;}
            }
            ev=engine_poll(e);
        }
        if !engine_running(e) {return 1;}
        let now=gui_ticks();
        if play && human_period(load64(s+72)) {ms=ms+game_clamp(now-last,0,100);dirty=1;}
        last=now;
        if dirty {
            if !engine_interacting(e,down || (play && human_period(load64(s+72)))) ||
               !atelier_view(s,view,turn,pitch,zoom) || !atelier_frame(s,ms) || !engine_render(e) {return 0;}
            dirty=0;
        }else if engine_refining(e) {if !engine_render(e) {return 0;}}
        else {gui_wait(200);}
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let title=0;let photo=0;let bench=0;let i=1;
    while i<argc {
        let arg=load64(argv+i*8);
        if h_equal(arg,"--live") {title="Atelier  /  Flexscript";}
        if h_equal(arg,"--photo") {photo=1;}
        if h_equal(arg,"--stats") {bench=1;}
        i=i+1;
    }
    let w=h_number(b_option(argc,argv,"--width","840"));let h=h_number(b_option(argc,argv,"--height","960"));
    let e=engine_open(title,w,h,1152,ENGINE_AUTO);let s=atelier_scene(e);
    h_assert(s,"cannot open the studio");
    let p=atelier_select(s,h_number(b_option(argc,argv,"--person","0")));
    h_assert(p,"use --person 0, 1, 2 or 3");
    let seed=b_option(argc,argv,"--seed",0);
    if seed {human_seed(p,h_number(seed));}
    let path=b_option(argc,argv,"--load",0);
    if path {
        let data=h_read(path);
        h_assert(human_unpack(p,data,h_file_size),"invalid .human profile");
    }
    let vary=b_option(argc,argv,"--vary",0);
    if vary {human_vary_build(p,h_number(vary),125);}
    let save=b_option(argc,argv,"--save",0);
    if save {atelier_save(p,save);}else {save="atelier.human";}
    let pose=h_number(b_option(argc,argv,"--pose","1"));let ms=h_number(b_option(argc,argv,"--time","0"));
    let view=h_number(b_option(argc,argv,"--view","0"));
    let turn=h_number(b_option(argc,argv,"--turn","351500"));
    let pitch=h_number(b_option(argc,argv,"--pitch","1100"));
    let zoom=h_number(b_option(argc,argv,"--zoom","1000"));
    h_assert(atelier_view(s,view,turn,pitch,zoom) && atelier_light(s,h_number(b_option(argc,argv,"--light","0"))) &&
        atelier_action(s,pose,0) && atelier_frame(s,ms),"invalid studio settings");
    if title {h_assert(atelier_live(s,ms,save),"studio frame failed");}
    else {
        engine_profile(e,ENGINE_FULL,16667);
        let output=b_option(argc,argv,"--capture","atelier.png");
        if photo {
            h_assert(engine_photo(e,output,ENGINE_AUTO,0,0,0),"photo failed");
            h_print(1,h_cat3(engine_photo_method_name(e),"  ",output));atelier_stat(e,"  samples ",ENGINE_SAMPLES);h_print(1,"\n");
        }else {
            let frames=h_number(b_option(argc,argv,"--frames","16"));i=0;
            h_assert(frames>=1 && frames<=65,"invalid --frames");
            while i<frames && (!i || engine_refining(e)) {h_assert(engine_render(e),"frame failed");i=i+1;}
            h_assert(engine_capture(e,output),"capture failed");atelier_info(s,"Preview");
        }
        if bench {
            h_assert(atelier_action(s,HUMAN_WALK,0) && atelier_frame(s,162) && engine_render(e),"warm-up failed");
            h_assert(atelier_frame(s,185) && engine_render(e),"warm-up failed");
            while engine_refining(e) {h_assert(engine_render(e),"refinement failed");}
            h_assert(engine_render(e),"idle frame failed");atelier_info(s,"Settled");
            h_assert(atelier_frame(s,202) && engine_render(e),"walk frame failed");atelier_info(s,"Walking");
        }
    }
    atelier_free(s);return 0;
}
