// A thin-lens exposure reuses the retained scene. A low-discrepancy sequence
// samples the pixel, the circular pupil and a finite directional light. No
// camera roll or toe-in: every point on the focus plane stays registered.
// The ordinary frame counters describe the last internal sample.
global ENGINE_EXPOSURE_US=28;
global ENGINE_SAMPLES=29;
global ENGINE_LINEAR_SAMPLES=30;
global ENGINE_RASTERIZED=1;
global ENGINE_PATH_TRACED=2;
global ENGINE_RAY_TRACED=3;
global en_preview_limit=64;
global ENGINE_PHOTO_PREVIEW=1;
global ENGINE_PHOTO_NO_DEVICE=2;
global ENGINE_PHOTO_FEATURES=3;
global ENGINE_PHOTO_MEMORY=4;
global ENGINE_PHOTO_FAILED=5;
global ENGINE_PHOTO_PINNED=6;
global ENGINE_PHOTO_MOTION=7;
global en_film_samples=64;

// Window presentation, the last preview and the last photo are independent.
global ENGINE_RAY_NO_DEVICE=1;
global ENGINE_RAY_FEATURES=2;
global ENGINE_RAY_MEMORY=3;
global ENGINE_RAY_FAILED=4;
global ENGINE_RAY_PINNED=5;
fn engine_preview_reason(e) {if !e {return 0;}return load64(e+17184);}
fn engine_preview_reason_name(e) {
    let code=engine_preview_reason(e);
    if code==ENGINE_RAY_NO_DEVICE {return "no compatible tracer";}
    if code==ENGINE_RAY_FEATURES {return "scene or profile requires raster";}
    if code==ENGINE_RAY_MEMORY {return "ray preview exceeds storage limit";}
    if code==ENGINE_RAY_FAILED {return "ray device failure";}
    if code==ENGINE_RAY_PINNED {return "explicit raster device";}
    return "none";
}
fn engine_preview_method(e) {
    if !e || !load64(e+7528) {return 0;}
    if load64(e+17200) {return ENGINE_RAY_TRACED;}
    return ENGINE_RASTERIZED;
}
fn engine_preview_method_name(e) {
    if engine_preview_method(e)==ENGINE_RAY_TRACED {
        if engine_backend(e)==ENGINE_WEBGPU {return "WebGPU compute rays";}
        return "Vulkan ray queries";
    }
    if engine_preview_method(e)==ENGINE_RASTERIZED {return "raster";}
    return "none";
}
fn engine_preview_samples(e) {
    if !engine_preview_method(e) {return 0;}
    return en_max(1,load64(e+17200));
}
fn engine_refining(e) {
    return engine_running(e) && engine_preview_method(e)==ENGINE_RAY_TRACED &&
           !load64(e+8000) && !load64(e+216) && load64(e+17200)<en_preview_limit;
}

// The photo method is independent of the interactive presentation device.
fn engine_photo_method(e) {if !e {return 0;}return load64(e+8048);}
fn engine_photo_reason(e) {if !e {return 0;}return load64(e+8056);}
fn engine_photo_bounces(e) {if !e {return 0;}return load64(e+8088);}
fn engine_photo_tiles(e) {if !e {return 0;}return load64(e+8096);}
fn engine_photo_reason_name(e) {
    let reason=engine_photo_reason(e);
    if reason==ENGINE_PHOTO_PREVIEW {return "short exposure";}
    if reason==ENGINE_PHOTO_NO_DEVICE {return "no compatible tracer";}
    if reason==ENGINE_PHOTO_FEATURES {return "scene requires raster features";}
    if reason==ENGINE_PHOTO_MEMORY {return "film exceeds memory budget";}
    if reason==ENGINE_PHOTO_FAILED {return "film device failure";}
    if reason==ENGINE_PHOTO_PINNED {return "explicit raster device";}
    if reason==ENGINE_PHOTO_MOTION {return "moving shutter";}
    return "none";
}
fn engine_photo_method_name(e) {
    if engine_photo_method(e)==ENGINE_RAY_TRACED {return "Vulkan ray queries";}
    if engine_photo_method(e)==ENGINE_PATH_TRACED && load64(e+17256)==2 {return "WebGPU path tracing";}
    if engine_photo_method(e)==ENGINE_PATH_TRACED && load64(e+17256) {return "Vulkan path tracing";}
    if engine_photo_method(e)==ENGINE_PATH_TRACED {return "RDNA4 path tracing";}
    if engine_photo_method(e)==ENGINE_RASTERIZED {return "raster";}
    return "none";
}

// Suggested interactive shutter length. A single sample means the
// presenter can save its current image but cannot integrate exposures.
fn engine_photo_samples(e) {
    if !engine_running(e) {return 0;}
    if engine_pass_packet(e) {return 1;}
    let film=en_film_recommended(e);if film {return film;}
    return en_raster_samples(e);
}
fn en_raster_samples(e) {
    if engine_pass_packet(e) {return 1;}
    let b=engine_backend(e);
    if (b==ENGINE_GL || b==ENGINE_WEBGPU || b==ENGINE_WEBGL2) &&
       load64(engine_packet(e)+184) && (load64(e+168)&ENGINE_POST) {return 16;}
    if b==ENGINE_SOFTWARE || b==ENGINE_GL || (b==ENGINE_RDNA && !load64(e+32)) {return 4;}
    return 1;
}

// One centred time per shutter stratum. Permute the strata with a
// coprime stride so that time does not track the radius of the pupil.
// The offset and duration use the same units (usually microseconds).
fn engine_shutter_offset(i,count,duration) {
    if i<0 || i>=count || count<2 || count>256 || duration<1 || duration>1000000000 {return 0;}
    let stride=(count*293+500)/1000;
    while 1 {
        let a=count;let b=stride;
        while b {let r=a%b;a=b;b=r;}
        if a==1 {return (2*((i*stride)%count)+1-count)*duration/(2*count);}
        stride=stride+1;
    }
    return 0;
}

fn en_lens_valid(e,samples,aperture,focus,softness) {
    if engine_pass_packet(e) && samples>1 {return 0;}
    if !engine_running(e) || samples<1 || samples>256 || aperture<0 || aperture>10000 ||
       focus<0 || focus>100000000 || softness<0 || softness>500 {return 0;}
    if samples>1 && engine_subject(e) && (!en_world(e) || !en_follow(e)) {return 0;}
    if !aperture {return 1;}
    if !focus {focus=render_view_distance(e+1024);}
    return !render_view_proj(e+1024) && focus>aperture;
}
fn en_lens_open(e) {
    let bytes=1024;let saved=en_alloc(bytes);if !saved {return 0;}
    en_copy(saved,e+1024,512);en_copy(saved+512,e+256,24);
    let up=en_vec(saved+584,0,1000000,0);
    if render__abs(load64(saved+520))>990000 {en_vec(up,1000000,0,0);}
    fixed3_cross(saved+536,saved+512,up);fixed3_normalize(saved+536);
    fixed3_cross(saved+560,saved+536,saved+512);
    let flags=load64(e+168);
    en_copy(saved+608,e+168,48);
    store64(saved+656,load64(e+504));store64(saved+664,load64(e+6856));
    store64(saved+672,load64(e+6896));
    store64(saved+680,engine_subject(e));store64(e+7904,0);
    engine_profile(e,ENGINE_FULL,load64(e+192));
    // Camera-plane occlusion certificates apply to one pinhole, not a disk.
    store64(e+168,flags&14);return saved;
}
fn en_lens_close(e,saved) {
    en_copy(e+1024,saved,512);en_copy(e+256,saved+512,24);
    en_copy(e+168,saved+608,48);
    store64(e+504,load64(saved+656));store64(e+6856,load64(saved+664));
    store64(e+6896,load64(saved+672));
    store64(e+7904,load64(saved+680));
    store64(e+7528,0);store64(e+7600,0);store64(e+7608,0);
    en_reproject(e,1);en_release(saved,1024);return 1;
}
fn en_radical(i,base) {
    let v=0;let weight=1000000;
    while i {weight=weight/base;v=v+i%base*weight;i=i/base;}
    return v;
}
fn en_photograph(e,saved,i,count,aperture,focus,softness) {
    let v=e+1024;en_copy(v,saved,512);
    let angle=i*137508;
    let r=fixed3_root((2*i+1)*500000000000/count);
    let x=fixed3_cos(angle)*r/1000000*aperture/1000000;
    let y=fixed3_sin(angle)*r/1000000*aperture/1000000;
    let w=engine_width(e);let h=engine_height(e);
    let sx=(2*en_radical(i+1,2)-1000000)/w;
    let sy=(2*en_radical(i+1,3)-1000000)/h;
    let k=0;
    if aperture {
        let f=render_view_focal(v);let fx=f*h/w;
        sx=sx+x*fx/focus;sy=sy+y*f/focus;
        while k<24 {
            let delta=(x*load64(v+136+k)+y*load64(v+160+k))/1000000;
            store64(v+64+k,load64(saved+64+k)+delta);k=k+8;
        }
        render_float(v+48,render_load_f32(v+48,1000000)-x*fx/1000,1000000);
        render_float(v+52,render_load_f32(v+52,1000000)-y*f/1000,1000000);
    }
    // Preserve the projection and lens shift even with a panned camera.
    k=0;
    while k<64 {
        let weight=render_load_f32(v+k+12,1000000);
        if render_view_proj(v)==1 {weight=(k==48)*render_view_distance(v)*1000;}
        render_float(v+k,render_load_f32(v+k,1000000)+sx*weight/1000000,1000000);
        render_float(v+k+4,render_load_f32(v+k+4,1000000)+sy*weight/1000000,1000000);
        k=k+16;
    }
    // Software rasterizer uses the same subpixel offsets after projection.
    store64(v+488,sx*w*8/1000000);store64(v+496,sy*h*8/1000000);
    if softness {
        // The exposure integrates the light disk itself. Filtering each
        // individual sample as an extended emitter would blur it twice.
        store64(e+6896,0);
        let theta=en_radical(i+1,5)*360/1000;
        let radius=fixed3_root(en_radical(i+1,7)*1000000)*softness/1000;
        let u=fixed3_cos(theta)*radius/1000000;let t=fixed3_sin(theta)*radius/1000000;
        k=0;
        while k<24 {
            store64(e+256+k,load64(saved+512+k)+(load64(saved+536+k)*u+load64(saved+560+k)*t)/1000000);
            k=k+8;
        }
        fixed3_normalize(e+256);store64(e+464,1);
    }
    // Hold a single conservative list across all samples. Padding covers the
    // motion of either pupil edge relative to the first sample, including
    // the opposite projection shear on the far plane.
    let margin=2*aperture;
    if aperture {margin=margin+2*aperture*load64(v+240)/focus;}
    store64(v+504,en_min(1000000000,margin));
    if i {en_change(e,4);}else {en_reproject(e,2);}
    return engine_render(e);
}
