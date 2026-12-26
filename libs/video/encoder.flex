// A picture encoder is a native_callback(driver) and a caller-supplied
// device argument. Each open owns a private session. No global selection,
// GPU runtime or muxer is needed to implement a driver. See encoder.md.
import "common.flex";

// Capabilities for a specific (driver, device, codec). A surface is a
// backend-defined handle. A target can also be borrowed by the renderer.
global VIDEO_CAP_RGBA=1;
global VIDEO_CAP_YUV=2;
global VIDEO_CAP_SURFACE=4;
global VIDEO_CAP_TARGET=8;
global VIDEO_CAP_ASYNC=16;
global VIDEO_CAP_BFRAMES=32;
global VIDEO_CAP_THREADS=64;
global VIDEO_CAP_DRIVER_BITRATE=128; // driver owns rate control
global VIDEO_CAP_YUV10=256; // planar 4:2:0, little-endian 16-bit words

global VIDEO_INPUT_RGBA=0;
global VIDEO_INPUT_YUV=1;
global VIDEO_INPUT_SURFACE=2;
global VIDEO_INPUT_YUV10=3;

// driver(session, operation, a, b, c, d). All operations except CAPS
// receive an open or opening session. Only SURFACE and TARGET run on the
// producer concurrently with the encoding worker.
global VIDEO_ENC_CAPS=1;       // (device, codec) -> flags, zero if unsupported
global VIDEO_ENC_OPEN=2;       // (device) -> bind private state and headers
global VIDEO_ENC_CLOSE=3;      // release private state, including on abort
global VIDEO_ENC_SUBMIT=4;     // (input, kind, pts, qp) -> 1, may post a packet
global VIDEO_ENC_RECEIVE=5;    // (next dts) -> 1 packet, 0 delayed, -1 error
global VIDEO_ENC_FINISH=6;     // drain, then RECEIVE any outstanding packets
global VIDEO_ENC_THREADS=7;    // (worker limit)
global VIDEO_ENC_BITRATE=8;    // (target bits/sec)
global VIDEO_ENC_QUEUE=9;      // (capacity) -> prepare a recording worker
global VIDEO_ENC_UNQUEUE=10;   // after join or failed worker creation
global VIDEO_ENC_SURFACE=11;   // (source, bytes, slot or -1, capacity) -> handle
global VIDEO_ENC_TARGET=12;    // (slot, capacity) -> borrowed render target

// 0 callback, 8 caps, 16 codec, 24/32 dimensions, 40/48 frame rate,
// 56 key interval, 64 initial QP, 72 B limit, 80 driver context,
// 88/96 borrowed configuration, 104 decode lead, 112 surface type,
// 120/128 optional pthread functions, 136..160 borrowed packet,
// 168 native parameter set layout, 176 backend name. Driver authors use
// the helpers below. Callback trampolines are not stable identifiers.
fn video_encoder_caps(backend,device,codec) {
    if backend<=0 || (codec!=VIDEO_AVC && codec!=VIDEO_HIGH && codec!=VIDEO_HEVC &&
       codec!=VIDEO_HEVC10 && codec!=VIDEO_AV1) {return 0;}
    let caps=ffi_call(backend,0,VIDEO_ENC_CAPS,device,codec,0,0);
    if caps<=0 || !(caps&(VIDEO_CAP_RGBA|VIDEO_CAP_YUV|VIDEO_CAP_YUV10|VIDEO_CAP_SURFACE)) || ((caps&VIDEO_CAP_TARGET) &&
       (!(caps&VIDEO_CAP_ASYNC) || !(caps&VIDEO_CAP_SURFACE))) {return 0;}
    return caps;
}
fn video_encoder_codec(s) {return load64(s+16);}
fn video_encoder_width(s) {return load64(s+24);}
fn video_encoder_height(s) {return load64(s+32);}
fn video_encoder_rate(s) {return load64(s+40);}
fn video_encoder_scale(s) {return load64(s+48);}
fn video_encoder_interval(s) {return load64(s+56);}
fn video_encoder_qp(s) {return load64(s+64);}
fn video_encoder_bframes(s) {return load64(s+72);}
fn video_encoder_context(s) {return load64(s+80);}
fn venc_accepts(s,kind) {
    if kind==VIDEO_INPUT_YUV10 {return load64(s+8)&VIDEO_CAP_YUV10;}
    return kind>=VIDEO_INPUT_RGBA && kind<=VIDEO_INPUT_SURFACE && (load64(s+8)&(1<<kind));
}

// Ownership transfers on successful bind. The configuration remains
// readable until CLOSE. Only the native encoders opt into level rewriting.
fn video_encoder_bind(s,name,ctx,config,len,lead,surface_type) {
    if name<=0 || !load8(name) || ctx<=0 || load64(s+80) || config<=0 || len<6 || len>1048576 ||
       (video_encoder_codec(s)!=VIDEO_AV1 && len<17) ||
       (video_encoder_codec(s)==VIDEO_AV1 && load8(config)!=129) ||
       (video_encoder_codec(s)==VIDEO_HEVC10 && (len<23 || (load8(config+17)&7)!=2 || (load8(config+18)&7)!=2)) ||
       (video_encoder_codec(s)==VIDEO_HIGH && load8(config+1)!=100) ||
       lead<0 || lead>16 || (lead && !(load64(s+8)&VIDEO_CAP_BFRAMES)) ||
       surface_type<0 || (surface_type!=0)!=((load64(s+8)&VIDEO_CAP_SURFACE)!=0) {return 0;}
    store64(s+80,ctx);store64(s+88,config);store64(s+96,len);
    store64(s+104,lead);store64(s+112,surface_type);store64(s+176,name);return 1;
}
// Only headers built by avce_config, avch_config or hevce_config can
// safely be regenerated at publication or when exporting a short replay.
fn venc_bind_native(s,name,ctx,config,len,lead,surface_type) {
    if !video_encoder_bind(s,name,ctx,config,len,lead,surface_type) {return 0;}
    store64(s+168,1);return 1;
}
// No system library is needed by default. Some device drivers require
// libc thread-local storage on a worker and supply these during QUEUE.
fn video_encoder_worker(s,create,join) {
    if create<=0 || join<=0 {return 0;}
    store64(s+120,create);store64(s+128,join);return 1;
}
// One complete length-prefixed NAL access unit or AV1 temporal unit, borrowed until the next
// driver call. SUBMIT can return this directly for a synchronous encoder.
fn video_encoder_packet(s,p,n,key,pts) {
    if p<=0 || n<6 || n>67108864 || (key!=0 && key!=1) || pts<0 ||
       pts>=VID_STREAM_FRAMES || load64(s+136) {return -1;}
    store64(s+136,p);store64(s+144,n);store64(s+152,key);store64(s+160,pts);return 1;
}
fn venc_call(s,op,a,b,c,d) {return ffi_call(load64(s),s,op,a,b,c,d);}
fn venc_close(s) {
    if s>0 {
        if video_encoder_context(s) {venc_call(s,VIDEO_ENC_CLOSE,0,0,0,0);}
        syscall(11,s,184,0,0,0,0);
    }
    return 0;
}
fn venc_open(backend,device,codec,w,h,rate,scale,interval,qp,bframes) {
    if !video_bound(VIDEO_QTRLE,w,h) || ((w|h)&1) || rate<1 || rate>2147483647 ||
       scale<1 || scale>4294967295 || interval<1 || interval>1000000 ||
       qp<0 || qp>51 || bframes<0 || bframes>8 {return 0;}
    let caps=video_encoder_caps(backend,device,codec);
    if !caps || (bframes && !(caps&VIDEO_CAP_BFRAMES)) {return 0;}
    let s=alloc(184);if s<=0 {return 0;}
    store64(s,backend);store64(s+8,caps);store64(s+16,codec);
    store64(s+24,w);store64(s+32,h);store64(s+40,rate);store64(s+48,scale);
    store64(s+56,interval);store64(s+64,qp);store64(s+72,bframes);
    if venc_call(s,VIDEO_ENC_OPEN,device,0,0,0)!=1 || !video_encoder_context(s) {
        return venc_close(s);
    }
    return s;
}
