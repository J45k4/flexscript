// HSA slot pool shared by the RDNA and VCN encoders. Initialize
// word 0 to a frame size and word 1 to zero. The producer owns the pool
// until the encoding worker has joined.
import "rdna/module.flex";

global VIDEO_SURFACE_HSA_RGBA8=1;
global VIDEO_SURFACE_HSA_SCENE=2; // linear Rec.709 Q12, 8 bytes per pixel
fn vhs_release(d) {
    hsa_free(load64(d+8));store64(d+8,0);return 1;
}
fn vhs_target(d,i,capacity) {
    if !hsa_is_open || hsa_pending_sync {return 0;}
    let size=load64(d);
    if !load64(d+8) {
        store64(d+8,hsa_alloc_gpu(size*capacity));
        if !load64(d+8) {return 0;}
    }
    return load64(d+8)+size*i;
}
fn vhs_surface(d,p,bytes,i,capacity) {
    let size=load64(d);
    if (p&3) || bytes<size || !hsa_is_open || hsa_pending_sync {return 0;}
    if i<0 {return p;}
    let dst=vhs_target(d,i,capacity);
    if !dst || dst==p {return dst;}
    // Other slots may be in use. Never copy a stale or partial slot.
    let slots=load64(d+8);
    if (p>slots-size && p<slots+size*capacity) ||
       hsa_call("hsa_memory_copy",dst,p,size,0,0,0) {return 0;}
    return dst;
}
