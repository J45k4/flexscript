// Optional AV1 fixed-function decoding into HSA-visible, linear NV12
// surfaces. Only compressed bytes and picture parameters pass through
// the CPU. Sync each surface before an RDNA kernel or another frame uses it.
import "vcn_dec_av1.flex";

// Shared with vcn_surface.flex: device, FFI, VA config/context, count,
// width/height, flags, VA parameter ids, FFI args and import descriptor.
// 96 stride, 104 aligned height, 352 nine VA surface ids, 392 GPU pointers,
// 1536 picture, 7232 codec, 8192 discovery, 12272 AV1 submit + tile spans,
// 20480..40959 up to 512 tile parameters.
fn vcn_dec_close(e) {
    if !e {return 0;}
    let device=load64(e);let flags=load64(e+88);
    vcn_release_params(e);
    if flags&2 {vcn_va(device,"vaDestroyContext",bytes_load32(e+20),0,0,0,0);}
    if bytes_load32(e+28) {vcn_va(device,"vaDestroySurfaces",e+352,bytes_load32(e+28),0,0,0);}
    if flags&1 {vcn_va(device,"vaDestroyConfig",bytes_load32(e+16),0,0,0,0);}
    video_vcn_close(device);
    let i=0;
    while i<9 {hsa_free(load64(e+392+8*i));i=i+1;}
    ffi_words_free(load64(e+8));syscall(11,e,40960,0,0,0,0);return 0;
}
fn vcn_dec_submit(e,d,spans,a,b,c) {
    let used=av1d_live(d);let slot=1;
    while used&(1<<slot) {slot=slot+1;}
    if slot>9 {return 0;}
    let device=load64(e);let ctx=bytes_load32(e+20);let id=bytes_load32(e+352+4*(slot-1));
    if !vcn_dec_picture(e,d,e+1536,id) || !vcn_dec_tiles(e,d,spans) ||
       vcn_va(device,"vaBeginPicture",ctx,id,0,0,0) {return vcn_release_params(e);}
    let status=vcn_va(device,"vaRenderPicture",ctx,e+160,load64(e+152),0,0);
    let end=vcn_va(device,"vaEndPicture",ctx,0,0,0,0);
    vcn_release_params(e);
    if status || end || vcn_va(device,"vaSyncSurface",id,0,0,0,0) {return 0;}
    return slot;
}
fn vcn_dec_open(w,h) {
    let e=alloc(40960);if e<=0 {return 0;}
    let device=vcn_display(0,1);store64(e,device);store64(e+8,ffi_words_context());
    store64(e+12272,native_callback(vcn_dec_submit));store64(e+12280,e);
    if !device || !load64(e+8) || !load64(e+12272) {return vcn_dec_close(e);}
    store64(e+7232,VIDEO_AV1);store64(e+64,w);store64(e+72,h);
    // VAProfileAV1Profile0, VAEntrypointVLD, VA_RT_FORMAT_YUV420.
    let attrs=e+1024;store64(attrs,1<<32);
    if vcn_va(device,"vaCreateConfig",32,1,attrs,1,e+16) {return vcn_dec_close(e);}
    store64(e+88,1);
    if !vcn_supported_surface(e,w,h) {return vcn_dec_close(e);}
    let stride=(w+255)& -256;let rows=(h+127)& -128;let plane=stride*rows;
    // VCN bounds a linear output by the advertised surface height. The
    // UV offset must agree with that height, including the padded rows.
    store64(e+72,rows);
    if !vcn_supported_surface(e,w,rows) {return vcn_dec_close(e);}
    store64(e+96,stride);store64(e+104,rows);
    let i=0;
    while i<9 {
        let gpu=hsa_alloc_gpu(plane*3/2);store64(e+392+8*i,gpu);
        if !gpu || !vcn_import(e,gpu,stride,plane,e+352+4*i) {return vcn_dec_close(e);}
        i=i+1;bytes_store32(e+28,i);
    }
    if vcn_wide(e,"vaCreateContext",8,bytes_load32(e+16),w,h,1,e+352,9,e+20,0,0,0) {return vcn_dec_close(e);}
    store64(e+88,3);return e;
}
// After a failed submit the reader must seek back to a random access
// point before decoding again. No stale or partial texture is published.
fn vcn_dec_frame(g,d,p,n,out,slot) {
    if !p || n<=0 || n>67108864 || slot {return 0;}
    let e=load64(g+56);store64(d+4016,e);
    let frame=av1d_unit(d,p,n,0,e+12272);if !frame {return 0;}
    return load64(e+392+8*(frame-1));
}
