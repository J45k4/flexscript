// A second AQL queue for the recording worker. The renderer retains the
// default HSA queue. Allocate and destroy on its owner thread. The worker
// only touches this queue, its own completion signal and its kernargs.
// Pre-resolve ROCr operations, since hsa_call also writes global error state.
import "module.flex";
import "../../../lib/bytes.flex";

// 0 ROCr queue, 8 base, 16 doorbell, 24 size, 32 signal, 40 kernarg ring,
// 48 pending dispatches (-1 while a signalled batch runs), 56 slot count,
// 64..88 cached driver functions.
fn vq_wait(q) {
    if !q || load64(q+48)!= -1 {return 0;}
    let value=1;
    while value>0 {value=ffi_call(load64(q+80),load64(q+32),2,1,-1,0,0);}
    store64(q+48,0);return value;
}
fn vq_close(q) {
    if q>0 {
        vq_wait(q);
        if load64(q) {hsa_call("hsa_queue_destroy",load64(q),0,0,0,0,0);}
        if load64(q+32) {hsa_call("hsa_signal_destroy",load64(q+32),0,0,0,0,0);}
        hsa_free(load64(q+40));syscall(11,q,160,0,0,0,0);
    }
    return 0;
}
fn vq_open() {
    if !hsa_is_open || hsa_pending_sync || hsa_queue_size<1 {return 0;}
    let q=alloc(160);if q<=0 {return 0;}
    let create=hsa_sym("hsa_queue_create");
    store64(q+64,hsa_sym("hsa_queue_add_write_index_relaxed"));
    store64(q+72,hsa_sym("hsa_signal_store_screlease"));
    store64(q+80,hsa_sym("hsa_signal_wait_scacquire"));
    store64(q+88,hsa_sym("hsa_memory_copy"));
    if !create || !load64(q+64) || !load64(q+72) || !load64(q+80) ||
       !load64(q+88) {return vq_close(q);}
    // Multi-producer queue with the same sizing policy as the renderer.
    let a=q+96;store64(a,hsa_gpu_agent);store64(a+8,hsa_queue_size);
    store64(a+40,4294967295);store64(a+48,4294967295);store64(a+56,q);
    if ffi_words_call(hsa_ffi_ctx,create,a,8)&4294967295 {store64(q,0);return vq_close(q);}
    let queue=load64(q);if !queue {return vq_close(q);}
    let n=hsa_get_u32_le(queue+24);
    if n<1 || (n&(n-1)) {return vq_close(q);}
    store64(q+8,load64(queue+8));store64(q+16,load64(queue+16));store64(q+24,n);
    if hsa_call("hsa_signal_create",1,0,0,q+32,0,0) {store64(q+32,0);return vq_close(q);}
    if n>64 {n=64;}store64(q+56,n);
    let args=hsa_pool_alloc(hsa_kernarg_pool,n*384);store64(q+40,args);
    if !args || hsa_allow_gpu(args) {return vq_close(q);}
    bytes_fill(args,0,n*384);return q;
}
fn vq_copy(q,to,from,n) {
    if !q {return hsa_call("hsa_memory_copy",to,from,n,0,0,0);}
    return ffi_call(load64(q+88),to,from,n,0,0,0)&4294967295;
}
// 2D grid of 1D wave groups. The Flexscript code object expects hidden
// HSA v5 grid parameters at byte 88. Publish the aligned header last.
// A single producer reuses slots only after an acquire wait for the batch.
// sync 0 appends, 1 drains and 2 starts the last batch for vq_wait().
// A full ring always drains before another packet can reuse a slot.
fn vq_dispatch(q,mod,gx,gy,threads,lds,src,dst,count,words,sync) {
    if !q {return hsa_dispatch_3d(mod,gx,gy,1,threads,1,1,lds,src,dst,count,words,sync);}
    let pending=load64(q+48);if pending<0 {return -1;}
    let slot=load64(q+40)+384*pending;
    store64(slot,src);store64(slot+8,dst);store64(slot+16,count);bytes_copy(slot+24,words,64);
    bytes_store32(slot+88,gx);bytes_store32(slot+92,gy);bytes_store32(slot+96,1);
    hsa_u16_le(slot+100,threads);hsa_u16_le(slot+102,1);hsa_u16_le(slot+104,1);
    let index=ffi_call(load64(q+64),load64(q),1,0,0,0,0);
    if index<0 {return -1;}
    let p=load64(q+8)+64*(index&(load64(q+24)-1));
    if lds<load64(mod+32) {lds=load64(mod+32);}
    bytes_store32(p+8,1);bytes_store32(p+12,gx*threads);bytes_store32(p+16,gy);
    bytes_store32(p+20,1);bytes_store32(p+24,load64(mod+24));bytes_store32(p+28,lds);
    store64(p+32,load64(mod+16));store64(p+40,slot);store64(p+48,0);
    let signal=0;
    if sync || pending+1==load64(q+56) {
        signal=load64(q+32);ffi_call(load64(q+72),signal,1,0,0,0,0);
    }
    store64(p+56,signal);store64(p,0x1000000031502|(threads<<32));
    if !signal {store64(q+48,pending+1);return 0;}
    ffi_call(load64(q+72),load64(q+16),index,0,0,0,0);
    store64(q+48,-1);
    if sync==2 {return 0;}
    return vq_wait(q);
}
