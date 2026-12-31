// A Windows move/size loop runs inside SDL's pump until the mouse is
// released. Give that pump its own stack on the GUI thread. A timer can
// then yield a complete poll cycle to the application, including its
// ordinary update, rendering and presentation code. No concurrent SDL
// calls, nested application callbacks or changes of OpenGL thread.
global gw_main=0;
global gw_pump=0;
global gw_switch=0;
global gw_kernel=0;
global gw_user=0;
global gw_controls=0;
global gw_next_proc=0;
global gw_window_proc=0;
global gw_sdl_pump=0;
global gw_sdl_wait=0;
global gw_sdl_peep=0;
global gw_timeout=0;
global gw_in_pump=0;
global gw_suspended=0;
global gw_draining=0;
global gw_remaining=0;
global gw_expose=0;

fn gw_run(arg,b,c,d,e,f) {
    while 1 {
        if gw_timeout {ffi_call_i32(gw_sdl_wait,0,gw_timeout,0,0,0,0);}
        else {ffi_call(gw_sdl_pump,0,0,0,0,0,0);}
        ffi_call(gw_switch,gw_main,0,0,0,0,0);
    }
    return 0;
}
fn gw_resume(timeout) {
    gw_timeout=timeout;gw_in_pump=1;
    ffi_call(gw_switch,gw_pump,0,0,0,0,0);
    gw_in_pump=0;return 0;
}
fn gw_exposed_event(window_id) {
    gui__zero(gui__raw,64);gui__put32(gui__raw,512);
    gui__put32(gui__raw+8,window_id);store8(gui__raw+12,3);
    return gui__raw;
}
fn gw_proc(hwnd,msg,wp,lp,id,p) {
    // Use our own timer ID so SDL's timers and other subclass users
    // are unaffected. Yield only from the event fiber, never from a
    // synchronous window message sent during application rendering.
    msg=msg&0xffffffff;
    if msg==0x231 { // WM_ENTERSIZEMOVE
        ffi_call(ffi_symbol(gw_user,"SetTimer"),hwnd,id,16,0,0,0);
    }else if msg==0x232 || msg==0x82 { // WM_EXITSIZEMOVE, WM_NCDESTROY
        ffi_call(ffi_symbol(gw_user,"KillTimer"),hwnd,id,0,0,0,0);
        // The application can have drained every event while SDL is
        // still inside WaitEventTimeout. Wake that wait on release or
        // cancellation so it cannot block a subsequent poll or close.
        if msg==0x232 && gw_in_pump {
            ffi_call_i32(gw_sdl_peep,gw_exposed_event(load64(p+32)),1,0,0,0,0);
        }
    }else if msg==0x113 && wp==id { // WM_TIMER
        if gw_in_pump {
            gw_suspended=hwnd;gw_expose=load64(p+32);
            ffi_call(gw_switch,gw_main,0,0,0,0,0);
            gw_suspended=0;
        }
        return 0;
    }
    return ffi_call(gw_next_proc,hwnd,msg,wp,lp,0,0);
}
fn gw_start() {
    if gw_pump {return 1;}
    if !gw_kernel {
        gw_kernel=ffi_open("kernel32.dll");
        gw_user=ffi_open("user32.dll");
        gw_controls=ffi_open("comctl32.dll");
        if !gw_kernel || !gw_user || !gw_controls {return 0;}
        gw_next_proc=ffi_symbol(gw_controls,"DefSubclassProc");
        gw_switch=ffi_symbol(gw_kernel,"SwitchToFiber");
        gw_window_proc=native_callback(gw_proc);
        gw_sdl_pump=gui__symbol("SDL_PumpEvents");
        gw_sdl_wait=gui__symbol("SDL_WaitEventTimeout");
        gw_sdl_peep=gui__symbol("SDL_PeepEvents");
    }
    if !gw_next_proc || !gw_switch || !gw_sdl_pump || !gw_sdl_wait || !gw_sdl_peep {return 0;}
    gw_main=ffi_call(ffi_symbol(gw_kernel,"ConvertThreadToFiberEx"),0,1,0,0,0,0);
    if !gw_main {return 0;}
    gw_pump=ffi_call(ffi_symbol(gw_kernel,"CreateFiberEx"),0,1048576,1,native_callback(gw_run),0,0);
    if !gw_pump {
        ffi_call(ffi_symbol(gw_kernel,"ConvertFiberToThread"),0,0,0,0,0,0);
        gw_main=0;return 0;
    }
    return 1;
}
fn gw_attach(p) {
    let info=gui__zero(gui__scratch,72);
    gui__call("SDL_GetVersion",info,0,0,0,0,0);
    // SDL dummy and offscreen drivers have no native window to move.
    if !gui__int("SDL_GetWindowWMInfo",load64(p),info,0,0,0,0) || gui__u32(info+4)!=1 {return 1;}
    let hwnd=load64(info+8);
    if !gw_start() {return 0;}
    let attach=ffi_symbol(gw_controls,"SetWindowSubclass");
    if !attach || !ffi_call_i32(attach,hwnd,gw_window_proc,gw_window_proc,p,0,0) {return 0;}
    store64(p+680,hwnd);return 1;
}
fn gw_detach(p) {
    let hwnd=load64(p+680);if !hwnd {return 0;}
    // A program may close its window during a drag. Unwind DefWindowProc
    // before SDL frees the window or the GUI thread releases its pump.
    if gw_suspended==hwnd {
        let post=ffi_symbol(gw_user,"PostMessageW");
        ffi_call(post,hwnd,0x1f,0,0,0,0); // WM_CANCELMODE
        gw_resume(0);
        // Wine can release capture but keep the modal loop waiting for
        // button-up. Only signal this closing window if it yielded again.
        if gw_suspended==hwnd {ffi_call(post,hwnd,0x202,0,0,0,0);} // WM_LBUTTONUP
        while gw_suspended==hwnd {gw_resume(0);}
    }
    if gw_expose==load64(p+32) {gw_expose=0;}
    ffi_call(ffi_symbol(gw_controls,"RemoveWindowSubclass"),hwnd,gw_window_proc,gw_window_proc,0,0,0);
    store64(p+680,0);return 0;
}
fn gw_stop() {
    if !gw_pump {return 0;}
    ffi_call(ffi_symbol(gw_kernel,"DeleteFiber"),gw_pump,0,0,0,0,0);
    ffi_call(ffi_symbol(gw_kernel,"ConvertFiberToThread"),0,0,0,0,0,0);
    gw_main=0;gw_pump=0;gw_draining=0;gw_remaining=0;gw_expose=0;
    return 0;
}
// SDL_PeepEvents reads the queue without re-entering the suspended pump.
// Limit a drain to a snapshot so even a busy input queue reaches a frame.
fn gw_count() {return ffi_call_i32(gw_sdl_peep,0,0,1,0,65535,0);}
fn gw_wait(ms) {
    gw_draining=0;
    if gw_expose || gw_count()>0 {return 1;}
    gw_resume(ms);
    return gw_expose || gw_count()>0;
}
fn gw_poll() {
    if !gw_draining {
        if !gw_expose {gw_resume(0);}
        gw_remaining=gw_count();gw_draining=1;
    }
    if gw_remaining>0 && ffi_call_i32(gw_sdl_peep,gui__raw,1,2,0,65535,0)>0 {
        gw_remaining=gw_remaining-1;
        if gui__u32(gui__raw)==512 && load8(gui__raw+12)==3 && gui__u32(gui__raw+8)==gw_expose {
            gw_expose=0;
        }
        return 1;
    }
    if gw_expose {
        // Older SDL releases do not generate periodic EXPOSED events.
        gw_exposed_event(gw_expose);
        gw_expose=0;return 1;
    }
    gw_draining=0;return 0;
}
