// Portable native path tracing on hardware with Vulkan ray queries.
// The separate context owns its full-detail TLAS, floating-point film and
// readback. A stepped exposure never overwrites a live preview or publishes
// a tile before the entire exposure succeeds.
import "rays.flex";

// First 2048 bytes use the common device and scene layout. The second half
// stores resident preview bytes, staging frame, start time, sample count,
// bounce limit and completed tile-samples, then two saved counter blocks at
// 128/416, tile coordinates at 704, and the shared en_film_layout fields.
fn en_ray_film_close(c) {
    if !c {return 0;}
    en_ray_enter(c);vk_close();en_ray_leave(c);
    let f=c+2048;en_release(load64(f+8),load64(f+48));en_release(c,4096);return 0;
}
fn en_ray_film_recommended(e) {
    if load64(e+17192) || !en_ray_film_supported(e) {return 0;}
    let budget=load64(e+344);
    if budget && budget<=engine_stat(e,ENGINE_RESIDENT_BYTES)+load64(e)*128+131072 {return 0;}
    if !load64(e+17168) {
        let c=en_alloc(2048);if !c {return 0;}
        en_ray_enter(c);let error=en_ray_open_device();vk_close();en_ray_leave(c);en_release(c,2048);
        if error {store64(e+17192,error);return 0;}
    }
    return en_film_samples;
}
fn en_ray_film_prepare(e,c,staged,samples) {
    let f=c+2048;let w=engine_width(e);let h=engine_height(e);
    let budget=load64(e+344);let prior=load64(f);
    if budget && budget<=prior {return ENGINE_PHOTO_MEMORY;}
    let error=en_ray_open_device();
    if error {store64(e+17192,error);return ENGINE_PHOTO_NO_DEVICE;}
    if !en_world(e) || !en_follow(e) {return ENGINE_PHOTO_FEATURES;}
    en_film_defaults(e);
    if budget {vk_limit=budget-prior;}
    if !en_ray_programs(c) {return ENGINE_PHOTO_FAILED;}
    vk_mark(c+296);
    if !en_ray_scene(e,c) {
        if vk_status== -10012 || vk_status== -2 {return ENGINE_PHOTO_MEMORY;}
        return ENGINE_PHOTO_FAILED;
    }
    // A tile has two radiance planes, one immutable guide and RGBA8 output.
    // The overlap covers the three wavelet radii (1+2+4) and highlight glow.
    let pixels=en_min(2097152,vk_storage_range/48);
    if budget {pixels=en_min(pixels,(vk_limit-vk_reserved-4096)/52);}
    let n=en_film_layout(f,w,h,pixels);
    while n && !en_ray_frame(c,load64(f+1104),load64(f+1112)) {
        if vk_status!= -10012 && vk_status!= -2 {return ENGINE_PHOTO_FAILED;}
        n=en_film_layout(f,w,h,n/2);
    }
    if !n {return ENGINE_PHOTO_MEMORY;}
    if staged && load64(f+1232)>1 {
        store64(f+8,en_alloc(w*h*4));store64(f+48,w*h*4);
        if !load64(f+8) {return ENGINE_PHOTO_MEMORY;}
    }
    store64(f+24,samples);store64(f+32,3+2*(samples>=32));
    en_stat(e,ENGINE_PLAN_US,en_clock(e)-load64(f+16));return 0;
}
fn en_ray_film_sample(e,c,j,aperture,focus,softness) {
    let f=c+2048;let samples=load64(f+24);let last=j+1==samples;
    if !en_ray_begin_updates(c) {return 0;}
    if !load64(c+504) && !en_ray_instances(e,c) {return 0;}
    if !j {
        if vk_update(load64(c+440),load64(c+384),512,f+704,16) {return 0;}
        en_inc(e,ENGINE_UNIFORM_BYTES,16);
    }
    store64(c+520,j);
    let a=en_ray_header(e,c,samples,load64(f+32),0);
    if softness {render_float(a+140,softness,1000);}
    render_float(a+248,aperture,1000);render_float(a+252,focus,1000);
    if !en_ray_push(e,c) || !en_ray_end_updates(e,c) {return 0;}
    let cmd=load64(c+448);let passes=1;
    if last {cmd=load64(c+280);passes=en_ray_film_passes;}
    if vk_execute(load64(c+456),load64(c+440),cmd) {return 0;}
    en_inc(e,ENGINE_DISPATCHES,passes);store64(c+504,1);return 1;
}
fn en_ray_film_advance(e,c,dst,steps,aperture,focus,softness) {
    let f=c+2048;let w=engine_width(e);let h=engine_height(e);
    let tw=load64(c+480);let th=load64(c+488);
    let dx=load64(f+1264);let dy=load64(f+1272);let across=(w+dx-1)/dx;
    let samples=load64(f+24);let done=load64(f+40);
    if !focus {focus=render_view_distance(e+1024);}
    while steps {
        let tile=done/samples;let x=(tile%across)*dx;let y=(tile/across)*dy;
        let x0=render__limit(x-en_film_guard,0,w-tw);let y0=render__limit(y-en_film_guard,0,h-th);
        let j=done%samples;
        if !j {
            vk_u32(f+704,x0);vk_u32(f+708,y0);vk_u32(f+712,tw);vk_u32(f+716,th);
        }
        if !en_ray_film_sample(e,c,j,aperture,focus,softness) {return 0;}
        if j+1==samples {
            let rgba=load64(load64(c+400)+16);let row=y;
            while row<en_min(h,y+dy) {
                en_copy(dst+(row*w+x)*4,rgba+((row-y0)*tw+x-x0)*4,en_min(dx,w-x)*4);row=row+1;
            }
        }
        done=done+1;steps=steps-1;
    }
    store64(f+40,done);return 1;
}
fn en_ray_film_finish(e,c) {
    let f=c+2048;let samples=load64(f+24);
    en_stat(e,ENGINE_RESIDENT_BYTES,load64(f));en_stat(e,ENGINE_GPU_BYTES,load64(f)+load64(c+96));
    en_stat(e,ENGINE_INSTANCES,load64(c+536));en_stat(e,ENGINE_TRIANGLES,load64(c+544));
    en_stat(e,ENGINE_SAMPLES,samples);en_stat(e,ENGINE_LINEAR_SAMPLES,samples);
    en_stat(e,ENGINE_UPLOAD_BYTES,engine_stat(e,ENGINE_GEOMETRY_BYTES)+engine_stat(e,ENGINE_TEXTURE_BYTES)+
        engine_stat(e,ENGINE_UNIFORM_BYTES)+engine_stat(e,ENGINE_INSTANCE_BYTES));
    store64(e+8048,ENGINE_PATH_TRACED);store64(e+8056,0);store64(e+17256,1);
    store64(e+8088,load64(f+32));store64(e+8096,load64(f+1232));
    let start=load64(f+16);engine_shutter_cancel(e);
    en_stat(e,ENGINE_FRAME_US,en_max(0,en_clock(e)-start));
    en_stat(e,ENGINE_EXPOSURE_US,engine_stat(e,ENGINE_FRAME_US));return 1;
}
fn en_ray_film_step(e,out,i,samples,aperture,focus,softness) {
    let c=load64(e+8064);
    if i<=0 {
        // Report unsupported passes even on a machine without an HSA
        // fallback. Device discovery must not hide a scene constraint.
        if !en_ray_film_supported(e) {store64(e+8056,ENGINE_PHOTO_FEATURES);return 0;}
        if load64(e+17192) {return 0;}
        c=en_alloc(4096);if !c {store64(e+8056,ENGINE_PHOTO_MEMORY);return 0;}
        store64(e+8064,c);store64(e+17248,1);store64(c+272,1);
        store64(c+2048,engine_stat(e,ENGINE_RESIDENT_BYTES));store64(c+2064,en_clock(e));
    }else if !c || load64(e+8000)!=i || load64(c+2072)!=samples {
        engine_shutter_cancel(e);return -1;
    }
    let f=c+2048;let error=0;
    en_ray_film_save(e,f+128);en_ray_film_restore(e,f+416);
    en_ray_enter(c);
    if i<=0 {error=en_ray_film_prepare(e,c,i==0,samples);}
    if !error && load64(e+344) && load64(f)+vk_reserved>load64(e+344) {error=ENGINE_PHOTO_MEMORY;}
    let dst=load64(f+8);if !dst {dst=out;}
    let steps=load64(f+1232);if i<0 {steps=steps*samples;}
    if !error && !en_ray_film_advance(e,c,dst,steps,aperture,focus,softness) {error=ENGINE_PHOTO_FAILED;}
    en_ray_leave(c);
    if error {
        en_ray_film_restore(e,f+128);store64(e+8056,error);engine_shutter_cancel(e);return 0;
    }
    if i>=0 && i+1<samples {
        en_ray_film_save(e,f+416);en_ray_film_restore(e,f+128);store64(e+8000,i+1);return 1;
    }
    if dst!=out {en_copy(out,dst,load64(f+48));}
    return en_ray_film_finish(e,c);
}
