// Device-free WebAssembly entry point. The browser only consumes the compact
// frame packet. Without a presenter AUTO renders straight to RGBA memory.
import "../game/web.flex";
import "../render/shaders-compiled.flex";
import "software.flex";
import "photo.flex";
import "web-memory.flex";

fn engine_create(w,h,capacity,backend) {
    if backend!=ENGINE_AUTO && backend!=ENGINE_SOFTWARE &&
       backend!=ENGINE_WEBGL2 && backend!=ENGINE_WEBGPU {return 0;}
    let e=en_create(w,h,capacity,backend);if !e {return 0;}
    if !backend {backend=ENGINE_SOFTWARE;}
    store64(e+24,backend);return e;
}
fn engine_requested_backend(e) {return load64(e+32);}
// Software exposures use the same accumulator as native. The host clock
// supplies timings after the final sample so Wasm needs no imports.
fn en_photo_device(e,samples) {return engine_backend(e)==ENGINE_SOFTWARE;}
fn en_clock(e) {return 0;}
fn en_present_rgba(e,rgba) {return 1;}
fn engine_browser_attach(e,backend,hdr) {
    if !engine_running(e) || (load64(e+32) && load64(e+32)!=backend) ||
       (backend!=ENGINE_WEBGPU && backend!=ENGINE_WEBGL2 && backend!=ENGINE_SOFTWARE) {return 0;}
    engine_shutter_cancel(e);en_invalidate(e);store64(e+24,backend);store64(e+7528,0);
    store64(engine_packet(e)+184,hdr!=0);return 1;
}
fn engine_update(e) {return engine_running(e);}
fn engine_browser_plan(e) {
    if !engine_running(e) {return 0;}
    if load64(e+8000) {engine_shutter_cancel(e);}
    store64(e+7528,0);return en_plan(e);
}
fn engine_browser_draw(e) {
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
    en_stat(e,ENGINE_PLAN_US,plan_us);en_stat(e,ENGINE_FALLBACKS,fallbacks);
    return en_frame_timing(e,us,queue_us);
}
fn engine_rgba(e) {
    if e && load64(e+7528) && engine_backend(e)==ENGINE_SOFTWARE {return load64(e+368);}
    return 0;
}
fn engine_close(e) {engine_shutter_cancel(e);return en_destroy(e);}
fn engine_revision(e) {return load64(e+144);}
// Each request restores application state before returning to JS. An
// interrupted exposure cannot leave a displaced eye or a tilted sun.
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
    en_stat(e,ENGINE_DRAW_CALLS,engine_stat(e,ENGINE_BATCHES));
    en_stat(e,ENGINE_FRAME_US,us);en_stat(e,ENGINE_PLAN_US,plan_us);
    en_stat(e,ENGINE_SAMPLES,count);
    if engine_backend(e)!=ENGINE_SOFTWARE {en_stat(e,ENGINE_LINEAR_SAMPLES,count);}
    en_stat(e,ENGINE_EXPOSURE_US,exposure_us);return 1;
}
