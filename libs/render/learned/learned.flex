import "../../../lib/hsa.flex";
import "../../../scripts/lib/host.flex";
import "network.flex";
import "weights.flex";

// Borrow the caller's open HSA session. Model words hold the gather and
// inference modules, immutable GPU weights, a reusable tile and launch words.
fn ld_tile() {return 16384;}
fn learned_destroy(model) {
    if !model {return 0;}
    hsa_unload_module(load64(model));hsa_unload_module(load64(model+8));
    hsa_free(load64(model+16));hsa_free(load64(model+24));
    return syscall(11,model,96,0,0,0,0);
}
fn ld_load(model,dir) {
    let gather=h_join(dir,"learned-gather.hsaco");
    let infer=h_join(dir,"learned-infer.hsaco");
    // Missing optional modules are an ordinary fallback. Keep temporary
    // pathname strings out of the HSA adapter's last-error slot.
    if !h_exists(gather) || !h_exists(infer) {return 0;}
    store64(model,hsa_load_hsaco_file(gather));
    if !load64(model) {return 0;}
    store64(model+8,hsa_load_hsaco_file(infer));
    if !load64(model+8) {return 0;}
    let bytes=ld_weight_bytes();
    store64(model+16,hsa_alloc_gpu(bytes));
    store64(model+24,hsa_alloc_gpu(ld_tile()*ld_row_bytes()));
    if !load64(model+16) || !load64(model+24) {return 0;}
    return !hsa_upload(load64(model+16),ld_trained_weights(h_take(bytes)),bytes);
}
fn learned_create(dir) {
    if !hsa_is_open || !h_len(dir) || !h_equal(hsa_device_name(),"gfx1201") {return 0;}
    let model=alloc(96);if model<=0 {return 0;}
    let mark=h_mark();let ok=ld_load(model,dir);h_reset(mark);
    if !ok {learned_destroy(model);return 0;}
    return model;
}
// The caller supplies three distinct device ranges. RGB uses the path
// renderer's packed Q4.12 words. Guides are depth, normal, albedo, object
// ID and motion in five consecutive word planes. Motion is not used.
// Synchronous. Returns 1 on success. Never swaps or frees borrowed buffers.
fn learned_apply(model,input,output,guides,width,height) {
    if !hsa_is_open || !model || input<=0 || output<=0 || guides<=0 {return 0;}
    if width<1 || height<1 || width>8192 || height>8192 || width*height>16777216 {return 0;}
    let n=width*height;let bytes=n*8;
    if input<output+bytes && output<input+bytes {return 0;}
    if input<guides+5*bytes && guides<input+bytes {return 0;}
    if output<guides+5*bytes && guides<output+bytes {return 0;}
    let args=model+32;let tile=load64(model+24);
    store64(args,width);store64(args+8,height);store64(args+16,guides);store64(args+32,load64(model+16));
    let offset=0;
    while offset<n {
        let count=n-offset;if count>ld_tile() {count=ld_tile();}
        store64(args+24,offset);
        let groups=(count+63)>>6;
        // The HSA packet barrier orders gathering before inference. Only
        // the second packet rings the queue and waits before tile reuse.
        if hsa_dispatch_3d(load64(model),groups,1,1,64,1,1,0,input,tile,count,args,0) {return 0;}
        if hsa_dispatch_3d(load64(model+8),groups,1,1,64,1,1,0,tile,output+offset*8,count,args,1) {return 0;}
        offset=offset+count;
    }
    return 1;
}
