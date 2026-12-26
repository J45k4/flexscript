// Native CPU implementations of the picture encoder interface.
import "encoder.flex";
import "avc_stream.flex";
import "avc_high.flex";
import "hevc_encode.flex";
import "av1_encode.flex";

fn venc_cpu_close(codec,e) {
    if codec==VIDEO_HIGH {return video_high_close(e);}
    if codec==VIDEO_HEVC || codec==VIDEO_HEVC10 {return video_hevc_close(e);}
    if codec==VIDEO_AV1 {return video_av1_close(e);}
    return video_h264_close(e);
}
fn venc_cpu_open(s) {
    let codec=video_encoder_codec(s);let w=video_encoder_width(s);let h=video_encoder_height(s);
    let rate=video_encoder_rate(s);let scale=video_encoder_scale(s);
    let interval=video_encoder_interval(s);let qp=video_encoder_qp(s);
    let e=0;let config=0;let len=0;let lead=0;
    if codec==VIDEO_HIGH {
        let b=video_encoder_bframes(s);
        e=video_high_open(w,h,rate,scale,interval,qp,b);
        config=video_high_config(e);len=video_high_config_size(e);lead=b && interval>2;
    }else if codec==VIDEO_AV1 {
        e=video_av1_open(w,h,rate,scale,interval,qp);
        if !video_encoder_bind(s,"cpu",e,video_av1_config(e),video_av1_config_size(e),0,0) {
            return video_av1_close(e);
        }
        return 1;
    }else if codec==VIDEO_HEVC || codec==VIDEO_HEVC10 {
        if codec==VIDEO_HEVC10 {e=video_hevc10_open(w,h,rate,scale,interval,qp);}
        else {e=video_hevc_open(w,h,rate,scale,interval,qp);}
        config=video_hevc_config(e);len=video_hevc_config_size(e);
    }else {
        e=video_h264_open(w,h,rate,scale,interval,qp);
        config=video_h264_config(e);len=video_h264_config_size(e);
    }
    if !venc_bind_native(s,"cpu",e,config,len,lead,0) {return venc_cpu_close(codec,e);}
    return 1;
}
fn venc_cpu(s,op,p,kind,pts,qp) {
    if op==VIDEO_ENC_CAPS {
        let caps=VIDEO_CAP_RGBA|VIDEO_CAP_YUV|VIDEO_CAP_ASYNC|VIDEO_CAP_THREADS;
        if kind==VIDEO_HIGH {return caps|VIDEO_CAP_BFRAMES;}
        if kind==VIDEO_AV1 {return VIDEO_CAP_RGBA|VIDEO_CAP_YUV|VIDEO_CAP_ASYNC;}
        if kind==VIDEO_HEVC10 {return VIDEO_CAP_YUV10|VIDEO_CAP_ASYNC|VIDEO_CAP_THREADS;}
        if kind==VIDEO_AVC || kind==VIDEO_HEVC {return caps;}
        return 0;
    }
    if op==VIDEO_ENC_OPEN {return venc_cpu_open(s);}
    let codec=video_encoder_codec(s);let e=video_encoder_context(s);
    if op==VIDEO_ENC_SUBMIT {
        if codec==VIDEO_HIGH {return video_high_qp(e,qp) && avch_submit(e,p,kind);}
        if codec==VIDEO_AV1 {
            if !video_av1_qp(e,qp) {return 0;}
            let out=av1e_frame(e,p,kind);
            return video_encoder_packet(s,out,video_av1_size(e),video_av1_is_key(e),pts);
        }
        if codec==VIDEO_HEVC || codec==VIDEO_HEVC10 {
            if !video_hevc_qp(e,qp) {return 0;}
            if kind==VIDEO_INPUT_YUV10 {kind=10;}
            let out=hevce_frame(e,p,kind);
            return video_encoder_packet(s,out,video_hevc_size(e),video_hevc_is_key(e),pts);
        }
        if !video_h264_qp(e,qp) {return 0;}
        let out=avce_frame(e,p,kind);
        return video_encoder_packet(s,out,video_h264_size(e),video_h264_is_key(e),pts);
    }
    if op==VIDEO_ENC_RECEIVE && codec==VIDEO_HIGH {
        let packet=video_high_next(e);if !packet {return 0;}
        if video_high_dts(e)!=p {return -1;}
        return video_encoder_packet(s,packet,video_high_size(e),video_high_is_key(e),video_high_pts(e));
    }
    if op==VIDEO_ENC_FINISH {return codec!=VIDEO_HIGH || video_high_finish(e);}
    if op==VIDEO_ENC_THREADS {
        if codec==VIDEO_HIGH {return video_high_set_threads(e,p);}
        if codec==VIDEO_HEVC || codec==VIDEO_HEVC10 {return video_hevc_set_threads(e,p);}
        return video_h264_set_threads(e,p);
    }
    if op==VIDEO_ENC_CLOSE {return venc_cpu_close(codec,e);}
    return op==VIDEO_ENC_QUEUE || op==VIDEO_ENC_UNQUEUE;
}
fn video_encoder_cpu() {return native_callback(venc_cpu);}
