// Native HEVC Main / Main 10. hevc_open takes an hvcC payload and visible
// dimensions. hevc_decode consumes one MP4 sample in decode order and
// returns its borrowed Y, Cb, Cr planes (8-bit or unsigned 10-bit in LE16).
// The caller orders pictures by presentation timestamp if needed. A zero
// return means the sample is malformed, unsupported or lacks a reference.
//
// Supports one static VPS/SPS/PPS, one independent progressive slice per
// picture, short-term references, flat scaling factors and optional WPP.
// Tiles, PCM, long-term references and coding extensions are unsupported.
// Coded pictures are limited to 16,384 per axis, 16,777,216 luma samples
// and 512 MiB of total picture storage. Samples are capped at 64 MiB.
import "hevc_state.flex";
import "hevc_bits.flex";
import "hevc_config.flex";
import "hevc_dpb.flex";
import "hevc_header.flex";
import "hevc_cabac.flex";
import "hevc_intra.flex";
import "hevc_inter.flex";
import "hevc_residual.flex";
import "hevc_tree.flex";
import "hevc_filter.flex";

fn hevc_decode(b,packet,n) {
    return hevc_decode_into(b,packet,n,0,0,0);
}
// A synchronous filter(ctx,b,0,0,0,0) must finish the coded picture in
// place. Commit it as a reference only after the filter succeeds.
fn hevc_decode_into(b,packet,n,out,filter,ctx) {
    return hevc_decode_with(b,packet,n,out,filter,ctx,0);
}
// A motion handle starts with a synchronous callback(motion,b,0,0,0,0).
// It consumes the current slot's signed residuals and finishes prediction
// before any in-loop filter or reference publication.
fn hevc_decode_with(b,packet,n,out,filter,ctx,motion) {
    if !hevc_decode_coded(b,packet,n,filter,ctx,motion) {return 0;}
    if !out {out=load64(b+520);}
    return hevc_output_into(b,out);
}
// Separate the coded picture from cropping and packing for presentation.
fn hevc_decode_coded(b,packet,n,filter,ctx,motion) {
    return hevc_decode_rows(b,packet,n,filter,ctx,motion,0);
}
// Optional rows callback must complete all WPP substreams synchronously.
fn hevc_decode_rows(b,packet,n,filter,ctx,motion,rows) {
    if b<=0 || packet<=0 || n<=0 || n>67108864 || motion<0 || (motion && !load64(motion)) {return 0;}
    if rows<0 || (rows && (!load64(rows) || !load64(b+400))) {return 0;}
    let src=hevc_packet(b,packet,n);if !src {return 0;}
    let len=load64(b+824);let nal=load64(b+832);
    let tmp=alloc(len);if tmp<=0 {return 0;}
    let prev=hevc_poc(b);let bytes=hevc_unescape(tmp,src,len);
    let p=0;
    if hevc_reader(b,tmp,bytes) && hevc_header(b,nal) {
        p=hevc_substreams(b,src,len,bytes);
    }
    let ok=p && hevc_current(b);
    let defer=ok && motion && hevc_slice_type(b)!=2;
    if ok {
        let slot=load64(b+496);
        // Even a CPU-only decode can replace a cached reference.
        store64(hevc_copy_tag(b,slot),0);
        if defer {
            bytes_fill(load64(slot),0,3*load64(b+528));
            store64(b+848,1);
        }
        if rows {ok=ffi_call(load64(rows),rows,b,p,0,0,0);}
        else {ok=hevc_slice_data(b,p);}
        store64(b+848,0);
    }
    syscall(11,tmp,len,0,0,0,0);
    if ok && defer {ok=ffi_call(load64(motion),motion,b,0,0,0,0);}
    if ok {
        if filter {ok=ffi_call(filter,ctx,b,0,0,0,0);}
        else {ok=hevc_filter(b);}
    }
    if !ok {store64(b+568,prev);return 0;}
    hevc_commit(b,nal,load64(b+840));
    return load64(load64(b+496));
}
