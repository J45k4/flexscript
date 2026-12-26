import "../../libs/gui/overlay.flex";
import "../../libs/render/rdna.flex";
import "../../libs/render/rdna_film/present.flex";
import "capture.flex";
import "options.flex";
import "take.flex";
import "director-game.flex";
import "flight-audio.flex";

fn pilot_hud(s,w,job) {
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
        let keys="WASD Steer    SPACE Boost    V View    P Light    R Retry";
        if hud_w>=780 {
            keys="WASD   Steer      SPACE   Boost      V   Camera      P   Path tracing      R   Restart";
            if job {keys=hud_join(keys,"      F10   Movie");}
            keys=hud_join(keys,"      ESC   Exit");
        }else if job {keys=hud_join(keys,"    F10 Movie");}
        hud_center(hud_bold,hud_w/2,hud_h-20,keys,0xf4f6fb);
    }else {
        let msg="COURSE CLEAR";if status<0 {msg="GATE MISSED";accent=0xffab7d;}
        hud_tint(0,hud_h/2-55,hud_w,110,0x040a18,213);
        hud_center(hud_brand,hud_w/2,hud_h/2-12,msg,accent);
        let keys="R   Fly again       ESC   Exit";
        if job {keys="R   Fly again       F10   Save movie       ESC   Exit";}
        hud_center(hud_body,hud_w/2,hud_h/2+17,keys,0xf4f6fb);
    }
    if job && load64(job+56) && net_now()<load64(job+64) {
        hud_tint(0,hud_h-74,hud_w,32,0x040a18,213);
        hud_center(hud_bold,hud_w/2,hud_h-58,load64(job+56),0x94effe);
    }
    return 0;
}
fn pilot_draw(device,w,show,s,quality,hud,rig,capture,target,monitor,job) {
    let t=load64(s+48)*1000/120;
    pilot_scene_at(s,show,w,quality,s,t,t,rig);
    if capture==2 {
        if target {return rdna_draw_linear_into(device,w,hud_w,hud_h,monitor,target,hud_w*hud_h*8);}
        return rdna_draw_linear_surface(device,w,hud_w,hud_h,monitor);
    }
    if capture {
        if target {return rdna_draw_into(device,w,hud_w,hud_h,target,hud_w*hud_h*4);}
        return rdna_draw_surface(device,w,hud_w,hud_h);
    }
    if !rdna_draw(device,w,hud_w,hud_h,hud_pixels,0) {return 0;}
    if hud {pilot_hud(s,w,job);}return hud_pixels;
}
fn pilot_drive(s,keys) {
    let x=(load8(keys+7)||load8(keys+79))-(load8(keys+4)||load8(keys+80));
    let y=(load8(keys+26)||load8(keys+82))-(load8(keys+22)||load8(keys+81));
    if load8(keys+21) {return pilot_reset(s);}
    return pilot_tick(s,x*3270,y*3270,load8(keys+44)!=0);
}

// Keep the game recording clock on simulation ticks. One tick is exactly
// 400 stereo samples. A display update can advance up to 15 ticks (125 ms)
// beyond a partially filled picture, or the initial still in windowed play.
fn pilot_capture_voice(stride) {
    let track=score_track(PILOT_EFFECT_TAIL+400);h_assert(track,"flight audio buffer");
    let a=h_take(24+(stride+15)*1600);
    store64(a,track);store64(a+8,pilot_live_voice());store64(a+16,stride+15);
    bytes_fill(a+24,0,stride*1600);return a;
}
fn pilot_capture_tick(a,s,i) {
    h_assert(i>=0 && i<load64(a+16) &&
             pilot_live_pcm(load64(a),load64(a+8),s,1,400,a+24+i*1600),"flight audio tick");
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let width=orb_arg(argc,argv,"--width","1280");let height=orb_arg(argc,argv,"--height","720");
    let limit=orb_arg(argc,argv,"--frames","0");let play=orb_flag(argc,argv,"--replay");
    let output=b_option(argc,argv,"--record",0);let playback=b_option(argc,argv,"--playback",0);
    let rig=pilot_rig(b_option(argc,argv,"--rig","chase"));let recorder=0;let take=0;
    let data=0;
    if playback {
        h_assert(!output && !play,"choose one playback source");
        // Keep the validated input packets for F10, including ticks that
        // fall between display frames at large --ticks values.
        data=h_read(playback);take=pilot_take_decode(data,h_file_size);
        h_assert(take,"invalid flight recording");play=1;
    }
    if output {recorder=pilot_recorder();h_assert(recorder,"flight recorder");}
    let display=orb_flag(argc,argv,"--window") || !play;
    let job=director_game_open(argc,argv,display);let history=0;
    if job {history=load64(job);}
    let raw=orb_flag(argc,argv,"--raw");
    h_assert(!raw || !display,"--raw requires a headless replay");
    let quality=orb_arg(argc,argv,"--quality","1");let shot=b_option(argc,argv,"--capture",0);
    let hud=!orb_flag(argc,argv,"--clean");let stride=orb_arg(argc,argv,"--ticks","2");
    h_assert(width>=520 && height>=260 && width<=4096 && height<=4096 && stride>0 && stride<=240,"invalid game settings");
    let mp4=orb_record_requested(argc,argv,shot);let movie=0;let capture=0;
    let sound=0;
    if orb_flag(argc,argv,"--sound") {
        h_assert(mp4 && !orb_flag(argc,argv,"--audio"),"--sound needs a movie or replay and cannot be combined with --audio");
        sound=pilot_capture_voice(stride);
    }
    let replay_path=b_option(argc,argv,"--instant-replay",0);
    let clean_record=mp4 && (!hud || orb_flag(argc,argv,"--capture-clean"));
    if clean_record && !raw && !display {hud=0;}
    if mp4 {
        h_assert(!((width|height)&1),"MP4 requires even dimensions");
        h_assert((!output || (!h_equal(shot,output) && !h_equal(replay_path,output))) &&
                 (!playback || (!h_equal(shot,playback) && !h_equal(replay_path,playback))),
                 "use separate movie and flight paths");
    }
    h_assert(hsa_open() && (!hud || hud_paint_open()),"game initialization");
    // Let the display copy land directly in the HUD canvas. The recorder
    // consumes the untinted VRAM surface on its own queue.
    let screen=0;
    if clean_record && (display || raw) && orb_device_requested(argc,argv) {
        screen=hsa_alloc_host(width*height*4);
    }
    h_assert(hud_canvas_from(width,height,screen),"game canvas");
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
        director_watch(job,load64(win),1);
    }
    if mp4 {
        // A clean recording can take the device surface before drawing
        // the player's HUD. Only presentation then needs an RGBA download.
        let surface=clean_record && ((!display && !raw) || orb_device_requested(argc,argv));
        if h_equal(b_option(argc,argv,"--codec","h264"),"hevc10") {surface=1+(hud && !clean_record);}
        movie=orb_record_start(argc,argv,dir,shot,width,height,120,stride,0,surface,display,sound!=0);
        h_assert(movie,"MP4 recording options, format, kernels or destination");
        capture=surface && orb_record_device(movie);
        if orb_record_hdr(movie) {capture=2;}
    }
    let f=0;let start=net_now();let then=start;let accumulator=0;let pending=stride;
    let running=1;let held=0;let cursor=0;
    while running && (!limit || f<limit) {
        let keys=0;
        if win {
            keys=ffi_call(getkeys,0,0,0,0,0,0);
            let down=(load8(keys+25)!=0)|((load8(keys+19)!=0)<<1)|((load8(keys+66)!=0)<<2);
            if (down&1) && !(held&1) {rig=(rig+1)%3;}
            if (down&2) && !(held&2) {
                h_assert(rdna_select(device,1-rdna_mode(device)),"renderer switch");then=net_now();
            }
            if replay_path && (down&4) && !(held&4) {
                if orb_record_snapshot(movie) {h_print(2,h_cat3("Saved replay ",replay_path,"\n"));}
                else {h_print(2,"No complete replay available\n");}
            }
            held=down;
        }
        if take {
            let before=cursor;cursor=gas_min(load64(take+8),cursor+stride);
            if history {h_assert(director_played(history,data,before,cursor),"director playback history");}
            if sound {
                let i=0;
                while i<stride {
                    pilot_capture_tick(sound,take+32+80*gas_min(before+i+1,cursor),i);i=i+1;
                }
            }
            bytes_copy(s,take+32+80*cursor,80);
            if cursor==load64(take+8) {running=0;}
        }else if play {
            let i=0;
            while i<stride && !pilot_state(s) {
                pilot_auto(s);i=i+1;
                if sound {pilot_capture_tick(sound,s,i-1);}
                if history {h_assert(director_tick(history,s),"director replay history");}
                if recorder {h_assert(pilot_record_step(recorder,s),"record tick");}
            }
            // Hold the final state for the remainder of a short picture.
            if sound {while i<stride {pilot_capture_tick(sound,s,i);i=i+1;}}
        }else {
            let now=net_now();accumulator=accumulator+label_clamp(now-then,0,125)*120;then=now;
            while accumulator>=1000 {
                pilot_drive(s,keys);accumulator=accumulator-1000;pending=pending+1;
                if sound {pilot_capture_tick(sound,s,pending-1);}
                if history {h_assert(director_tick(history,s),"director game history");}
                if recorder {h_assert(pilot_record_step(recorder,s),"record tick");}
            }
        }
        // A replay advances once per frame. A live frame can cover multiple
        // ticks, so keep duplicates on a reusable renderer-owned surface.
        if play {pending=stride;}
        let target=0;let monitor=0;
        if capture==2 && (win || raw || hud) {monitor=hud_pixels;}
        if capture && pending>=stride && pending<2*stride {target=orb_record_target(movie);}
        let pixels=pilot_draw(device,w,show,s,quality,hud && !clean_record,rig,capture,target,monitor,job);
        if !pixels {orb_record_abort(movie);h_die("game renderer");}
        f=f+1;
        // Finish reading the slot for the display before handing it off.
        if capture==2 && hud && !clean_record {
            if !orb_record_overlay(movie,hud_pixels,0) {orb_record_abort(movie);h_die("HDR monitor");}
            pilot_hud(s,w,job);
            if !orb_record_overlay(movie,hud_pixels,1) {orb_record_abort(movie);h_die("HDR overlay");}
        }else if capture==1 && (win || raw) {
            let err=0;
            if screen {err=hsa_call("hsa_memory_copy",screen,pixels,width*height*4,0,0,0);}
            else {err=hsa_download(hud_pixels,pixels,width*height*4);}
            if err {orb_record_abort(movie);h_die("game display readback");}
        }
        if movie {
            let used=0;
            while pending>=stride {
                if sound && !orb_record_pcm(movie,sound+24+used*1600,stride*400) {
                    orb_record_abort(movie);h_die("game AAC samples");
                }
                if !orb_record_picture(movie,pixels,capture) {orb_record_abort(movie);h_die("game MP4 frame");}
                pending=pending-stride;used=used+stride;
            }
            if sound && used && pending {bytes_copy(sound+24,sound+24+used*1600,pending*1600);}
        }
        if hud && clean_record {pilot_hud(s,w,job);}
        if raw {h_assert(h_write(1,hud_pixels,width*height*4)==width*height*4,"game RGBA pipe");}
        if win && !film_present(win) {running=0;}
        director_button(job,keys,f);
        if win && play {
            let delay=start+load64(s+48)*1000/120-net_now();
            if delay>0 {syscall(7,0,0,delay,0,0,0);}
        }
        if play && pilot_state(s) {running=0;}
    }
    let elapsed=gas_max(1,net_now()-start);
    h_print(2,h_cat3("checkpoints ",h_int(pilot_checkpoints(s))," / 8\n"));
    h_print(2,h_cat3("frames ",h_int(f),"\n"));h_print(2,h_cat3("elapsed (ms) ",h_int(elapsed),"\n"));
    if movie {h_assert(orb_record_close(movie),"game MP4 publication");}
    else if shot {h_assert(path_png(shot,hud_pixels,width,height),"game capture");}
    if sound {score_drop(load64(sound));}
    if play && !take && !limit && !win {h_assert(pilot_state(s)==1,"flight trial failed");}
    if recorder && game_replay_recorded(recorder) {h_assert(pilot_record_save(recorder,output),"save recording");}
    pilot_record_close(recorder);pilot_take_close(take);
    if win {director_watch(job,load64(win),0);}
    film_window_close(win);
    pilot_close(s);orbit_close(show);scene_drop(w);rdna_destroy(device);
    hud_paint_close();hsa_free(screen);
    director_game_finish(job);hsa_close();return 0;
}
