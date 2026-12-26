// gfx1201 compute encoder. The caller owns HSA. The generic queue sees
// opaque handles, while this backend owns all address arithmetic and copies.
import "export.flex";
import "rdna_encode.flex";
import "hsa_surface.flex";

// 0 GPU encoder, 8 packet assembler, 16 mapped RGBA staging, 24 frame
// bytes, 32 recording slots. Only the producer accesses the slot pool.
fn vre_close(d) {
    vhs_release(d+24);hsa_free(load64(d+16));
    video_rdna_encoder_close(load64(d));video_h264_close(load64(d+8));
    syscall(11,d,40,0,0,0,0);return 0;
}
fn vre_open(s,dir) {
    let d=alloc(40);if d<=0 {return 0;}
    let w=video_encoder_width(s);let h=video_encoder_height(s);
    let e=video_h264_open(w,h,video_encoder_rate(s),video_encoder_scale(s),
                         video_encoder_interval(s),video_encoder_qp(s));
    store64(d+8,e);store64(d+24,w*h*4);
    if !e || !video_h264_set_threads(e,1) {return vre_close(d);}
    store64(d,vge_open(dir,e,1));
    if !load64(d) || !venc_bind_native(s,"rdna",d,video_h264_config(e),video_h264_config_size(e),
                                      0,VIDEO_SURFACE_HSA_RGBA8) {return vre_close(d);}
    return 1;
}
fn vre_staging(d) {
    if !load64(d+16) {store64(d+16,hsa_alloc_host(load64(d+24)));}
    return load64(d+16);
}
fn vre_prepare(s,d) {
    if !video_encoder_worker(s,ffi_symbol(hsa_library,"pthread_create"),
                             ffi_symbol(hsa_library,"pthread_join")) || !vre_staging(d) {return 0;}
    let g=load64(d);
    if !load64(g+336) {store64(g+336,vq_open());}
    return load64(g+336)!=0;
}
fn vre_driver(s,op,p,kind,i,qp) {
    if op==VIDEO_ENC_CAPS {
        if kind!=VIDEO_AVC || !hsa_is_open || p<=0 || !load8(p) ||
           bytes_common_prefix(hsa_device_name(),"gfx1201",8)!=8 {return 0;}
        return VIDEO_CAP_RGBA|VIDEO_CAP_YUV|VIDEO_CAP_SURFACE|VIDEO_CAP_TARGET|VIDEO_CAP_ASYNC;
    }
    if op==VIDEO_ENC_OPEN {return vre_open(s,p);}
    let d=video_encoder_context(s);
    if op==VIDEO_ENC_SUBMIT {
        if kind==VIDEO_INPUT_RGBA {
            let staging=vre_staging(d);if !staging {return 0;}
            bytes_copy(staging,p,load64(d+24));p=staging;
        }
        return video_h264_qp(load64(d+8),qp) && vge_begin(load64(d),p,kind!=VIDEO_INPUT_YUV);
    }
    if op==VIDEO_ENC_RECEIVE {
        let packet=vge_finish(load64(d),1);let e=load64(d+8);
        return video_encoder_packet(s,packet,video_h264_size(e),video_h264_is_key(e),p);
    }
    if op==VIDEO_ENC_QUEUE {return vre_prepare(s,d);}
    if op==VIDEO_ENC_UNQUEUE {
        return vhs_release(d+24);
    }
    if op==VIDEO_ENC_SURFACE {return vhs_surface(d+24,p,kind,i,qp);}
    if op==VIDEO_ENC_TARGET {return vhs_target(d+24,p,kind);}
    if op==VIDEO_ENC_CLOSE {return vre_close(d);}
    return op==VIDEO_ENC_FINISH;
}
fn video_encoder_rdna() {return native_callback(vre_driver);}

fn video_export_rdna(x,dir) {return ve_attach_baseline(x,video_encoder_rdna(),dir);}
