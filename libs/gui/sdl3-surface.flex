// Present a completed, opaque SDL3 software surface on Linux. SDL owns the
// window, input, scaling policy and display connection throughout. No SDL
// renderer, EGL, GL context or extra display connection is needed.
//
// On Wayland, SDL 3.4 has no window framebuffer with acceleration disabled.
// Use the same wl_shm pool and bounded event handling as the native GUI.
// Only our registry, shm, buffers and sync callbacks use the private queue.
import "backends/wayland/client.flex";

// The Wayland client record has room for a size query at 416, then the
// borrowed SDL library, window and property set at 488, 496 and 504.
fn sdl_pixels_call(c,name,a,b,d,e,f,g){
    let proc=ffi_symbol(load64(c+488),name);
    if !proc{return wl_fail(c,name);}
    return ffi_call(proc,a,b,d,e,f,g);
}
fn sdl_pixels_property(c,name){
    return sdl_pixels_call(c,"SDL_GetPointerProperty",load64(c+504),name,0,0,0,0);
}
fn sdl_pixels_dispatch(meta,proxy,opcode,message,args,unused){
    let c=load64(meta+16);
    if load64(meta+8)!=1{return wl_dispatch(meta,proxy,opcode,message,args,0);}
    // Bind only wl_shm. In particular SDL already manages xdg-shell
    // configure events, viewports and fractional scaling for this surface.
    let id=bytes_load32(args);
    if opcode==0 && !load64(c+32) && wl_equal(load64(args+8),"wl_shm"){
        store64(c+32,wl_bind(c,id,wl_symbol(c,"wl_shm_interface"),1,6));
        store64(c+232,id);
    }else if opcode==1 && id==load64(c+232){
        wl_fail(c,"Wayland shared memory was removed");
    }
    return 0;
}
fn sdl_pixels_wayland(c){
    let display=sdl_pixels_property(c,"SDL.window.wayland.display");
    if !display{return wl_fail(c,"No Wayland display on SDL window");}
    let lib=ffi_open("libwayland-client.so.0");
    if !lib{return wl_fail(c,"Wayland client library unavailable");}
    store64(c,lib);store64(c+8,display);
    if !wl_symbol(c,"wl_proxy_marshal_array_flags"){return wl_fail(c,"Wayland client 1.20 or newer required");}
    let queue=wl_call(c,"wl_display_create_queue",display,0,0,0,0,0);
    if !queue{return wl_fail(c,"Wayland queue allocation failed");}
    store64(c+472,queue);store64(c+480,native_callback(sdl_pixels_dispatch));
    store64(c+128,wl_int(c,"wl_display_get_fd",display,0,0,0,0,0));
    let registry=wl_req(c,display,1,wl_symbol(c,"wl_registry_interface"),wl_args(c,0,0,0,0,0,0),0);
    store64(c+16,wl_watch(c,registry,1,0));
    if !load64(c+16) || !wl_sync(c) || load64(c+112){return 0;}
    if !load64(c+32){return wl_fail(c,"Compositor has no wl_shm");}
    return 1;
}
fn sdl_pixels_close(c){
    if !c{return 0;}
    if load64(c){
        let b=load64(c+160);
        while b{wl_destroy(c,load64(b),0);b=load64(b+48);}
        wl_client_free_listeners(c);
        if load64(c+472){wl_call(c,"wl_event_queue_destroy",load64(c+472),0,0,0,0,0);}
        wl_client_free_buffers(c);
        ffi_close(load64(c));
    }
    syscall(11,c,512,0,0,0,0);return 0;
}
fn sdl_pixels_open(lib,win){
    if !lib || !win{return wl_fail(0,"Missing SDL window");}
    let c=alloc(512);
    if c<=0{return wl_fail(0,"Cannot allocate software presenter");}
    bytes_fill(c,0,512);store64(c+488,lib);store64(c+496,win);
    let driver=sdl_pixels_call(c,"SDL_GetCurrentVideoDriver",0,0,0,0,0,0);
    if !driver{wl_fail(c,"No SDL video driver");return sdl_pixels_close(c);}
    if wl_equal(driver,"wayland"){
        store64(c+504,sdl_pixels_call(c,"SDL_GetWindowProperties",win,0,0,0,0,0)&4294967295);
        if !sdl_pixels_wayland(c){return sdl_pixels_close(c);}
    }
    return c;
}
fn sdl_pixels_error(c){
    if !c{return wl_error;}
    if load64(c+120){return load64(c+120);}
    let error=sdl_pixels_call(c,"SDL_GetError",0,0,0,0,0,0);
    if error && load8(error){return error;}
    return "SDL software presentation failed";
}
// Return 2 for temporary backpressure. Never overwrite an unreleased buffer
// or block input indefinitely if the compositor has stopped displaying us.
fn sdl_pixels_send(c,source){
    if !c || !source || load64(c+112){return 0;}
    let win=load64(c+496);
    if !load64(c){
        let dst=sdl_pixels_call(c,"SDL_GetWindowSurface",win,0,0,0,0,0);
        if !dst || !(sdl_pixels_call(c,"SDL_BlitSurfaceScaled",source,0,dst,0,1,0)&255){return 0;}
        return sdl_pixels_call(c,"SDL_UpdateWindowSurface",win,0,0,0,0,0)&255;
    }
    if wl_pending(c)<0{return wl_fail(c,"Wayland dispatch failed");}
    if load64(c+112){return 0;}
    if !(sdl_pixels_call(c,"SDL_GetWindowSizeInPixels",win,c+416,c+420,0,0,0)&255){return 0;}
    let w=bytes_load32(c+416);let h=bytes_load32(c+420);
    if !w || !h{return 2;}
    if w>16384 || h>16384 || w*h>24000000{return wl_fail(c,"Wayland framebuffer too large");}
    store64(c+72,w);store64(c+80,h);
    let b=wl_client_buffer(c);
    if !b && !load64(c+112){
        if !wl_client_wait(c,16){return 0;}
        b=wl_client_buffer(c);
    }
    if load64(c+112){return 0;}
    if !b{return 2;}
    let surface=sdl_pixels_property(c,"SDL.window.wayland.surface");
    if !surface{return wl_fail(c,"SDL window has no Wayland surface");}
    // wl_shm format 0 is ARGB8888. SDL performs scaling and byte conversion
    // from the engine's RGBA8 surface without changing the source pixels.
    let dst=sdl_pixels_call(c,"SDL_CreateSurfaceFrom",w,h,0x16362004,load64(b+8),w*4,0);
    if !dst{return 0;}
    let ok=sdl_pixels_call(c,"SDL_BlitSurfaceScaled",source,0,dst,0,1,0)&255;
    sdl_pixels_call(c,"SDL_DestroySurface",dst,0,0,0,0,0);
    if !ok{return 0;}
    store64(b+40,1);
    wl_req(c,surface,1,0,wl_args(c,load64(b),0,0,0,0,0),0);
    // Damage in surface coordinates covers the frame at any buffer scale.
    wl_req(c,surface,2,0,wl_args(c,0,0,2147483647,2147483647,0,0),0);
    wl_req(c,surface,6,0,0,0);
    let display=load64(c+8);
    if wl_int(c,"wl_display_flush",display,0,0,0,0,0)<0 && wl_int(c,"wl_display_get_error",display,0,0,0,0,0){
        return wl_fail(c,"Wayland connection lost");
    }
    return 1;
}
