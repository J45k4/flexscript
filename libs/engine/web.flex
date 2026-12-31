// Device-free WebAssembly entry point. The browser only consumes the compact
// frame packet. Without a presenter AUTO renders straight to RGBA memory.
import "../game/web.flex";
import "../render/shaders-compiled.flex";
import "software.flex";
import "photo.flex";
import "web-rays.flex";

// The Wasm allocator grows monotonically. Keep a sorted, coalescing list
// for temporary geometry, render surfaces and closed engines. Every block
// returned by this adapter has the same zero-fill guarantee as alloc().
global en_web_free=0;
fn en_alloc(bytes) {
    if bytes<1 || bytes>1073741800 {return 0;}
    bytes=(bytes+7)&-8;
    let prev=0;let p=en_web_free;
    while p && load64(p)<bytes {prev=p;p=load64(p+8);}
    if !p {
        p=alloc(bytes+16);if p<=0 {return 0;}
        store64(p,bytes);return p+16;
    }
    let next=load64(p+8);let size=load64(p);
    if size>=bytes+24 {
        let rest=p+bytes+16;store64(rest,size-bytes-16);store64(rest+8,next);
        next=rest;store64(p,bytes);
    }
    if prev {store64(prev+8,next);}else {en_web_free=next;}
    let i=0;while i<bytes {store64(p+16+i,0);i=i+8;}
    return p+16;
}
fn en_release(data,bytes) {
    if !data || !bytes {return 0;}
    let p=data-16;let prev=0;let next=en_web_free;
    while next && next<p {prev=next;next=load64(next+8);}
    if p+16+load64(p)==next {
        store64(p,load64(p)+16+load64(next));next=load64(next+8);
    }
    if prev && prev+16+load64(prev)==p {
        store64(prev,load64(prev)+16+load64(p));store64(prev+8,next);return 1;
    }
    store64(p+8,next);
    if prev {store64(prev+8,p);}else {en_web_free=p;}
    return 1;
}
fn engine_create(w,h,capacity,backend) {
    if backend!=ENGINE_AUTO && backend!=ENGINE_SOFTWARE &&
       backend!=ENGINE_WEBGL2 && backend!=ENGINE_WEBGPU {return 0;}
    let e=en_create(w,h,capacity,backend);if !e {return 0;}
    store64(e+17184,ENGINE_RAY_NO_DEVICE);
    if backend {store64(e+17184,ENGINE_RAY_PINNED);}
    if !backend {backend=ENGINE_SOFTWARE;}
    store64(e+24,backend);return e;
}
fn engine_requested_backend(e) {return load64(e+32);}
// Software exposures use the same accumulator as native. The host clock
// supplies timings after the final sample so Wasm needs no imports.
fn en_photo_device(e,samples) {return engine_backend(e)==ENGINE_SOFTWARE;}
fn en_film_step(e,out,i,samples,aperture,focus,softness) {
    store64(e+8056,ENGINE_PHOTO_NO_DEVICE);return 0;
}
fn en_clock(e) {return 0;}
fn en_pass_device(e) {return load64(e+32)!=ENGINE_SOFTWARE;}
fn en_present_rgba(e,rgba) {return 1;}
fn engine_browser_attach(e,backend,hdr) {
    if engine_pass_packet(e) && backend==ENGINE_SOFTWARE {return 0;}
    if !engine_running(e) || (load64(e+32) && load64(e+32)!=backend) ||
       (backend!=ENGINE_WEBGPU && backend!=ENGINE_WEBGL2 && backend!=ENGINE_SOFTWARE) {return 0;}
    engine_shutter_cancel(e);en_web_ray_close(e);en_invalidate(e);
    store64(e+17280,0);store64(e+17192,0);store64(e+17208,0);
    store64(e+24,backend);store64(e+7528,0);
    store64(engine_packet(e)+184,hdr!=0);return 1;
}
fn engine_update(e) {return engine_running(e);}
fn engine_browser_plan(e) {
    if !engine_running(e) {return 0;}
    if load64(e+8000) {engine_shutter_cancel(e);}
    store64(e+7528,0);return en_web_plan(e);
}
fn engine_browser_draw(e) {
    if engine_pass_packet(e) {return 0;}
    if engine_backend(e)!=ENGINE_SOFTWARE || !en_sw_draw(e) {return 0;}
    store64(e+7528,1);return 1;
}
fn engine_render(e) {
    if !engine_browser_plan(e) {return 0;}
    if engine_backend(e)==ENGINE_SOFTWARE {return engine_browser_draw(e);}
    return 1;
}
fn engine_presented(e,us,plan_us,fallbacks,reused,queue_us) {
    if reused {en_reuse_image(e);}
    else if engine_backend(e)!=ENGINE_SOFTWARE {en_stat(e,ENGINE_DRAW_CALLS,engine_stat(e,ENGINE_BATCHES));}
    // GPU planning alone has no image. Mark the preview valid only
    // after the host has successfully presented or reused its canvas.
    if engine_backend(e)!=ENGINE_SOFTWARE {store64(e+7528,1);}
    en_stat(e,ENGINE_PLAN_US,plan_us);en_stat(e,ENGINE_FALLBACKS,fallbacks);
    return en_frame_timing(e,us,queue_us);
}
fn engine_rgba(e) {
    if e && load64(e+7528) && engine_backend(e)==ENGINE_SOFTWARE {return load64(e+368);}
    return 0;
}
fn engine_close(e) {engine_shutter_cancel(e);en_web_ray_close(e);return en_destroy(e);}
fn engine_revision(e) {return load64(e+144);}
// Each request restores application state before returning to JS. An
// interrupted exposure cannot leave a displaced eye or a tilted sun.
fn engine_browser_prepare_photo(e,moving) {
    let reason=ENGINE_PHOTO_NO_DEVICE;
    if load64(e+32) {reason=ENGINE_PHOTO_PINNED;}
    if load64(e+17192) {reason=ENGINE_PHOTO_FAILED;}
    if moving {reason=ENGINE_PHOTO_MOTION;}
    return en_photo_reset(e,reason);
}
fn engine_browser_raster_samples(e) {return en_raster_samples(e);}
fn engine_browser_sample(e,i,samples,aperture,focus,softness) {
    if !en_lens_valid(e,samples,aperture,focus,softness) || i<0 || i>=samples ||
       samples<2 || engine_backend(e)==ENGINE_SOFTWARE || !(load64(e+168)&ENGINE_POST) ||
       !load64(engine_packet(e)+184) {return 0;}
    if !focus {focus=render_view_distance(e+1024);}
    let saved=en_lens_open(e);if !saved {return 0;}
    store64(e+7600,samples);store64(e+7608,i);
    let ok=en_photograph(e,saved,i,samples,aperture,focus,softness);
    en_lens_close(e,saved);return ok;
}
fn engine_browser_exposed(e,count,us,plan_us,exposure_us) {
    store64(e+8048,ENGINE_RASTERIZED);store64(e+17256,0);
    store64(e+8088,0);store64(e+8096,0);
    en_stat(e,ENGINE_DRAW_CALLS,engine_stat(e,ENGINE_BATCHES));
    en_stat(e,ENGINE_FRAME_US,us);en_stat(e,ENGINE_PLAN_US,plan_us);
    en_stat(e,ENGINE_SAMPLES,count);
    if engine_backend(e)!=ENGINE_SOFTWARE {en_stat(e,ENGINE_LINEAR_SAMPLES,count);}
    en_stat(e,ENGINE_EXPOSURE_US,exposure_us);return 1;
}
