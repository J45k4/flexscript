// Optional device adapter for the ordinary video_export_* session.
// The caller owns HSA. For queued input, reserve a separate HSA queue and
// a system thread with its own TLS before handing off to the worker.
// Closing or aborting the export releases the adapter before the encoder.
import "export.flex";
import "rdna_encode.flex";

fn vre_drop(d,a,b,c,e,f) {
    hsa_free(load64(d+24));video_rdna_encoder_close(load64(d+16));
    syscall(11,d,64,0,0,0,0);return 0;
}
fn vre_prepare(d,a,b,c,e,f) {
    if !load64(d+48) || !load64(d+56) {return 0;}
    let g=load64(d+16);
    if !load64(d+24) {
        store64(d+24,hsa_alloc_host(load64(d+32)));
        if !load64(d+24) {return 0;}
    }
    if !load64(g+336) {store64(g+336,vq_open());}
    return load64(g+336)!=0;
}
fn vre_host(d,p,planar,x,b,c) {
    let g=load64(d+16);
    if !planar {
        let n=load64(d+32);let staging=load64(d+24);
        if !staging {
            staging=hsa_alloc_host(n);if !staging {return 0;}
            store64(d+24,staging);
        }
        bytes_copy(staging,p,n);p=staging;
    }
    if !vge_begin(g,p,planar!=1) {return 0;}
    // The worker still owns the mux and the input slot. Encode live PCM
    // or advance WAV audio here, before waiting for the picture. The WAV
    // sync in ve_send becomes a no-op at the same absolute boundary.
    let ok=1;
    if load64(x+8448) {
        if load64(x+32) {ok=video_pcm_sync(load64(x+24),load64(x+64)+1);}
        else {ok=ve_queued_pcm(x);}
    }
    return vge_finish(g,ok);
}
fn video_export_rdna(x,dir) {
    if x<=0 || load64(x+8448) || load64(x+16)!=VIDEO_AVC || load64(x+56) || load64(x+120) ||
       load64(x+72) || load64(x+80) {return 0;}
    let d=alloc(64);if d<=0 {return 0;}
    let v=vm_video(load64(x+8));
    store64(d,native_callback(vre_drop));store64(d+8,native_callback(vre_host));
    store64(d+16,vge_open(dir,load64(x),1));
    if !load64(d) || !load64(d+8) || !load64(d+16) {return vre_drop(d,0,0,0,0,0);}
    store64(d+32,load64(v+112)*load64(v+120)*4);
    store64(d+40,native_callback(vre_prepare));
    store64(d+48,ffi_symbol(hsa_library,"pthread_create"));
    store64(d+56,ffi_symbol(hsa_library,"pthread_join"));
    video_h264_set_threads(load64(x),1);
    store64(x+120,d);return 1;
}
// Fast path from a renderer. The device address is borrowed for this call.
fn video_export_surface(x,p,bytes) {
    if x<=0 || load64(x+8448) || !ve_begin(x,p) {return 0;}
    let d=load64(x+120);if !d {return 0;}
    return ve_baseline(x,load64(x),video_rdna_encoder_surface(load64(d+16),p,bytes));
}
fn vre_free_slots(p,a,b,c,d,e) {return hsa_free(p);}
// A slot stays producer-owned until the next successful submission.
// Merely obtaining it neither publishes a picture nor advances the clock.
fn vre_target(a,wait) {
    if video_async_failed(a) {return -1;}
    let size=load64(a+16)*load64(a+24)*4;
    if !load64(a+96) || !hsa_is_open || hsa_pending_sync {return vid_async_poison(a);}
    let ready=vid_async_reserve(a,wait);if ready!=1 {return ready;}
    let cap=load64(a+8);let i=video_async_accepted(a);let slots=load64(a+104);
    if !slots {
        let drop=native_callback(vre_free_slots);if !drop {return vid_async_poison(a);}
        slots=hsa_alloc_gpu(size*cap);if !slots {return vid_async_poison(a);}
        store64(a+104,slots);store64(a+112,drop);
    }
    return slots+size*(i%cap);
}
// Render RGBA8 directly into this device address, then submit that same
// address with video_async_surface. Zero means unavailable. Distinguish
// worker failure from backpressure with video_async_failed.
fn video_async_target(a) {
    let p=vre_target(a,0);if p<=0 {return 0;}return p;
}
fn video_async_target_wait(a) {
    let p=vre_target(a,1);if p<=0 {return 0;}return p;
}
fn vre_queue_surface(a,p,bytes,wait) {
    if video_async_failed(a) {return -1;}
    let size=load64(a+16)*load64(a+24)*4;
    if p<=0 || (p&3) || bytes<size {return vid_async_poison(a);}
    let dst=vre_target(a,wait);if dst<=0 {return dst;}
    if p!=dst {
        // Other slots may be in use. Never copy a stale or partial slot.
        let slots=load64(a+104);
        if (p>slots-size && p<slots+size*load64(a+8)) ||
           hsa_call("hsa_memory_copy",dst,p,size,0,0,0) {return vid_async_poison(a);}
    }
    return vid_async_commit(a,video_async_accepted(a),2);
}
fn video_async_surface(a,p,bytes) {return vre_queue_surface(a,p,bytes,0);}
fn video_async_surface_wait(a,p,bytes) {return vre_queue_surface(a,p,bytes,1);}
