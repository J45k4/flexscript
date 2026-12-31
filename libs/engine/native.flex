import "gl.flex";
import "rdna.flex";
import "film.flex";
import "rays.flex";
import "ray-film.flex";
import "photo.flex";
import "assets.flex";

// Native selection and lifetime. AUTO may fall back on any recoverable
// initialization, resource or frame failure. Explicit requests are strict.
fn en_clock(e) {
    let t=e+10560;
    if syscall(228,1,t,0,0,0,0) {return 0;}
    return load64(t)*1000000+load64(t+8)/1000;
}
fn en_canvas(e,title) {
    if !title {return 1;}
    let w=gui_open(title,engine_width(e),engine_height(e),GUI_RESIZABLE);if !w {return 0;}
    if !gui_canvas_open(w,1) {gui_close(w);return 0;}
    store64(e+48,w);return 1;
}
fn en_shutdown(e) {
    // Drop window-specific input but keep the opt-in across device recovery.
    // A replacement window can reacquire relative mode when it gains focus.
    let f=load64(e+17344);
    if f && load64(f+152) {engine_fps_controls(f,0);store64(f+152,1);}
    en_ray_close(e);
    if engine_backend(e)==ENGINE_GL {en_gl_close(e);}
    else {
        if engine_backend(e)==ENGINE_RDNA {en_rdna_close(e);}
        if load64(e+48) {gui_close(load64(e+48));store64(e+48,0);}
    }
    store64(e+24,0);store64(engine_packet(e)+184,0);store64(e+7528,0);return 1;
}
fn en_boot(e,request,dir,allow_gl) {
    let title=load64(e+488);
    if engine_pass_packet(e) {return allow_gl && !platform_macos() && en_gl_open(e,title);}
    if !platform_windows() && !platform_macos() && (request==ENGINE_AUTO || request==ENGINE_RDNA) && en_rdna_open(e,dir) {
        if en_canvas(e,title) {return 1;}
        en_shutdown(e);
    }
    if allow_gl && !platform_macos() && (request==ENGINE_AUTO || request==ENGINE_GL) && en_gl_open(e,title) {return 1;}
    if request==ENGINE_AUTO || request==ENGINE_SOFTWARE {
        if !en_canvas(e,title) {return 0;}
        store64(e+24,ENGINE_SOFTWARE);return 1;
    }
    return 0;
}
fn engine_open_with_kernels(title,w,h,capacity,backend,dir) {
    let e=en_create(w,h,capacity,backend);if !e {return 0;}
    store64(e+488,title);store64(e+7520,dir);
    if !en_boot(e,backend,dir,1) {return en_destroy(e);}
    return e;
}
fn engine_open(title,w,h,capacity,backend) {
    let lib=0;let dir=0;
    if !platform_windows() && !platform_macos() && (backend==ENGINE_AUTO || backend==ENGINE_RDNA) {
        lib=ffi_open("libc.so.6");
        if lib {
            let env=ffi_symbol(lib,"getenv");
            if env {dir=ffi_call(env,"FLEXSCRIPT_RDNA_KERNELS",0,0,0,0,0);}
        }
    }
    let e=engine_open_with_kernels(title,w,h,capacity,backend,dir);
    if lib {ffi_close(lib);}return e;
}
fn engine_create(w,h,capacity,backend) {return engine_open(0,w,h,capacity,backend);}
// Select a programmable device for AUTO. The fixed-function software and
// RDNA rasterizers cannot execute user-defined GPU functions.
fn en_pass_device(e) {
    if engine_backend(e)==ENGINE_GL {return 1;}
    if load64(e+32)!=ENGINE_AUTO {return 0;}
    en_shutdown(e);en_invalidate(e);
    if en_boot(e,ENGINE_GL,0,1) {return 1;}
    en_boot(e,ENGINE_AUTO,load64(e+7520),0);return 0;
}
// Recreate the requested device from the retained CPU assets. An AUTO
// engine can return from software to an accelerated device this way.
fn engine_recover(e) {
    if !engine_running(e) {return 0;}
    engine_shutter_cancel(e);
    en_shutdown(e);en_vec(e+17184,0,0,0);store64(e+17208,0);
    en_invalidate(e);return en_boot(e,load64(e+32),load64(e+7520),1);
}
fn engine_window(e) {return load64(e+48);}
fn en_fit_window(e) {
    let size=e+10752;
    if !gui_window_pixel_size(engine_window(e),size) {return 0;}
    let w=load64(size);let h=load64(size+8);
    if w<1 || h<1 {return 0;}
    return engine_fit(e,w,h);
}
fn engine_backend_name(e) {
    let b=engine_backend(e);
    if b==ENGINE_GL {return "OpenGL 4.5";}
    if b==ENGINE_RDNA {return "RDNA4";}
    if b==ENGINE_SOFTWARE {return "Flexscript software";}
    return "unavailable";
}
// Optional native mouse/keyboard adapter. Games that already own input
// can skip capture entirely and supply engine_fps_look or engine_fps_input.
// Mode 1 waits for focus, 2 has relative input. Modes 3/4 follow the
// unconfined pointer before/after its first sample inside the window.
fn engine_fps_controls(f,enabled) {
    if !f {return 0;}
    let e=load64(f);let w=engine_window(e);
    if enabled && (!engine_running(e) || !w) {return 0;}
    if load64(f+152)==2 && w {gui_relative_mouse(w,0);}
    if !enabled && engine_fps_moving(f) && load64(e+216) {engine_interacting(e,0);}
    render__view_zero(f+144,48);
    if enabled {
        store64(f+144,en_clock(e));store64(f+152,1);
        if gui_focused(w) {
            if gui_relative_mouse(w,1) {store64(f+152,2);}
            else {store64(f+152,3);}
        }
    }
    return 1;
}
fn en_fps_event(f,w,ev,kind) {
    if kind==GUI_FOCUS {
        if gui_event_code(ev) {return engine_fps_controls(f,1);}
        // The GUI releases keys and relative mode on focus loss.
        render__view_zero(f+144,48);store64(f+152,1);
    }else if kind==GUI_MOUSE_MOVE {
        let mode=load64(f+152);
        if mode>=3 {
            let x=gui_event_x(ev);let y=gui_event_y(ev);
            if x<0 || y<0 || x>=gui_width(w) || y>=gui_height(w) {store64(f+152,3);return 1;}
            // Do not turn by the distance from the last focus/entry point.
            if mode==3 {store64(f+152,4);if !(gui_mouse_buttons(w)&1) {return 1;}}
        }else if mode!=2 && !(gui_mouse_buttons(w)&1) {return 1;}
        store64(f+160,load64(f+160)+gui_event_dx(ev));
        store64(f+168,load64(f+168)+gui_event_dy(ev));
    }
    return 1;
}
// Call once after draining engine_poll in a custom event loop.
fn engine_fps_sample(f) {
    if !f || !load64(f+152) {return 0;}
    let e=load64(f);let w=engine_window(e);if !engine_running(e) || !w {return 0;}
    let now=en_clock(e);let elapsed=0;
    if load64(f+144) {elapsed=en_max(0,now-load64(f+144));}
    store64(f+144,now);
    let held=gui_key(w,26)+2*gui_key(w,22)+4*gui_key(w,4)+8*gui_key(w,7);
    // Time spent waiting for the first key is not walking time.
    if held && !engine_fps_held(f) {elapsed=en_min(elapsed,16667);}
    let ok=engine_fps_input(f,held,load64(f+160),load64(f+168),elapsed);
    store64(f+160,0);store64(f+168,0);return ok;
}
// Convenience loop for applications that give the controller the window.
fn engine_fps_update(f) {
    if !f || (!load64(f+152) && !engine_fps_controls(f,1)) {return 0;}
    let e=load64(f);
    if !engine_update(e) || !engine_fps_sample(f) {return 0;}
    if engine_fps_moving(f)!=load64(e+216) {engine_interacting(e,engine_fps_moving(f));}
    return 1;
}
// Applications sharing the GUI event queue can offer each event to each
// engine. Window-specific input must never quit a different scene.
fn engine_event(e,ev) {
    if !engine_running(e) || !ev || !engine_window(e) {return 0;}
    let kind=gui_event_kind(ev);let window=engine_window(e);
    if kind!=GUI_QUIT && kind!=GUI_RENDER_RESET && gui_event_window(ev)!=window {return 0;}
    let f=load64(e+17344);if f && load64(f+152) {en_fps_event(f,window,ev,kind);}
    if kind==GUI_QUIT || kind==GUI_CLOSE || (kind==GUI_KEY_DOWN && gui_event_code(ev)==GUI_KEY_ESCAPE) {
        store64(e+56,0);
    }else if kind==GUI_RESIZE {en_fit_window(e);}
    return 1;
}
// Borrow a GUI event until the next poll. Draining the queue also handles
// resize and close, so applications can add input without a second event loop.
fn engine_poll(e) {
    if !engine_running(e) || !engine_window(e) {return 0;}
    let ev=e+10624;
    if !gui_poll(ev) {en_fit_window(e);return 0;}
    engine_event(e,ev);
    return ev;
}
fn engine_update(e) {
    while engine_poll(e) {}
    return engine_running(e);
}
fn en_present_rgba(e,rgba) {
    let w=engine_window(e);
    if !w || engine_backend(e)==ENGINE_GL {return 1;}
    return gui_pixels(w,rgba,engine_width(e),engine_height(e),engine_width(e)*4,
        engine_width(e)*engine_height(e)*4) && gui_present(w);
}
fn en_submit_host_shutter(e,t,resident) {
    let c=load64(e+17168);let b=engine_backend(e);let p=engine_packet(e);let hdr=load64(p+184);
    if load64(c+504) {en_ray_reset_raster(e);store64(c+504,0);}
    store64(e+24,ENGINE_SOFTWARE);store64(p+184,0);
    let ok=en_plan_raster(e);
    en_stat(e,ENGINE_PLAN_US,en_clock(e)-t);
    if ok {ok=en_sw_draw(e);}
    store64(e+24,b);store64(p+184,hdr);
    en_stat(e,ENGINE_RESIDENT_BYTES,resident);en_stat(e,ENGINE_GPU_BYTES,resident);
    return ok;
}
fn en_submit(e) {
    let t=en_clock(e);let resident=engine_stat(e,ENGINE_RESIDENT_BYTES);
    let host=load64(e+8032) && en_host_shutter(e);
    if !en_begin_plan(e) {return 0;}
    if host {return en_submit_host_shutter(e,t,resident);}
    if en_ray_try(e,t,resident) {return 1;}
    if !en_plan_raster(e) {return 0;}
    en_stat(e,ENGINE_PLAN_US,en_clock(e)-t);
    if engine_backend(e)==ENGINE_GL {return en_gl_draw(e);}
    if engine_backend(e)==ENGINE_RDNA {
        if !en_rdna_draw(e) {return 0;}
    }else if engine_backend(e)==ENGINE_SOFTWARE {
        if !en_sw_draw(e) {return 0;}
    }else {return 0;}
    // Keep the last complete frame visible during software photography.
    if load64(e+8032) {return 1;}
    return en_present_rgba(e,load64(e+368));
}
fn engine_render(e) {
    if !engine_running(e) {return 0;}
    if load64(e+8000) {engine_shutter_cancel(e);}
    store64(e+7528,0);let t=en_clock(e);let fallbacks=0;
    while !en_submit(e) {
        let b=engine_backend(e);
        if engine_pass_packet(e) {return 0;}
        if load64(e+32) || load64(e+7600) || b==ENGINE_SOFTWARE || !b || engine_frame_invalid(e) {return 0;}
        // Preserve the scene and invalidate only device state.
        en_shutdown(e);en_invalidate(e);
        if !en_boot(e,ENGINE_AUTO,0,b==ENGINE_RDNA) {return 0;}
        fallbacks=fallbacks+1;
    }
    store64(e+7528,1);en_stat(e,ENGINE_FALLBACKS,fallbacks);engine_timing(e,en_max(0,en_clock(e)-t));return 1;
}
// Bottom-up packed RGB8 for video encoders. Read the retained attachment
// even when the visible window has already swapped or the frame was reused.
fn engine_read_rgb8(e,pixels,bytes) {
    if !e || !load64(e+7528) || engine_backend(e)!=ENGINE_GL {return 0;}
    let d=load64(e+40);let target=load64(e+10240+56);
    if load64(engine_packet(e)+112) {target=load64(e+10240+72);}
    if !target || !render_live(d) {return 0;}
    render_gl(d,"glBindFramebuffer",0x8ca8,load64(target+16),0,0,0,0);
    render_gl(d,"glReadBuffer",0x8ce0,0,0,0,0,0);
    let ok=render_read_rgb8(d,0,0,engine_width(e),engine_height(e),pixels,bytes);
    render_gl(d,"glBindFramebuffer",0x8ca8,0,0,0,0,0);return ok;
}
// Borrowed tightly packed, top-down RGBA8. Read the device at most once
// per submitted image, even across many presentation-only frames.
fn engine_rgba(e) {
    if !e || !load64(e+7528) {return 0;}
    if load64(e+17200) {return en_ray_pixels(e);}
    if engine_backend(e)!=ENGINE_GL || (load64(e+8032) && load64(e+17168)) {return load64(e+368);}
    let pixels=en_pixels(e);if !pixels {return 0;}
    let d=load64(e+40);let w=engine_width(e);let h=engine_height(e);
    let revision=load64(e+6888);
    if revision && load64(e+7536)==revision {return pixels;}
    let args=e+10752;render__view_zero(args,88);
    store64(args+16,w);store64(args+24,h);en_vec(args+32,0x1908,0x1401,pixels);
    if !render_live(d) {return 0;}
    let target=load64(e+10240+56);
    if load64(engine_packet(e)+112) {target=load64(e+10240+72);}
    if !target {return 0;}
    render_gl(d,"glBindFramebuffer",0x8ca8,load64(target+16),0,0,0,0);
    render_gl(d,"glReadBuffer",0x8ce0,0,0,0,0,0);
    ffi_call_words(gui_gl_cached_proc(load64(d),"glReadPixels"),args);
    render_gl(d,"glBindFramebuffer",0x8ca8,0,0,0,0,0);
    if render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff {return 0;}
    let y=0;
    while y<h/2 {
        let a=pixels+y*w*4;let b=pixels+(h-1-y)*w*4;let i=0;
        // Swap pairs of RGBA pixels together on the native readback path.
        // An odd-width target has one pixel left at the end of the row.
        while i+8<=w*4 {
            let pair=load64(a+i);store64(a+i,load64(b+i));store64(b+i,pair);i=i+8;
        }
        while i<w*4 {let byte=load8(a+i);store8(a+i,load8(b+i));store8(b+i,byte);i=i+1;}
        y=y+1;
    }
    store64(e+7536,revision);return pixels;
}
fn engine_capture(e,path) {
    let pixels=engine_rgba(e);if !pixels || !path {return 0;}
    return comp_png(path,pixels,engine_width(e),engine_height(e));
}
fn en_photo_device(e,samples) {
    // A memory-limited film already accumulates on the host. Keep the
    // retained preview (including the RDNA raster fallback) alive.
    if engine_backend(e)==ENGINE_RDNA && samples>1 && !en_host_shutter(e) {
        if load64(e+32) {return 0;}
        en_shutdown(e);en_invalidate(e);if !en_boot(e,ENGINE_AUTO,0,1) {return 0;}
    }
    return 1;
}
fn engine_photo(e,path,samples,aperture,focus,softness) {
    if !e || !path {return 0;}
    let bytes=engine_width(e)*engine_height(e)*4;let out=en_alloc(bytes);if !out {return 0;}
    let ok=engine_expose(e,out,samples,aperture,focus,softness) &&
           comp_png(path,out,engine_width(e),engine_height(e));
    en_release(out,bytes);return ok;
}
fn engine_hdr(e,path) {
    if !e || !path {return 0;}
    let h=asset_hdr_read(path);if !h {return 0;}
    let ok=engine_environment(e,asset_hdr_pixels(h),asset_hdr_width(h),asset_hdr_height(h));
    asset_hdr_free(h);return ok;
}
fn engine_close(e) {
    if e {engine_shutter_cancel(e);en_shutdown(e);en_destroy(e);}return 0;
}
