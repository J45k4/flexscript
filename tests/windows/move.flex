// Drive the real Win32 modal loop on a private, noninteractive desktop.
// The main loop uses only the ordinary GUI API for drawing and input.
import "gui";
import "thread";
import "../../scripts/lib/host.flex";

global move_user=0;
global move_desktop=0;
global move_hwnd=0;
global move_tid=0;
global move_info=0;
global move_post=0;
global move_sleep=0;
global move_attach=0;

fn move_api(name) {
    let p=ffi_symbol(move_user,name);h_assert(p,name);return p;
}
fn move_active(info) {
    // GUITHREADINFO.flags, GUI_INMOVESIZE and hwndMoveSize on x64.
    store64(info,72);
    return ffi_call_i32(move_info,move_tid,info,0,0,0,0) && (load8(info+4)&2) && load64(info+40)==move_hwnd;
}
fn move_driver(info,b,c,d,e,f) {
    // The test must also exit if the application thread is stuck in SDL.
    if !ffi_call_i32(move_attach,move_desktop,0,0,0,0,0) {return 1;}
    if !ffi_call_i32(move_post,move_hwnd,0x112,load64(info+72),0,0,0) {return 2;} // WM_SYSCOMMAND
    let left=200;
    while left && !move_active(info) {
        ffi_call(move_sleep,10,0,0,0,0,0);left=left-1;
    }
    if left && load64(info+88) {
        // Let the application close the window itself. Release the drag
        // after one second only if the close failed to leave the OS loop.
        atomic_exchange32(info+80,2);
        let deadline=net_now()+1000;
        while move_active(info) && net_now()<deadline {ffi_call(move_sleep,5,0,0,0,0,0);}
        if !move_active(info) {return 0;}
    }else if left {ffi_call(move_sleep,400,0,0,0,0,0);}
    if !ffi_call_i32(move_post,move_hwnd,0x202,0,0,0,0) {return 3;} // WM_LBUTTONUP
    atomic_exchange32(info+80,1);
    return !left;
}

// Test ordinary release (0), gui_close (1) and gui_quit (2).
fn move_check(w,event,wait,closing) {
    while gui_poll(event) {}
    // Two GUITHREADINFO records, command, status, close mode, result and
    // the GUI thread's private input state.
    let info=alloc(176+256);let status=info+152;let result=info+168;let keys=info+176;
    // A posted SC_MOVE does not hold VK_LBUTTON. Modal loops that check
    // GetKeyState would end the drag as soon as the first timer fires.
    let set_state=move_api("SetKeyboardState");
    h_assert(info>0 && ffi_call_i32(move_api("GetKeyboardState"),keys,0,0,0,0,0),"read GUI thread key state");
    let previous=load8(keys+1);store8(keys+1,previous|128);
    h_assert(ffi_call_i32(set_state,keys,0,0,0,0,0),"hold VK_LBUTTON on the GUI thread");
    let command=0xf010;if wait {command=0xf002;} // SC_MOVE or SC_SIZE + WMSZ_RIGHT
    store64(info+144,command);store64(info+160,closing);
    let worker=thread_start(native_callback(move_driver),info+72);
    h_assert(worker>0,"start move release worker");
    let frames=0;let limit=net_now()+3500;let done=0;let elapsed= -1;
    while !done && net_now()<limit {
        // The wait timeout exceeds the entire hold. Frames must be triggered
        // by events, not by repeated expiry of the timeout.
        let ready=1;if wait {ready=gui_wait(2000);}
        let exposed=0;
        while gui_poll(event) {
            if gui_event_kind(event)==GUI_EXPOSE && gui_event_window(event)==w {exposed=1;}
        }
        if move_active(info) && ready && exposed {
            h_assert(gui_clear(w,frames*0x123456) && gui_present(w),"draw in move loop");
            frames=frames+1;
            if closing && frames>=3 && atomic_load32(status)==2 {
                let start=net_now();
                if closing==1 {h_assert(gui_close(w),"close during drag");}
                else {gui_quit();}
                elapsed=net_now()-start;done=1;
            }
        }else if atomic_load32(status)==1 {done=1;}
        if !wait && !done {gui_delay(5);}
    }
    store8(keys+1,previous);
    h_assert(ffi_call_i32(set_state,keys,0,0,0,0,0),"restore GUI thread key state");
    h_assert(!thread_join(worker,result) && !load64(result) && !thread_destroy(worker),"entered move loop");
    h_assert(done && !move_active(info),"left move loop");
    if closing {
        h_assert(atomic_load32(status)==2 && elapsed>=0 && elapsed<1000,"close blocked on mouse-up or wait timeout");
    }
    syscall(11,info,176+256,0,0,0,0);
    if wait {h_assert(frames>=3,"gui_wait stalled during resize");}
    else {h_assert(frames>=3,"gui_poll stalled during move");}
    return 1;
}

fn move_track(w) {
    let wm=alloc(72);gui__call("SDL_GetVersion",wm,0,0,0,0,0);
    h_assert(gui__int("SDL_GetWindowWMInfo",load64(gui__record(w)),wm,0,0,0,0) && gui__u32(wm+4)==1,"SDL Windows driver");
    move_hwnd=load64(wm+8);
    h_assert(move_hwnd && ffi_call_u32(move_api("GetWindowThreadProcessId"),move_hwnd,0,0,0,0,0)==move_tid,"test HWND");
    syscall(11,wm,72,0,0,0,0);return 1;
}

fn main() {
    move_user=ffi_open("user32.dll");h_assert(move_user,"user32.dll");
    move_tid=syscall(186,0,0,0,0,0,0);
    move_info=move_api("GetGUIThreadInfo");move_post=move_api("PostMessageW");
    move_attach=move_api("SetThreadDesktop");
    move_sleep=ffi_symbol(ffi_open("kernel32.dll"),"Sleep");h_assert(move_sleep,"Sleep");
    let name=h_cat("FlexscriptMove",h_int(syscall(39,0,0,0,0,0,0)));
    move_desktop=ffi_call(move_api("CreateDesktopA"),name,0,0,0,0x1ff,0);
    h_assert(move_desktop && ffi_call_i32(move_attach,move_desktop,0,0,0,0,0),"private desktop");
    let w=gui_open("Move test",320,200,GUI_RESIZABLE);
    h_assert(w && gui_canvas_open(w,1),"test window");
    move_track(w);
    let event=gui_event();
    move_check(w,event,0,0);
    move_check(w,event,1,0);
    let other=gui_open("Sibling",320,200,GUI_RESIZABLE);
    h_assert(other && gui_canvas_open(other,1),"sibling window");
    move_check(w,event,0,1);
    h_assert(gui_clear(other,0x552299) && gui_present(other),"sibling survived");
    move_track(other);
    move_check(other,event,1,2);
    w=gui_open("Reopened",320,200,GUI_RESIZABLE);
    h_assert(w,"reopen after drag");
    move_track(w);
    h_assert(ffi_call_i32(move_post,move_hwnd,0x10,0,0,0,0),"post WM_CLOSE");
    let closed=0;let limit=gui_ticks()+1000;
    while !closed && gui_ticks()<limit {
        gui_wait(50);
        while gui_poll(event) {
            if gui_event_kind(event)==GUI_CLOSE && gui_event_window(event)==w {closed=1;}
        }
    }
    h_assert(closed && gui_close(w),"close after move and resize");
    gui_quit();syscall(11,event,128,0,0,0,0);
    return 0;
}
