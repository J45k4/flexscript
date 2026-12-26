// Dedicated AMD VCN picture encoder. The client owns the device (and,
// for direct rendering, its HSA session) until after the export closes.
import "vcn_h264.flex";
import "vcn_hevc.flex";
import "vcn_av1.flex";

// 0 device, 8 FFI context, 16/20/24 VA config, context and coded buffer,
// 28 number of valid surfaces, 32 host input, 36/40 reconstruction pair,
// 44 shared NV12 or P010 input, 48/56 visible and 64/72 coded dimensions,
// 80 buffer capacity, 88 setup flags, 96 DMA-BUF allocation, 104 HSA queue,
// 112/120 RGBA slot pool, 128 count, 136 IDR, 144 pending surface plus one,
// 152 VA buffer count, 160..223 ids, 224 scratch, 240 image flag,
// 256 FFI args, 352 VAImage, 512 codec config, 768 writer, 832 header scratch,
// 1024 attributes, 1120 DRM PRIME descriptor, 1536 sequence, 2688 picture,
// 3344 slice, 6512 packed header, 7168 launch words, 7232 codec,
// 7320/7328 HEVC static SEI, 8192 packet and scratch.
fn vcn_destroy(e) {
    let device=load64(e);let flags=load64(e+88);
    if load64(e+144) {vcn_va(device,"vaSyncSurface",load64(e+144)-1,0,0,0,0);}
    vcn_release_params(e);
    if load64(e+240) {vcn_va(device,"vaDestroyImage",bytes_load32(e+352),0,0,0,0);}
    if flags&4 {vcn_va(device,"vaDestroyBuffer",bytes_load32(e+24),0,0,0,0);}
    if flags&2 {vcn_va(device,"vaDestroyContext",bytes_load32(e+20),0,0,0,0);}
    if bytes_load32(e+28) {vcn_va(device,"vaDestroySurfaces",e+32,bytes_load32(e+28),0,0,0);}
    if flags&1 {vcn_va(device,"vaDestroyConfig",bytes_load32(e+16),0,0,0,0);}
    vq_close(load64(e+104));hsa_free(load64(e+96));vhs_release(e+112);
    ffi_words_free(load64(e+8));syscall(11,e,8192+2*load64(e+80),0,0,0,0);return 0;
}
fn vcn_configure(e,codec) {
    let device=load64(e);let w=load64(e+64);let h=load64(e+72);
    let attrs=e+1024;let entry=load64(vcn_profile_info(device,codec));
    // Chroma and sample depth, per-picture QP, packed header types.
    store64(attrs,vcn_rt(codec)<<32);store64(attrs+8,5|(16<<32));store64(attrs+16,10|(vcn_headers(codec)<<32));
    if vcn_va(device,"vaCreateConfig",vcn_profile(codec),entry,attrs,3,e+16) {return 0;}
    store64(e+88,1);
    if !vcn_surfaces(e) || (vcn_kernel(device,codec) && !vcn_share(e)) {return 0;}
    if vcn_wide(e,"vaCreateContext",8,bytes_load32(e+16),w,h,1,e+32,bytes_load32(e+28),e+20,0,0,0) {return 0;}
    store64(e+88,3);
    if vcn_wide(e,"vaCreateBuffer",7,bytes_load32(e+20),21,load64(e+80),1,0,e+24,0,0,0,0) {return 0;}
    store64(e+88,7);return 1;
}
fn vcn_create(s,device) {
    let w=video_encoder_width(s);let h=video_encoder_height(s);
    let width=(w+15)& -16;let height=(h+15)& -16;
    let codec=video_encoder_codec(s);let hevc=codec==VIDEO_HEVC || codec==VIDEO_HEVC10;
    let level=0;
    if codec==VIDEO_AV1 {width=(w+63)& -64;height=(h+63)& -64;level=31;}
    else if hevc {width=(w+63)& -64;level=hevce_level(width,height,video_encoder_rate(s),video_encoder_scale(s));}
    else {level=avce_level_idc(width/16,height/16,video_encoder_rate(s),video_encoder_scale(s));}
    let limits=vcn_profile_info(device,codec)+8;
    if !level || width>bytes_load32(limits) || height>bytes_load32(limits+4) || w<16 || h<16 {return 0;}
    if codec==VIDEO_AV1 && width*height>4096*2304 && load64(device+144)<2 {return 0;}
    let ten=codec==VIDEO_HEVC10;
    let cap=65536+width*height*(2+ten+(codec==VIDEO_AV1));let e=alloc(8192+2*cap);if e<=0 {return 0;}
    store64(e,device);store64(e+8,ffi_words_context());store64(e+48,w);store64(e+56,h);
    store64(e+64,width);store64(e+72,height);store64(e+80,cap);store64(e+112,(w*h*4)<<ten);
    store64(e+7232,codec);let len=0;let surface=0;
    if codec==VIDEO_AV1 {len=vcn_av1_sequence(s,e);}
    else if hevc {len=vcn_hevc_sequence(s,e,level);}else {len=vcn_sequence(s,e,level);}
    if vcn_kernel(device,codec) {
        surface=VIDEO_SURFACE_HSA_RGBA8;if ten {surface=VIDEO_SURFACE_HSA_SCENE;}
    }
    if !len || !load64(e+8) || !vcn_configure(e,codec) {return vcn_destroy(e);}
    if codec==VIDEO_AV1 {
        if !video_encoder_bind(s,"vcn",e,e+512,len,0,surface) {return vcn_destroy(e);}
        return 1;
    }
    if !venc_bind_native(s,"vcn",e,e+512,len,0,surface) {return vcn_destroy(e);}
    if hevc {store64(s+168,2);}
    return 1;
}
fn vcn_submit(s,e,input,kind,pts,qp) {
    if load64(e+144) || pts!=load64(e+128) || qp<0 || qp>51 {return 0;}
    let id=bytes_load32(e+32);
    if kind==VIDEO_INPUT_SURFACE {
        if !vcn_convert(e,input) {return 0;}id=bytes_load32(e+44);
    }else if !vcn_upload(e,input,kind) {return 0;}
    let ctx=bytes_load32(e+20);let device=load64(e);
    let codec=video_encoder_codec(s);
    if codec==VIDEO_AV1 {
        if !vcn_av1_parameters(s,e,pts,qp) {return 0;}
    }else if codec==VIDEO_HEVC || codec==VIDEO_HEVC10 {
        if !vcn_hevc_parameters(s,e,pts,qp) {return 0;}
    }else {
        vcn_picture(s,e,pts,qp);
        if !vcn_parameters(s,e,pts,qp) {return 0;}
    }
    if vcn_va(device,"vaBeginPicture",ctx,id,0,0,0) {return 0;}
    let status=vcn_va(device,"vaRenderPicture",ctx,e+160,load64(e+152),0,0);
    let end=vcn_va(device,"vaEndPicture",ctx,0,0,0,0);
    if status || end {return 0;}
    store64(e+144,id+1);return 1;
}
// Convert Annex B to length-prefixed avc1 or hvc1. Parameter sets
// repeated by the driver at IDRs are already in the container.
fn vcn_start(p,end) {
    while p+2<end {
        let v=load8(p+2);
        if v>1 {p=p+3;}
        else if v==1 && !load8(p) && !load8(p+1) {return p;}
        else {p=p+1;}
    }
    return end;
}
fn vcn_packet(e,src,n) {
    let end=src+n;let start=vcn_start(src,end);let out=e+8192;let dst=out;let slices=0;
    let codec=load64(e+7232);let hevc=codec==VIDEO_HEVC || codec==VIDEO_HEVC10;
    let sei=load64(e+7320);
    if sei && load64(e+136) {vid_put32(dst,sei);bytes_copy(dst+4,e+7328,sei);dst=dst+4+sei;}
    while start<end {
        let p=start+3;start=vcn_start(p,end);let last=start;
        while last>p && !load8(last-1) {last=last-1;}
        if p>=last || (load8(p)&128) {return 0;}
        let type=load8(p)&31;let skip=type==7 || type==8;
        if hevc {
            if last-p<3 {return 0;}
            type=load8(p)>>1;skip=type>=32 && type<=34;
            if type<=31 {
                if ((type==19 || type==20)!=load64(e+136)) {return 0;}slices=slices+1;
            }
        }else if type==1 || type==5 {
            if (type==5)!=load64(e+136) {return 0;}slices=slices+1;
        }
        if !skip {
            let len=last-p;if dst-out+len+4>load64(e+80) {return 0;}
            vid_put32(dst,len);bytes_copy(dst+4,p,len);dst=dst+4+len;
        }
    }
    if !slices {return 0;}return dst-out;
}
fn vcn_collect(e,seg) {
    let n=0;let count=0;let src=e+8192+load64(e+80);
    while seg {
        let len=bytes_load32(seg);let data=load64(seg+16);
        if count>=1024 || !data || !len || len>load64(e+80)-n ||
           bytes_load32(seg+4) || (bytes_load32(seg+8)&0x9200) {return 0;}
        bytes_copy(src+n,data,len);n=n+len;seg=load64(seg+24);count=count+1;
    }
    if load64(e+7232)==VIDEO_AV1 {return vcn_av1_packet(e,src,n);}
    return vcn_packet(e,src,n);
}
fn vcn_receive(s,e,pts) {
    let pending=load64(e+144);if !pending {return 0;}
    let device=load64(e);let buf=bytes_load32(e+24);
    if vcn_va(device,"vaSyncSurface",pending-1,0,0,0,0) {return -1;}
    store64(e+144,0);vcn_release_params(e);
    if vcn_va(device,"vaMapBuffer",buf,e+224,0,0,0) {return -1;}
    let n=vcn_collect(e,load64(e+224));
    if vcn_va(device,"vaUnmapBuffer",buf,0,0,0,0) || !n {return -1;}
    store64(e+128,pts+1);return video_encoder_packet(s,e+8192,n,load64(e+136),pts);
}
fn vcn_driver(s,op,p,kind,i,qp) {
    if op==VIDEO_ENC_CAPS {
        if p<=0 || !vcn_profile(kind) ||
           !load64(vcn_profile_info(p,kind)) {return 0;}
        let caps=VIDEO_CAP_RGBA|VIDEO_CAP_YUV|VIDEO_CAP_ASYNC;
        if kind==VIDEO_HEVC10 {caps=VIDEO_CAP_YUV10|VIDEO_CAP_ASYNC;}
        if vcn_kernel(p,kind) {caps=caps|VIDEO_CAP_SURFACE|VIDEO_CAP_TARGET;}
        return caps;
    }
    if op==VIDEO_ENC_OPEN {return vcn_create(s,p);}
    let e=video_encoder_context(s);
    if op==VIDEO_ENC_SUBMIT {return vcn_submit(s,e,p,kind,i,qp);}
    if op==VIDEO_ENC_RECEIVE {return vcn_receive(s,e,p);}
    if op==VIDEO_ENC_QUEUE {
        let lib=load64(load64(e));
        return video_encoder_worker(s,ffi_symbol(lib,"pthread_create"),ffi_symbol(lib,"pthread_join"));
    }
    if op==VIDEO_ENC_UNQUEUE {return vhs_release(e+112);}
    if op==VIDEO_ENC_SURFACE {
        if video_encoder_codec(s)==VIDEO_HEVC10 && (p&7) {return 0;}
        return vhs_surface(e+112,p,kind,i,qp);
    }
    if op==VIDEO_ENC_TARGET {return vhs_target(e+112,p,kind);}
    if op==VIDEO_ENC_CLOSE {return vcn_destroy(e);}
    return op==VIDEO_ENC_FINISH;
}
fn video_encoder_vcn() {return native_callback(vcn_driver);}
