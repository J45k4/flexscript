import "lens.flex";

// Accumulate in approximately linear light, with two 32-bit lanes for RG.
// The gamma decode/encode round trip is exact on uniform byte values.
fn en_accumulate(sum,pixels,n) {
    let i=0;
    while i<n {
        let p=pixels+i*4;let s=sum+i*16;
        let r=load8(p);let g=load8(p+1);let b=load8(p+2);
        store64(s,load64(s)+r*r+((g*g)<<32));store64(s+8,load64(s+8)+b*b);i=i+1;
    }
    return 1;
}
fn en_resolve(sum,out,n,samples,table) {
    let i=0;let v=0;
    while i<=65025 {if i>v*v+v {v=v+1;}store8(table+i,v);i=i+1;}
    i=0;
    while i<n {
        let p=out+i*4;let s=sum+i*16;let rg=load64(s);
        store8(p,load8(table+((rg&0xffffffff)+samples/2)/samples));
        store8(p+1,load8(table+((rg>>32)+samples/2)/samples));
        store8(p+2,load8(table+(load64(s+8)+samples/2)/samples));
        store8(p+3,255);i=i+1;
    }
    return 1;
}
// One private accumulation per engine. No caller buffer is retained. An
// ordinary render, recovery or a new exposure abandons unfinished work.
fn engine_shutter_cancel(e) {
    if !e {return 0;}
    let s=e+8000;
    if load64(s+32) {en_release(load64(s+32),load64(s+16)*load64(s+24)*16+65536);}
    render__view_zero(s,48);return 1;
}
fn en_shutter_begin(e,samples) {
    engine_shutter_cancel(e);
    let s=e+8000;
    store64(s+8,samples);store64(s+16,engine_width(e));store64(s+24,engine_height(e));
    store64(s+40,en_clock(e));return en_photo_device(e,samples);
}
fn en_shutter_finish(e,ok,samples) {
    if ok {
        en_stat(e,ENGINE_SAMPLES,samples);
        en_stat(e,ENGINE_EXPOSURE_US,en_max(0,en_clock(e)-load64(e+8040)));
    }
    engine_shutter_cancel(e);return ok;
}
fn en_shutter_step(e,out,saved,i,samples,aperture,focus,softness) {
    let s=e+8000;
    let n=engine_width(e)*engine_height(e);
    let sum=load64(s+32);let ok=0;
    // Disarm cancellation during our own submission. Only sample zero can
    // choose a different accumulation target after a budget failure.
    store64(s,0);
    if !sum && engine_backend(e)==ENGINE_GL && (load64(e+168)&ENGINE_POST) {
        store64(e+7600,samples);store64(e+7608,i);
        ok=en_photograph(e,saved,i,samples,aperture,focus,softness);
        store64(e+7600,0);store64(e+7608,0);
        if ok && i+1==samples {
            let pix=engine_rgba(e);
            if pix {en_copy(out,pix,n*4);en_stat(e,ENGINE_LINEAR_SAMPLES,samples);}else {ok=0;}
        }
    }
    if !ok && (!i || sum) {
        if !sum {sum=en_alloc(n*16+65536);store64(s+32,sum);en_change(e,1);}
        if sum && en_photograph(e,saved,i,samples,aperture,focus,softness) {
            let pix=engine_rgba(e);
            if pix {
                en_accumulate(sum,pix,n);ok=1;
                if i+1==samples {
                    en_resolve(sum,out,n,samples,sum+n*16);
                    ok=en_present_rgba(e,out);
                }
            }
        }
    }
    return ok;
}
// Submit a pose of a moving scene. Only the final pose writes the output
// buffer. Between steps the application is free to animate the scene and
// camera. Restore the unjittered view and light before returning each time.
fn engine_shutter_sample(e,out,i,samples,aperture,focus,softness) {
    if !engine_running(e) {return 0;}
    let s=e+8000;
    if samples<2 || i<0 || i>=samples || (i+1==samples && !out) ||
       !en_lens_valid(e,samples,aperture,focus,softness) || (!i && !en_shutter_begin(e,samples)) ||
       load64(s)!=i || load64(s+8)!=samples || load64(s+16)!=engine_width(e) ||
       load64(s+24)!=engine_height(e) {
        engine_shutter_cancel(e);return 0;
    }
    if !focus {focus=render_view_distance(e+1024);}
    let saved=en_lens_open(e);if !saved {engine_shutter_cancel(e);return 0;}
    let ok=en_shutter_step(e,out,saved,i,samples,aperture,focus,softness);
    en_lens_close(e,saved);
    if !ok || i+1==samples {return en_shutter_finish(e,ok,samples);}
    store64(s,i+1);return 1;
}
// Writes width*height*4 top-down RGBA bytes. Pupil radius and focus distance
// are mm. A focus of zero uses the look-at target. Light radius is in mrad.
fn engine_expose(e,out,samples,aperture,focus,softness) {
    if !out || !en_lens_valid(e,samples,aperture,focus,softness) {return 0;}
    if !en_shutter_begin(e,samples) {return 0;}
    if samples==1 {
        if !engine_render(e) {return 0;}
        let pix=engine_rgba(e);if !pix {return 0;}
        en_copy(out,pix,engine_width(e)*engine_height(e)*4);
        return en_shutter_finish(e,1,1);
    }
    if !focus {focus=render_view_distance(e+1024);}
    let saved=en_lens_open(e);if !saved {return 0;}
    // A stationary exposure keeps one conservative draw list across
    // samples. The moving API refits it separately for each pose.
    let ok=1;let i=0;
    while ok && i<samples {
        ok=en_shutter_step(e,out,saved,i,samples,aperture,focus,softness);i=i+1;
    }
    en_lens_close(e,saved);
    return en_shutter_finish(e,ok,samples);
}
