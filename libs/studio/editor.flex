// Import this module and define orbit_preview(context,state,rgba,ids,w,h).
// The callback is the sole scene renderer. The host owns context and path.
import "overlay.flex";
import "input.flex";
import "../gui/sdl3-surface.flex";

global stu_sdl_lib=0;
global stu_window=0;
global stu_source=0;
global stu_presenter=0;
global stu_event=0;
global stu_video=0;
global stu_window_w=0;
global stu_window_h=0;
global stu_typing=0;
global stu_scroll_fraction=0;
global stu_system_error=0;

fn stu_log(text){
    if text{syscall(1,2,text,label_len(text),0,0,0);}
    syscall(1,2,"\n",1,0,0,0);return 0;
}
fn stu_sdl(name,a,b,c,d,e,f){
    let proc=ffi_symbol(stu_sdl_lib,name);
    if !proc{stu_system_error=name;return 0;}
    return ffi_call(proc,a,b,c,d,e,f);
}
fn stu_window_error(){
    if stu_system_error{return stu_log(stu_system_error);}
    let error=stu_sdl("SDL_GetError",0,0,0,0,0,0);
    if error && load8(error){return stu_log(error);}return stu_log("Studio window operation failed");
}
// SDL3 mouse coordinates and wheel deltas are IEEE binary32 words in the event.
fn stu_sdl_number(p,scale){
    let bits=bytes_load32(p);let exponent=(bits>>23)&255;
    if exponent<100 || exponent>150{return 0;}
    let n=((bits&8388607)|8388608)*scale;
    n=label_round(n,1<<(150-exponent));if bits>>31{return -n;}return n;
}
fn stu_window_size(){
    let scratch=stu_event+128;
    if !(stu_sdl("SDL_GetWindowSize",stu_window,scratch,scratch+4,0,0,0)&255){return 0;}
    let w=bytes_load32(scratch);let h=bytes_load32(scratch+4);
    if w<1 || h<1{return 1;}
    stu_window_w=w;stu_window_h=h;
    // Keep the entire interface reachable on small screens and cap the
    // software backbuffer on very large displays. Map pointer events inversely.
    if w<1024{h=h*1024/w;w=1024;}if h<720{w=w*720/h;h=720;}
    if w>2560{h=h*2560/w;w=2560;}if h>1600{w=w*1600/h;h=1600;}
    w=label_clamp(w,1024,2560);h=label_clamp(h,720,1600);
    if stu_source && hud_w==w && hud_h==h{stu_dirty=1;return 1;}
    if stu_source{stu_sdl("SDL_DestroySurface",stu_source,0,0,0,0,0);stu_source=0;}
    if stu_drag || stu_down_id{stu_cancel_drag();}
    if (w!=hud_w || h!=hud_h) && !stu_layout(w,h){return stu_log("Cannot allocate studio canvas");}
    stu_source=stu_sdl("SDL_CreateSurfaceFrom",w,h,0x16762004,hud_pixels,w*4,0);
    if !stu_source{return 0;}
    stu_reveal();stu_dirty=1;
    return stu_sdl("SDL_SetSurfaceBlendMode",stu_source,0,0,0,0,0)&255;
}
fn stu_window_open(){
    stu_sdl_lib=ffi_open("libSDL3.so.0");stu_system_error=0;
    if !stu_sdl_lib{return stu_log("Studio requires SDL3");}
    stu_event=alloc(256);if stu_event<=0{return stu_log("Cannot allocate studio event buffer");}
    if !(stu_sdl("SDL_SetHintWithPriority","SDL_FRAMEBUFFER_ACCELERATION","0",2,0,0,0)&255){return stu_window_error();}
    if !(stu_sdl("SDL_InitSubSystem",32,0,0,0,0,0)&255){return stu_window_error();}
    stu_video=1;stu_scroll_fraction=0;
    let w=1440;let h=864;
    let display=stu_sdl("SDL_GetPrimaryDisplay",0,0,0,0,0,0);
    if display && (stu_sdl("SDL_GetDisplayUsableBounds",display,stu_event,0,0,0,0)&255){
        w=label_clamp(bytes_load32(stu_event+8)-48,800,w);h=label_clamp(bytes_load32(stu_event+12)-72,540,h);
    }
    stu_window=stu_sdl("SDL_CreateWindow",hud_join("Orbit Studio  /  ",stu_filename),w,h,32,0,0);
    if !stu_window{return stu_window_error();}
    stu_presenter=sdl_pixels_open(stu_sdl_lib,stu_window);
    if !stu_presenter{return stu_log(sdl_pixels_error(0));}
    stu_sdl("SDL_SetWindowMinimumSize",stu_window,800,540,0,0,0);
    if !stu_window_size(){return stu_window_error();}return 1;
}
fn stu_window_close(){
    if stu_typing{stu_sdl("SDL_StopTextInput",stu_window,0,0,0,0,0);stu_typing=0;}
    if stu_source{stu_sdl("SDL_DestroySurface",stu_source,0,0,0,0,0);stu_source=0;}
    stu_presenter=sdl_pixels_close(stu_presenter);
    if stu_window{stu_sdl("SDL_DestroyWindow",stu_window,0,0,0,0,0);stu_window=0;}
    if stu_video{stu_sdl("SDL_QuitSubSystem",32,0,0,0,0,0);stu_video=0;}
    if stu_sdl_lib{ffi_close(stu_sdl_lib);stu_sdl_lib=0;}
    stu_event=hud_release(stu_event,256);return 0;
}
fn stu_present(){
    let status=sdl_pixels_send(stu_presenter,stu_source);
    if !status{stu_system_error=sdl_pixels_error(stu_presenter);return 0;}
    if status==2{stu_dirty=1;}
    return 1;
}
fn stu_sync_typing(){
    if stu_edit && !stu_typing{
        if !(stu_sdl("SDL_StartTextInput",stu_window,0,0,0,0,0)&255){return 0;}stu_typing=1;
    }else if !stu_edit && stu_typing{
        stu_sdl("SDL_StopTextInput",stu_window,0,0,0,0,0);stu_typing=0;
    }return 1;
}
fn stu_native_event(e){
    let type=bytes_load32(e);
    if type==0x100 || type==0x210{
        if stu_drag || stu_down_id{stu_cancel_drag();}
        if stu_submit(){stu_request_close();}
    }else if type==0x206 || type==0x207{
        if !stu_window_size(){return 0;}
    }else if type==0x204 || type==0x20b{stu_dirty=1;}
    else if type==0x20f{
        if stu_drag || stu_down_id{stu_cancel_drag();}stu_hot=0;stu_dirty=1;
    }else if type==0x1000{stu_drop_link(load64(e+40));}
    else if type==0x300{stu_key_down(bytes_load32(e+24),bytes_load32(e+32)&65535,load8(e+37));}
    else if type==0x303{stu_entry_text(load64(e+24));}
    else if type>=0x400 && type<=0x403{
        let at=e+28;if type==0x403{at=e+36;}
        let x=stu_sdl_number(at,hud_w)/stu_window_w;let y=stu_sdl_number(at+4,hud_h)/stu_window_h;
        let mods=stu_sdl("SDL_GetModState",0,0,0,0,0,0)&65535;
        if type==0x400{stu_motion(x,y,mods);}
        else if type==0x401{stu_press(x,y,load8(e+24),load8(e+26),mods);}
        else if type==0x402{stu_release_button(x,y,load8(e+24),mods);}
        else{
            let amount=stu_sdl_number(e+28,120);if bytes_load32(e+32)==1{amount=-amount;}
            stu_scroll_fraction=stu_scroll_fraction+amount;
            stu_wheel(x,y,stu_scroll_fraction/120,mods);stu_scroll_fraction=stu_scroll_fraction%120;
        }
    }
    return stu_sync_typing();
}
fn stu_loop(){
    let then=stu_sdl("SDL_GetTicks",0,0,0,0,0,0);
    while !stu_exit{
        let before=stu_playing(stu_s);let events=0;
        while events<256 && !stu_exit && (stu_sdl("SDL_PollEvent",stu_event,0,0,0,0,0)&255){
            if !stu_native_event(stu_event){stu_window_error();return 1;}events=events+1;
        }
        if stu_exit{return 0;}
        let now=stu_sdl("SDL_GetTicks",0,0,0,0,0,0);
        if before && stu_tick(stu_s,now-then){stu_dirty=1;}then=now;
        if stu_dirty{stu_draw();if !stu_present(){stu_window_error();return 1;}}
        if stu_system_error{stu_window_error();return 1;}
        let wait=250;
        if stu_playing(stu_s){wait=41-(stu_sdl("SDL_GetTicks",0,0,0,0,0,0)-now);}
        if stu_refining(){stu_dirty=1;wait=0;}
        if wait>0{stu_sdl("SDL_WaitEventTimeout",0,wait,0,0,0,0);}
    }return 0;
}
fn studio_run(context,path){
    if !path || !load8(path){path="untitled.studio";}
    let s=studio_new();if !s{stu_log("Cannot allocate studio state");return 1;}
    let exists=syscall(21,path,0,0,0,0,0);
    if exists!=-2 && !studio_load(s,path){
        stu_log(load64(s+64));studio_free(s);return 1;
    }
    let result=1;
    if stu_ui_open(context,s,path,1440,864){
        if stu_window_open(){result=stu_loop();}
        stu_window_close();stu_ui_close();
    }else if tf_error{stu_log(tf_error);}else{stu_log("Cannot initialize studio UI");}
    studio_free(s);return result;
}
