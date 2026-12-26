import "../../libs/gui/overlay.flex";
import "../../libs/render/rdna.flex";
import "../../libs/render/rdna_film/present.flex";
import "../../libs/video/mp4_encode.flex";
import "../../libs/video/rdna_capture.flex";
import "options.flex";
import "take.flex";

fn pilot_hud(s,w) {
    let score=pilot_checkpoints(s);let status=pilot_state(s);let edge=24;
    let accent=0x94effe;
    if load64(s+72) && load64(s+48)-load64(s+72)<44 {accent=0x80ffc0;}
    hud_tint(0,0,hud_w,63,0x040a18,138);
    hud_text(hud_brand,edge,25,"PERIAPSIS",0xffffff);
    hud_text(hud_small,edge,45,"ORBITAL FLIGHT TRIAL",accent);
    let j=0;
    while j<PILOT_GATES {
        let col=0x52667c;if j<score {col=accent;}else if j==score {col=0xffc674;}
        hud_rect(hud_w/2-78+j*20,42,16,3,col);j=j+1;
    }
    hud_center(hud_bold,hud_w/2,23,hud_join(hud_join("GATES   ",hud_number(score)),"   /   8"),0xffffff);
    hud_right(hud_time_font,hud_w-edge,22,hud_clock(load64(s+48)*1000/120,24),0xffffff);
    hud_right(hud_small,hud_w-edge,44,hud_join(hud_fixed(load64(s+40),1000,2),"  M/S"),accent);
    if !status {
        let p=pilot_gate(s,score);
        let root=s+128;let mark=h_mark();let q=h_take(24);
        sc_apply(q,root+64,mm(load64(p)),mm(load64(p+8)),mm(load64(p+16)));
        if cine_project(q,w,load64(q)+load64(root+40),load64(q+8)+load64(root+48),load64(q+16)+load64(root+56)) {
            let tx=label_clamp(hud_w/2+(load64(q)*hud_h>>16),18,hud_w-19);
            let ty=label_clamp(hud_h/2-(load64(q+8)*hud_h>>16),86,hud_h-47);
            hud_line(tx-8,ty-5,tx,ty,accent);hud_line(tx,ty,tx+8,ty-5,accent);
            hud_line(tx-8,ty-4,tx,ty+1,accent);hud_line(tx,ty+1,tx+8,ty-4,accent);
        }
        h_reset(mark);
        hud_tint(0,hud_h-38,hud_w,38,0x040a18,178);
        let keys="WASD Steer     SPACE Boost     V Camera     P Light     R Retry";
        if hud_w>=780 {keys="WASD   Steer        SPACE   Boost        V   Camera        P   Path tracing        R   Restart        ESC   Exit";}
        hud_center(hud_bold,hud_w/2,hud_h-20,keys,0xf4f6fb);
    }else {
        let msg="COURSE CLEAR";if status<0 {msg="GATE MISSED";accent=0xffab7d;}
        hud_tint(0,hud_h/2-55,hud_w,110,0x040a18,213);
        hud_center(hud_brand,hud_w/2,hud_h/2-12,msg,accent);
        hud_center(hud_body,hud_w/2,hud_h/2+17,"Press R to fly again",0xf4f6fb);
    }
    return 0;
}
fn pilot_draw(device,w,show,s,quality,hud,rig,capture) {
    let t=load64(s+48)*1000/120;
    pilot_scene_at(s,show,w,quality,s,t,t,rig);
    if capture {
        let surface=rdna_draw_surface(device,w,hud_w,hud_h);
        return video_rdna_capture_yuv(capture,surface,hud_w*hud_h*4);
    }
    if !rdna_draw(device,w,hud_w,hud_h,hud_pixels,0) {return 0;}
    if hud {pilot_hud(s,w);}return hud_pixels;
}
fn pilot_drive(s,keys) {
    let x=(load8(keys+7)||load8(keys+79))-(load8(keys+4)||load8(keys+80));
    let y=(load8(keys+26)||load8(keys+82))-(load8(keys+22)||load8(keys+81));
    if load8(keys+21) {return pilot_reset(s);}
    return pilot_tick(s,x*3270,y*3270,load8(keys+44)!=0);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let width=orb_arg(argc,argv,"--width","1280");let height=orb_arg(argc,argv,"--height","720");
    let limit=orb_arg(argc,argv,"--frames","0");let play=orb_flag(argc,argv,"--replay");
    let output=b_option(argc,argv,"--record",0);let playback=b_option(argc,argv,"--playback",0);
    let rig=pilot_rig(b_option(argc,argv,"--rig","chase"));let recorder=0;let take=0;
    if playback {
        h_assert(!output && !play,"choose one playback source");
        take=pilot_take_open(playback);h_assert(take,"invalid flight recording");play=1;
    }
    if output {recorder=pilot_recorder();h_assert(recorder,"flight recorder");}
    let display=orb_flag(argc,argv,"--window") || !play;
    let raw=orb_flag(argc,argv,"--raw");
    h_assert(!raw || !display,"--raw requires a headless replay");
    let quality=orb_arg(argc,argv,"--quality","1");let shot=b_option(argc,argv,"--capture",0);
    let hud=!orb_flag(argc,argv,"--clean");let stride=orb_arg(argc,argv,"--ticks","2");
    h_assert(width>=520 && height>=260 && width<=4096 && height<=4096 && stride>0 && stride<=240,"invalid game settings");
    let mp4=vid_mp4_suffix(shot);let movie=0;let capture=0;
    if mp4 {
        h_assert(!((width|height)&1),"MP4 requires even dimensions");
        h_assert((!output || !h_equal(shot,output)) && (!playback || !h_equal(shot,playback)),
                 "use separate movie and flight paths");
    }
    h_assert(hsa_open() && (!hud || hud_paint_open()) && hud_canvas(width,height),"game initialization");
    let dir=b_option(argc,argv,"--kernels","build/orbit/");
    let mode=RDNA_PREVIEW;if orb_flag(argc,argv,"--path") {mode=RDNA_FILM;}
    let device=rdna_create(dir,mode);let w=orbit_world();
    h_assert(device && w,"game renderer and world");
    let show=orbit_new(dir,quality,32);
    h_assert(rdna_quality(device,orb_arg(argc,argv,"--samples","1"),orb_arg(argc,argv,"--depth","1"),
        orb_arg(argc,argv,"--denoise","1"),orb_arg(argc,argv,"--exposure","4096")),"path settings");
    let s=pilot_create();let win=0;let getkeys=0;
    h_assert(pilot_impact_args(s,argc,argv,display),"impact cache, grid or preload budget");
    if display {
        win=film_window(hud_pixels,width,height);
        ffi_call(film_sdl(load64(win),"SDL_SetWindowTitle"),load64(win+8),"Periapsis   /   Flight Trial",0,0,0,0);
        getkeys=film_sdl(load64(win),"SDL_GetKeyboardState");
    }
    if mp4 {
        // A live flight can stop or restart at any tick. Keep the screen
        // overlays when present and only bypass RGBA for a clean replay.
        if !hud && !display && !raw {capture=video_rdna_capture_open(dir,width,height);}
        movie=video_mp4_record(shot,width,height,120,stride,orb_arg(argc,argv,"--keyint","48"),
                               orb_arg(argc,argv,"--qp","19"));
        h_assert(movie,"MP4 output path or video format");
    }
    let f=0;let start=net_now();let then=start;let accumulator=0;let pending=stride;
    let running=1;let held=0;let cursor=0;
    while running && (!limit || f<limit) {
        let keys=0;
        if win {
            keys=ffi_call(getkeys,0,0,0,0,0,0);
            let down=(load8(keys+25)!=0)|((load8(keys+19)!=0)<<1);
            if (down&1) && !(held&1) {rig=(rig+1)%3;}
            if (down&2) && !(held&2) {
                h_assert(rdna_select(device,1-rdna_mode(device)),"renderer switch");then=net_now();
            }
            held=down;
        }
        if take {
            cursor=gas_min(load64(take+8),cursor+stride);
            bytes_copy(s,take+32+80*cursor,80);
            if cursor==load64(take+8) {running=0;}
        }else if play {
            let i=0;
            while i<stride && !pilot_state(s) {
                pilot_auto(s);i=i+1;
                if recorder {h_assert(pilot_record_step(recorder,s),"record tick");}
            }
        }else {
            let now=net_now();accumulator=accumulator+label_clamp(now-then,0,125)*120;then=now;
            while accumulator>=1000 {
                pilot_drive(s,keys);accumulator=accumulator-1000;pending=pending+1;
                if recorder {h_assert(pilot_record_step(recorder,s),"record tick");}
            }
        }
        let pixels=pilot_draw(device,w,show,s,quality,hud,rig,capture);
        if !pixels {video_mp4_abort(movie);h_die("game renderer");}
        f=f+1;
        if movie {
            // Replay advances exactly once per output frame. Live capture
            // follows the simulation clock, including across restarts.
            if play {pending=stride;}
            while pending>=stride {
                let ok=0;
                if capture {ok=video_mp4_yuv(movie,pixels);}
                else {ok=video_mp4_frame(movie,pixels);}
                if !ok {video_mp4_abort(movie);h_die("game MP4 frame");}
                pending=pending-stride;
            }
        }
        if raw {h_assert(h_write(1,hud_pixels,width*height*4)==width*height*4,"game RGBA pipe");}
        if win && !film_present(win) {running=0;}
        if win && play {
            let delay=start+load64(s+48)*1000/120-net_now();
            if delay>0 {syscall(7,0,0,delay,0,0,0);}
        }
        if play && pilot_state(s) {running=0;}
    }
    let elapsed=gas_max(1,net_now()-start);
    h_print(2,h_cat3("checkpoints ",h_int(pilot_checkpoints(s))," / 8\n"));
    h_print(2,h_cat3("frames ",h_int(f),"\n"));h_print(2,h_cat3("elapsed (ms) ",h_int(elapsed),"\n"));
    if movie {h_assert(video_mp4_close(movie),"game MP4 publication");}
    else if shot {h_assert(path_png(shot,hud_pixels,width,height),"game capture");}
    video_rdna_capture_close(capture);
    if play && !take && !limit && !win {h_assert(pilot_state(s)==1,"flight trial failed");}
    if recorder && game_replay_recorded(recorder) {h_assert(pilot_record_save(recorder,output),"save recording");}
    pilot_record_close(recorder);pilot_take_close(take);
    film_window_close(win);
    pilot_close(s);orbit_close(show);scene_drop(w);rdna_destroy(device);
    hud_paint_close();hsa_close();return 0;
}
