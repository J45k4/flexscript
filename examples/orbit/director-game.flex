// F10 is independent of compressed F9 replay. Snapshot only inputs during
// play. After closing the window and releasing the game renderer, use the
// exact same movie path as the standalone director executable.
import "director-cli.flex";

// History belongs to the game. A standalone director gets its window
// from the saved simulation, even when opened with different settings.
fn director_game_seconds(argc,argv) {
    let name="--director-seconds";let i=1;
    while i<argc {
        if h_equal(load64(argv+8*i),name) {
            h_assert(!orb_flag(argc-i,argv+8*i,name),"duplicate director option --director-seconds");
            h_assert(i+1<argc,"--director-seconds needs a value");
            let seconds=h_number(load64(argv+8*(i+1)));
            h_assert(seconds<=ORB_DIRECTOR_MAX_SECONDS,h_cat("--director-seconds must be 0..",h_int(ORB_DIRECTOR_MAX_SECONDS)));
            return seconds;
        }
        i=i+1;
    }
    return ORB_DIRECTOR_DEFAULT_SECONDS;
}

// 0 history, 8 director argv, 16 snapshot path, 24 explicit destination,
// 32 queued, 40 F10 held, 48 scripted frame, 56/64 HUD note and expiry,
// 72 key-down event waiting for the game thread, 80 SDL watch callback.
fn director_game_open(argc,argv,display) {
    let path=b_option(argc,argv,"--director",0);let explicit=path!=0;
    let at=orb_arg(argc,argv,"--director-at","0");
    let seconds=director_game_seconds(argc,argv);
    if !seconds {
        h_assert(!explicit && !orb_flag(argc,argv,"--director-at"),"--director-seconds 0 disables --director and --director-at");
        return 0;
    }
    h_assert(!orb_flag(argc,argv,"--director-at") || (at && explicit),"--director-at needs a frame number and --director FILE.mp4");
    if !display && !path {return 0;}
    if !path {
        path=h_cat3("Orbit-",h_int(syscall(201,0,0,0,0,0,0)),h_cat3("-",h_int(syscall(39,0,0,0,0,0,0)),".mp4"));
    }
    h_assert(vid_mp4_suffix(path),"--director needs an MP4 destination");
    let stem=h_slice(path,h_len(path)-4);let source=h_cat(stem,".fxrp");let edit=h_cat(stem,".cine");
    let args=h_args("director","--flight",source,"--capture",path,"--save-edit");h_add(args,edit);
    let i=1;
    while i<argc {
        let name=load64(argv+8*i);
        if h_equal(name,"--capture") || h_equal(name,"--instant-replay") || h_equal(name,"--record") ||
           h_equal(name,"--playback") || h_equal(name,"--audio") || h_equal(name,"--director-audio") {
            let file=b_option(argc,argv,name,0);
            h_assert(!director_same(file,path) && !director_same(file,source) && !director_same(file,edit),
                "use a separate director filename stem for the MP4, FXRP and CINE files");
        }
        if h_equal(name,"--kernels") || h_equal(name,"--impact") || h_equal(name,"--impact-grid") {
            h_add(args,name);h_add(args,b_option(argc,argv,name,0));
        }else if h_starts(name,"--director-") && !h_equal(name,"--director-at") && !h_equal(name,"--director-seconds") {
            let key=h_cat("--",name+11);let n=director_option(key);
            h_assert(n && !h_equal(key,"--edit") && !h_equal(key,"--list"),h_cat("invalid game option ",name));
            h_add(args,key);if n==2 {h_add(args,b_option(argc,argv,name,0));}
        }
        i=i+1;
    }
    director_options(h_count(args),args+8);
    let job=h_zero(h_take(88),88);let h=director_history_seconds(seconds);h_assert(h,"director history");
    sc_v(job,h,args,source);store64(job+24,explicit);store64(job+48,at);return job;
}
fn director_queue(job) {
    let mark=h_mark();let h=load64(job);let path=load64(job+16);
    let ok=director_snapshot(h,path);
    if ok {
        store64(job+32,1);store64(job+56,"Replay saved    /    Movie renders on exit");
        h_print(2,h_cat3("Director saved ",path,h_cat3("  ticks ",h_int(cine_history_count(h)),"  rendering on exit\n")));
    }else {
        let msg="Could not save director replay";if !cine_history_count(h) {msg="No flight ticks to save yet";}
        store64(job+56,msg);h_print(2,h_cat(msg,"\n"));
    }
    store64(job+64,net_now()+3300);h_reset(mark);return ok;
}
// A quick tap can begin and end between the game's keyboard polls. SDL
// may call a watch on another thread, so only latch the edge here. Input
// history, file publication and the HUD stay on the main thread.
fn director_event(job,event,a,b,c,d) {
    if bytes_load32(event)==0x300 && bytes_load32(event+24)==67 && !load8(event+37) {
        atomic_exchange64(job+72,1);
    }
    return 1;
}
fn director_watch(job,lib,enable) {
    if !job {return 0;}
    if enable {
        let cb=native_callback(director_event);
        if !(ffi_call(ffi_symbol(lib,"SDL_AddEventWatch"),cb,job,0,0,0,0)&255) {return 0;}
        store64(job+80,cb);
    }else if load64(job+80) {
        ffi_call(ffi_symbol(lib,"SDL_RemoveEventWatch"),load64(job+80),job,0,0,0,0);
        store64(job+80,0);
    }
    return 1;
}
// SDL scancode 67 is F10. A deterministic one-based display frame can
// inject the same button press during headless playback or an SDL test.
fn director_button(job,keys,frame) {
    if !job {return 0;}
    let down=(!load64(job+80) && keys && load8(keys+67)) || (frame && frame==load64(job+48));
    let pressed=atomic_exchange64(job+72,0) || (down && !load64(job+40));store64(job+40,down);
    return pressed && director_queue(job);
}
fn director_game_finish(job) {
    if !job {return 0;}
    if load64(job+24) && !load64(job+32) {
        h_assert(!load64(job+48),"director frame was not reached");
        h_assert(director_queue(job),"director snapshot failed");
    }
    cine_history_free(load64(job));
    if load64(job+32) {
        let args=load64(job+8);return director_cli(h_count(args),args+8);
    }
    return 0;
}
