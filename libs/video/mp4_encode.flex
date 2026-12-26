// Stream packed RGBA8 or planar YUV420p8 frames directly into an MP4.
// This handle owns both the encoder and the muxer. Finish exactly once
// with video_mp4_close or video_mp4_abort, including after a failed frame.
import "avc_encode.flex";
import "mp4_write.flex";

fn vid_mp4_suffix(path) {
    let n=file_atomic_len(path,4064);
    return n>=4 && load8(path+n-4)==46 && (load8(path+n-3)|32)==109 &&
           (load8(path+n-2)|32)==112 && load8(path+n-1)==52;
}
fn video_mp4_open(path,w,h,rate,scale,interval,frames,qp) {
    let e=video_h264_open(w,h,rate,scale,interval,qp);if !e {return 0;}
    let v=video_mp4_mux_open(path,w,h,rate,scale,frames,video_h264_config(e),video_h264_config_size(e));
    if !v {return video_h264_close(e);}
    store64(e+120,v);return e;
}
// For a game or capture session with no predeclared end. The first
// successful frame makes the recording eligible for publication.
fn video_mp4_record(path,w,h,rate,scale,interval,qp) {
    let e=video_h264_open(w,h,rate,scale,interval,qp);if !e {return 0;}
    let v=video_mp4_mux_record(path,w,h,rate,scale,video_h264_config(e),video_h264_config_size(e));
    if !v {return video_h264_close(e);}
    store64(e+120,v);return e;
}
fn vid_mp4_encode(e,src,planar) {
    if e<=0 || !load64(e+120) {return 0;}
    let packet=avce_frame(e,src,planar);
    if !packet || !video_mp4_sample(load64(e+120),packet,video_h264_size(e),video_h264_is_key(e)) {
        store64(e+112,1);return 0;
    }
    return 1;
}
fn video_mp4_frame(e,rgba) {return vid_mp4_encode(e,rgba,0);}
fn video_mp4_yuv(e,yuv) {return vid_mp4_encode(e,yuv,1);}
fn video_mp4_abort(e) {
    if e>0 {video_mp4_mux_abort(load64(e+120));video_h264_close(e);}
    return 0;
}

// Constant QP makes the compressed rate unknown at open. Check both the
// final average and bursts against the Baseline MaxBR and MaxCPB values
// in Annex A. Keep the bucket in bits times rate so fractional frame
// periods never accumulate rounding error. The MP4 duration fits 32 bits.
fn avce_budget(sizes,frames,rate,scale,bits,kbps,kbits) {
    let drain=kbps*1000*scale;let limit=kbits*1000*rate;
    if bits>drain*frames/rate {return 0;}
    let debt=0;let i=0;
    while i<frames {
        debt=debt+8*vid_u32(sizes+4*i)*rate;
        if debt>limit {return 0;}
        debt=debt-vid_min(debt,drain);i=i+1;
    }
    return 1;
}
fn avce_movie_level(minimum,sizes,frames,rate,scale,bits) {
    if minimum<=30 && avce_budget(sizes,frames,rate,scale,bits,10000,10000) {return 30;}
    if minimum<=31 && avce_budget(sizes,frames,rate,scale,bits,14000,14000) {return 31;}
    if minimum<=32 && avce_budget(sizes,frames,rate,scale,bits,20000,20000) {return 32;}
    if minimum<=40 && avce_budget(sizes,frames,rate,scale,bits,20000,25000) {return 40;}
    if minimum<=42 && avce_budget(sizes,frames,rate,scale,bits,50000,62500) {
        if minimum<=41 {return 41;}return 42;
    }
    if minimum<=50 && avce_budget(sizes,frames,rate,scale,bits,135000,135000) {return 50;}
    if minimum<=60 && avce_budget(sizes,frames,rate,scale,bits,240000,240000) {
        if minimum<=51 {return 51;}return minimum;
    }
    if minimum<=61 && avce_budget(sizes,frames,rate,scale,bits,480000,480000) {return 61;}
    return 62;
}
// Only the integrated encoder owns the SPS. A packet muxer must never
// change an external configuration or a raw stream already in flight.
fn avce_movie_signal(v) {
    let config=load64(v+120);let params=v+8448;
    let level=avce_movie_level(load8(config+3),load64(v+56),load64(v+24),
                               load64(params+16),load64(params+24),8*(load64(v+40)-16));
    // level_idc appears in avcC and in its single, out-of-band SPS.
    store8(config+3,level);store8(config+11,level);return 1;
}
fn video_mp4_close(e) {
    if e<=0 {return 0;}
    if load64(e+112) {return video_mp4_abort(e);}
    let mux=load64(e+120);
    if mux && load64(mux+24) {avce_movie_signal(mux);}
    video_h264_close(e);return video_mp4_mux_close(mux);
}
