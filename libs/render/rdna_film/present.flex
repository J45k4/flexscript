// Display already-completed pixels through a software window surface.
// No renderer or graphics context is created. Offline mode never loads SDL.
import "../../gui/sdl3-surface.flex";

fn film_sdl(lib,name) {
    let proc=ffi_symbol(lib,name);
    if !proc {h_die(h_cat("Missing SDL symbol ",name));}
    return proc;
}
fn film_window(rgb,w,h) {
    let lib=ffi_open("libSDL3.so.0");h_assert(lib,"SDL3 is required for live preview");
    let hint=film_sdl(lib,"SDL_SetHintWithPriority");
    h_assert(ffi_call(hint,"SDL_FRAMEBUFFER_ACCELERATION","0",2,0,0,0)&255,"software surface unavailable");
    h_assert(ffi_call(film_sdl(lib,"SDL_Init"),32,0,0,0,0,0)&255,"SDL video initialization failed");
    let win=ffi_call(film_sdl(lib,"SDL_CreateWindow"),"Still Water / RDNA4",w,h,0,0,0);
    h_assert(win,"cannot open preview window");
    let src=ffi_call(film_sdl(lib,"SDL_CreateSurfaceFrom"),w,h,0x16762004,rgb,w*4,0);
    h_assert(src,"cannot wrap completed pixels");
    h_assert(ffi_call(film_sdl(lib,"SDL_SetSurfaceBlendMode"),src,0,0,0,0,0)&255,"opaque frame");
    let display=sdl_pixels_open(lib,win);
    if !display {h_die(sdl_pixels_error(0));}
    let p=alloc(256);h_assert(p>0,"preview window allocation");
    store64(p,lib);store64(p+8,win);store64(p+16,src);
    store64(p+24,film_sdl(lib,"SDL_PollEvent"));store64(p+32,display);
    store64(p+56,film_sdl(lib,"SDL_GetTicks"));
    return p;
}
fn film_ticks(p) {return ffi_call(load64(p+56),0,0,0,0,0,0);}
fn film_present(p) {
    let event=p+64;
    while ffi_call(load64(p+24),event,0,0,0,0,0)&255 {
        let type=load64(event)&4294967295;
        if type==0x100 || type==0x210 || (type==0x300 && (load64(event+24)&4294967295)==41) {return 0;}
    }
    let display=load64(p+32);
    if !sdl_pixels_send(display,load64(p+16)) {h_die(sdl_pixels_error(display));}
    return 1;
}
fn film_window_close(p) {
    if !p {return 0;}
    let lib=load64(p);
    sdl_pixels_close(load64(p+32));
    ffi_call(film_sdl(lib,"SDL_DestroySurface"),load64(p+16),0,0,0,0,0);
    ffi_call(film_sdl(lib,"SDL_DestroyWindow"),load64(p+8),0,0,0,0,0);
    ffi_call(film_sdl(lib,"SDL_Quit"),0,0,0,0,0,0);
    ffi_close(lib);syscall(11,p,256,0,0,0,0);return 0;
}
