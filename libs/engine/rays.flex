import "ray-scene.flex";

fn en_ray_push(e,c) {
    let a=c+704;let buf=load64(c+384);let i=0;
    while i<512 {
        if !load64(c+504) || !en_equal(a+i,c+1344+i,16) {
            let from=i;i=i+16;
            while i<512 && (!load64(c+504) || !en_equal(a+i,c+1344+i,16)) {i=i+16;}
            if vk_update(load64(c+440),buf,from,a+from,i-from) {return 0;}
            en_copy(c+1344+from,a+from,i-from);en_inc(e,ENGINE_UNIFORM_BYTES,i-from);
        }
        i=i+16;
    }
    return 1;
}
fn en_ray_pixels(e) {
    let c=load64(e+17168);
    if !c || !load64(c+400) {return 0;}
    return load64(load64(c+400)+16);
}
fn en_ray_present(e,c,dirty) {
    let window=engine_window(e);if !window {return 1;}
    let w=engine_width(e);let h=engine_height(e);
    if engine_backend(e)!=ENGINE_GL {
        if !dirty && gui_pixels_repeat(window,w,h) {return gui_present(window);}
        en_stat(e,ENGINE_PRESENT_BYTES,w*h*4);return en_present_rgba(e,en_ray_pixels(e));
    }
    // A GL window can present without recreating the application's window,
    // input queue or picking state. Keep a texture for expose-only swaps.
    let d=load64(e+40);if !render_live(d) {return 0;}
    let target=load64(c+376);
    if target && (load64(target+24)!=w || load64(target+32)!=h) {
        en_gl_target(c+376,d,0,0,0);target=0;
    }
    if !target {
        target=render__make_fbo(d,w,h,0x8058,0);if !target {return 0;}
        store64(c+376,target);dirty=1;
    }
    let args=e+7168;
    if dirty {
        let upload=gui_gl_cached_proc(load64(d),"glTextureSubImage2D");if !upload {return 0;}
        en_vec(args,render_target_texture(target),0,0);en_vec(args+24,0,w,h);
        en_vec(args+48,0x1908,0x1401,en_ray_pixels(e));ffi_call_words(upload,args);
        en_stat(e,ENGINE_PRESENT_BYTES,w*h*4);
    }
    let blit=gui_gl_cached_proc(load64(d),"glBlitFramebuffer");if !blit {return 0;}
    render_gl(d,"glBindFramebuffer",0x8ca8,load64(target+16),0,0,0,0);
    render_gl(d,"glBindFramebuffer",0x8ca9,0,0,0,0,0);
    en_vec(args,0,h,w);en_vec(args+24,0,0,0);
    en_vec(args+48,gui_pixel_width(window),gui_pixel_height(window),0x4000);store64(args+72,0x2601);
    ffi_call_words(blit,args);render_gl(d,"glBindFramebuffer",0x8d40,0,0,0,0,0);
    return render_finish(d,1) && !(render_gl(d,"glGetError",0,0,0,0,0,0)&0xffffffff);
}
fn en_ray_enter(c) {vk_save(c+136);return vk_restore(c);}
fn en_ray_leave(c) {vk_save(c);return vk_restore(c+136);}
fn en_ray_open_device() {
    // A Vulkan ICD can probe EGL while enumerating physical devices.
    // Restore the caller's current context even when no device qualifies.
    let current=gui__gl_current;
    if !gui_gl_release_current() {return ENGINE_RAY_FAILED;}
    let device=vk_ray_auto();
    if current && !gui_gl_current(current) {return ENGINE_RAY_FAILED;}
    if !device {return ENGINE_RAY_NO_DEVICE;}
    return 0;
}
fn en_ray_close(e) {
    let c=load64(e+17168);if !c {return 0;}
    if load64(c+376) {en_gl_target(c+376,load64(e+40),0,0,0);}
    en_ray_enter(c);vk_close();en_ray_leave(c);
    // Raster resources are independent. Refresh only cached scheduling
    // decisions when going back to the raster presenter.
    en_stat(e,ENGINE_RESIDENT_BYTES,load64(c+496));
    store64(e+17168,0);store64(e+17264,0);en_ray_reset_raster(e);
    en_release(c,2048);return 0;
}
fn en_ray_draw(e,c,t) {
    let pixels=engine_width(e)*engine_height(e);let prior=load64(c+496);
    let present=4*(engine_window(e)!=0 && engine_backend(e)==ENGINE_GL);
    let fit=load64(e+17272) && load64(e+184)==ENGINE_ADAPTIVE && !load64(e+8008);
    let budget=load64(e+344);vk_limit=0;
    if budget {
        let minimum=pixels;if fit {minimum=(pixels+3)/4;}
        if budget<prior+minimum*(68+present) {return ENGINE_RAY_MEMORY;}
        vk_limit=budget-prior;
    }
    if !vk_device {
        let error=en_ray_open_device();if error {return error;}
        if !en_ray_programs(c) {return ENGINE_RAY_FAILED;}
        vk_mark(c+296);
    }
    en_ray_visible(e);
    if !en_ray_known(e,c) && !en_ray_scene(e,c) {
        if vk_status== -10012 || vk_status== -2 {return ENGINE_RAY_MEMORY;}
        return ENGINE_RAY_FAILED;
    }
    // The mark before the frame buffers records the actual size of the
    // retained scene. Fit an adaptive window around that fixed cost. At
    // less than half resolution per axis prefer the raster presenter.
    if fit {
        let cap=vk_storage_range/64;
        if budget {cap=en_min(cap,(vk_limit-load64(c+368)-4096)/(68+present));}
        if pixels>4*cap {return ENGINE_RAY_MEMORY;}
        store64(e+17264,cap);
        if pixels>cap {
            if !en_fit_pixels(e,engine_width(e),engine_height(e),load64(e+17328),load64(e+17336)) {return ENGINE_RAY_MEMORY;}
            pixels=engine_width(e)*engine_height(e);en_inc(e,ENGINE_BUDGET_STEPS,1);
            en_ray_visible(e);
            // A smaller viewport can create a previously unused LOD.
            if !en_ray_known(e,c) && !en_ray_scene(e,c) {return ENGINE_RAY_MEMORY;}
        }
    }
    prior=prior+pixels*present;
    if budget {vk_limit=budget-prior;}
    if !en_ray_frame(c,engine_width(e),engine_height(e)) {
        if vk_status== -10012 || vk_status== -2 {return ENGINE_RAY_MEMORY;}
        return ENGINE_RAY_FAILED;
    }
    if budget && vk_reserved>vk_limit {return ENGINE_RAY_MEMORY;}
    let grid=en_ray_grid(e,c);let mode=en_ray_mode(e,c,grid);let samples=1;
    if mode==2 {samples=load64(e+17200)+1;}
    let work=samples<=en_preview_limit && (mode!=2 || !load64(e+216));
    if work {
        if !en_ray_begin_updates(c) || !en_ray_deform(e,c) || !en_ray_instances(e,c) ||
           !en_ray_header(e,c,samples,mode,grid) || !en_ray_push(e,c) || !en_ray_end_updates(e,c) {return ENGINE_RAY_FAILED;}
    }
    en_stat(e,ENGINE_PLAN_US,en_clock(e)-t);
    if work {
        let cmd=load64(c+288);if load64(c+568) {cmd=load64(c+448);}
        if vk_execute(load64(c+456),load64(c+440),cmd) {return ENGINE_RAY_FAILED;}
        store64(c+504,load64(e+144));store64(c+512,load64(e+17176));store64(e+17200,samples);
        en_stat(e,ENGINE_DISPATCHES,en_ray_passes);en_stat(e,ENGINE_TRIANGLES,load64(c+544));
    }
    if !en_ray_present(e,c,work) {return ENGINE_RAY_FAILED;}
    en_stat(e,ENGINE_INSTANCES,load64(c+536));en_stat(e,ENGINE_GPU_BYTES,vk_reserved+prior);
    en_stat(e,ENGINE_RESIDENT_BYTES,vk_reserved+prior);
    en_stat(e,ENGINE_PACKED_BYTES,engine_stat(e,ENGINE_INSTANCE_BYTES));
    en_stat(e,ENGINE_UPLOAD_BYTES,engine_stat(e,ENGINE_UNIFORM_BYTES)+engine_stat(e,ENGINE_INSTANCE_BYTES)+
        engine_stat(e,ENGINE_GEOMETRY_BYTES)+engine_stat(e,ENGINE_TEXTURE_BYTES)+engine_stat(e,ENGINE_PRESENT_BYTES));
    store64(e+152,0);return 0;
}
fn en_ray_try(e,t,resident) {
    let c=load64(e+17168);let reason=0;
    if load64(e+32) {reason=ENGINE_RAY_PINNED;}
    else if load64(e+8008)>1 || !en_ray_compatible(e) {reason=ENGINE_RAY_FEATURES;}
    else if load64(e+17192) {reason=load64(e+17192);}
    else if load64(e+17208)==load64(e+17176) && load64(e+17216)==load64(e+344) {reason=ENGINE_RAY_MEMORY;}
    if !reason {
        if !c {
            c=en_alloc(2048);if !c {store64(e+17184,ENGINE_RAY_MEMORY);return 0;}
            store64(c+496,resident);store64(e+17168,c);
        }
        en_ray_enter(c);reason=en_ray_draw(e,c,t);en_ray_leave(c);
        if !reason {store64(e+17184,0);store64(e+17208,0);return 1;}
        if reason==ENGINE_RAY_MEMORY {
            store64(e+17208,load64(e+17176));store64(e+17216,load64(e+344));
        }else {store64(e+17192,reason);}
    }
    store64(e+17184,reason);
    if c {
        en_ray_close(e);render__view_zero(engine_stats(e)+16,240);en_vec(e+17224,0,0,0);
    }
    return 0;
}
