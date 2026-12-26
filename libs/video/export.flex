// One display-order input interface for all native video encoders. Audio,
// bitrate, replay and the sink are independent of the chosen picture codec.
// Submit frames, then close (drain) or abort. All failures are sticky once
// media submission starts. Setup failures leave ownership with the caller.
import "async.flex";
import "avc_stream.flex";
import "avc_high.flex";
import "hevc_encode.flex";
import "bitrate.flex";
import "pcm.flex";
import "replay.flex";

global VIDEO_HIGH=6;

// 0 packet encoder, 8 mux, 16 codec, 24 PCM, 32 WAV mode, 40 rate control,
// 48 expected frames or 0, 56 accepted, 64 packets, 72 error, 80 drained,
// 88 QP, 96 sink (1 mux, 2 Annex B), 104 raw fd, 112 key interval,
// 120 optional device adapter, 128..255 QP history in input order,
// 256/4352 raw output paths, 8448 active recording queue.
fn ve_release(x,ok) {
    let e=load64(x);let codec=load64(x+16);let m=load64(x+8);
    let adapter=load64(x+120);
    if adapter {ffi_call(load64(adapter),adapter,0,0,0,0,0);}
    if codec==VIDEO_HIGH {video_high_close(e);}
    else if codec==VIDEO_HEVC {video_hevc_close(e);}
    else {video_h264_close(e);}
    video_rate_close(load64(x+40));
    if load64(x+24) {video_pcm_abort(load64(x+24));ok=0;}
    if load64(x+96)==2 {
        video_mux_abort(m);ok=file_atomic_finish(x+256,x+4352,load64(x+104),ok);
    }else if ok {ok=video_mux_close(m);}
    else {video_mux_abort(m);}
    syscall(11,x,8456,0,0,0,0);return ok;
}
fn video_export_abort(x) {if x>0 && !load64(x+8448) {ve_release(x,0);}return 0;}
fn video_export_create(codec,w,h,rate,scale,interval,frames,qp,bframes) {
    if frames<0 || frames>1000000 || (bframes && codec!=VIDEO_HIGH) {return 0;}
    let x=alloc(8456);if x<=0 {return 0;}
    store64(x+16,codec);store64(x+48,frames);store64(x+88,qp);store64(x+112,interval);
    let e=0;let config=0;let len=0;let format=VIDEO_AVC;
    if codec==VIDEO_AVC {
        e=video_h264_open(w,h,rate,scale,interval,qp);
        config=video_h264_config(e);len=video_h264_config_size(e);
    }else if codec==VIDEO_HIGH {
        e=video_high_open(w,h,rate,scale,interval,qp,bframes);
        config=video_high_config(e);len=video_high_config_size(e);
    }else if codec==VIDEO_HEVC {
        e=video_hevc_open(w,h,rate,scale,interval,qp);format=VIDEO_HEVC;
        config=video_hevc_config(e);len=video_hevc_config_size(e);
    }
    if !e {return video_export_abort(x);}
    store64(x,e);
    let m=video_mux_create(format,w,h,rate,scale,frames,config,len);
    store64(x+8,m);
    if !m || (bframes && interval>2 && !video_mux_reorder(m,1)) {return video_export_abort(x);}
    return x;
}
fn ve_idle(x) {
    if x<=0 {return 0;}
    let a=load64(x+8448);
    return !a || (!video_async_failed(a) && !video_async_pending(a));
}
fn video_export_threads(x,limit) {
    if x<=0 || load64(x+8448) || load64(x+56) || limit<0 || limit>12 {return 0;}
    if load64(x+16)==VIDEO_AVC {return video_h264_set_threads(load64(x),limit);}
    if load64(x+16)==VIDEO_HIGH {return video_high_set_threads(load64(x),limit);}
    return video_hevc_set_threads(load64(x),limit);
}
fn video_export_bitrate(x,bps) {
    if !ve_idle(x) || load64(x+72) || load64(x+80) {return 0;}
    if load64(x+40) {return video_rate_target(load64(x+40),bps);}
    let v=vm_video(load64(x+8));
    let r=video_rate_open(load64(v+8),load64(v+16),load64(x+112),load64(x+88),bps);
    store64(x+40,r);return r!=0;
}
fn video_export_qp(x) {
    if x<=0 {return -1;}
    if load64(x+40) {return video_rate_qp(load64(x+40));}
    return load64(x+88);
}
fn video_export_frames(x) {if x<=0 {return 0;}return load64(x+56);}
fn video_export_packets(x) {if x<=0 {return 0;}return load64(x+64);}
fn video_export_audio(x,rate,channels,bitrate,samples) {
    if x<=0 || load64(x+96) || load64(x+24) {return 0;}
    let c=video_pcm_open(load64(x+8),rate,channels,bitrate,samples);
    store64(x+24,c);return c!=0;
}
fn video_export_wav(x,path,bitrate) {
    if x<=0 || load64(x+96) || load64(x+24) {return 0;}
    let c=video_pcm_wav(load64(x+8),path,bitrate);if !c {return 0;}
    store64(x+24,c);store64(x+32,1);return 1;
}
fn video_export_file(x,path,fragment) {
    if x<=0 || load64(x+96) || !video_mux_file(load64(x+8),path,fragment) {return 0;}
    store64(x+96,1);return 1;
}
fn video_export_stream(x,fd,fragment,timeout) {
    if x<=0 || load64(x+96) || !video_mux_stream(load64(x+8),fd,fragment,timeout) {return 0;}
    store64(x+96,1);return 1;
}
fn video_export_connect(x,host,service,fragment,timeout) {
    if x<=0 || load64(x+96) || !video_mux_connect(load64(x+8),host,service,fragment,timeout) {return 0;}
    store64(x+96,1);return 1;
}
// Enable an instant replay alongside a file or live sink. Alternatively
// select the ring as the sole output with video_export_buffer.
fn video_export_replay(x,frames,bytes) {
    if !ve_idle(x) || load64(x+96)==2 || load64(x+72) || load64(x+80) {return 0;}
    return video_mux_replay(load64(x+8),frames,bytes);
}
fn video_export_buffer(x,frames,bytes) {
    if x<=0 || load64(x+96) || !video_export_replay(x,frames,bytes) ||
       !video_mux_buffer(load64(x+8)) {return 0;}
    store64(x+96,1);return 1;
}
fn video_export_replay_frames(x) {
    if !ve_idle(x) || load64(x+72) {return 0;}
    return video_mux_replay_frames(load64(x+8));
}
fn video_export_save(x,path) {
    if !ve_idle(x) || load64(x+72) {return 0;}
    let out=vrp_snapshot(load64(x+8),path);
    if !out || !ve_signal(out) {return video_mux_abort(out);}
    return video_mux_close(out);
}
fn video_export_annexb(x,path) {
    if x<=0 || load64(x+96) || load64(x+24) || load64(load64(x+8)+72) {return 0;}
    let n=file_atomic_len(path,4064);if n<=0 {return 0;}bytes_copy(x+256,path,n+1);
    let fd=file_atomic_begin(x+256,x+4352);if fd<0 {return 0;}
    store64(x+96,2);store64(x+104,fd);return 1;
}
fn ve_fail(x) {store64(x+72,1);return 0;}
fn video_export_pcm(x,p,count) {
    if x<=0 || load64(x+8448) || load64(x+72) || load64(x+80) {return 0;}
    if !load64(x+96) || !video_pcm_write(load64(x+24),p,count) {return ve_fail(x);}
    return 1;
}
fn ve_annexb(x) {
    let e=load64(x);let fd=load64(x+104);
    if load64(x+16)==VIDEO_HIGH {return video_high_write_annexb(e,fd);}
    if load64(x+16)==VIDEO_HEVC {return video_hevc_write_annexb(e,fd);}
    return video_h264_write_annexb(e,fd);
}
fn ve_send(x,p,n,key,pts) {
    if !p || !n {return 0;}
    let r=load64(x+40);let dts=load64(x+64);
    if r && !video_rate_note(r,n,key,load64(x+128+8*(pts&15))) {return 0;}
    if load64(x+96)==2 {if !ve_annexb(x) {return 0;}}
    else {
        if load64(x+32) && !video_pcm_sync(load64(x+24),dts+1) {return 0;}
        if !video_mux_video(load64(x+8),p,n,key,pts) {return 0;}
    }
    store64(x+64,dts+1);return 1;
}
fn ve_high_drain(x,e) {
    let p=video_high_next(e);
    while p {
        if video_high_dts(e)!=load64(x+64) ||
           !ve_send(x,p,video_high_size(e),video_high_is_key(e),video_high_pts(e)) {return 0;}
        p=video_high_next(e);
    }
    return 1;
}
// This pair is also used by the optional device encoder, on the HSA owner
// thread. The CPU import graph never references HSA or a GPU kernel.
fn ve_begin(x,p) {
    if x<=0 || load64(x+72) || load64(x+80) {return 0;}
    store64(x+72,1);
    let i=load64(x+56);let limit=load64(x+48);
    if !load64(x+96) || p<=0 || i>=vm_frame_limit(load64(x+8)) || (limit && i>=limit) {return 0;}
    let e=load64(x);let codec=load64(x+16);let qp=video_export_qp(x);
    if load64(x+40) {
        if codec==VIDEO_HIGH {if !video_high_qp(e,qp) {return 0;}}
        else if codec==VIDEO_HEVC {if !video_hevc_qp(e,qp) {return 0;}}
        else if !video_h264_qp(e,qp) {return 0;}
    }
    store64(x+128+8*(i&15),qp);return 1;
}
fn ve_end(x,ok) {
    if !ok {return 0;}
    store64(x+56,load64(x+56)+1);store64(x+72,0);return 1;
}
fn ve_baseline(x,e,packet) {
    return ve_end(x,ve_send(x,packet,video_h264_size(e),video_h264_is_key(e),load64(x+56)));
}
fn ve_frame(x,p,planar) {
    if !ve_begin(x,p) {return 0;}
    let e=load64(x);let codec=load64(x+16);
    let adapter=load64(x+120);
    if adapter {return ve_baseline(x,e,ffi_call(load64(adapter+8),adapter,p,planar,x,0,0));}
    if codec==VIDEO_HIGH {
        let ok=0;
        if planar {ok=video_high_yuv(e,p);}else {ok=video_high_frame(e,p);}
        return ve_end(x,ok && ve_high_drain(x,e));
    }
    if codec==VIDEO_HEVC {
        let q=0;
        if planar {q=video_hevc_yuv(e,p);}else {q=video_hevc_frame(e,p);}
        return ve_end(x,ve_send(x,q,video_hevc_size(e),video_hevc_is_key(e),load64(x+56)));
    }
    return ve_baseline(x,e,avce_frame(e,p,planar));
}
fn video_export_frame(x,rgba) {return x>0 && !load64(x+8448) && ve_frame(x,rgba,0);}
fn video_export_yuv(x,yuv) {return x>0 && !load64(x+8448) && ve_frame(x,yuv,1);}

// Manual PCM uses the same slot and publication as its corresponding
// picture. Producer and worker derive the exact per-channel sample count
// from absolute frame boundaries, including after a synchronous prefix.
// 0 allocation, 8 bytes per slot, 16 sample stride, 24 prefix, 32/40 frame
// rate, 48 sample rate, 64 onwards interleaved S16LE.
fn ve_audio_slots(x,v,capacity) {
    let rate=load64(v+8);let scale=load64(v+16);let a=vm_audio(load64(x+8));
    let hz=load64(a+8);let stride=load64(a+112)*2;let first=load64(x+56);
    let bytes=((scale*hz+rate-1)/rate)*stride;
    if bytes>1048576 || video_pcm_samples(load64(x+24))!=video_samples_at(first,rate,scale,hz) {return 0;}
    let n=64+capacity*bytes;let m=alloc(n);if m<=0 {return 0;}
    store64(m,n);store64(m+8,bytes);store64(m+16,stride);store64(m+24,first);
    store64(m+32,rate);store64(m+40,scale);store64(m+48,hz);return m;
}
fn ve_audio_count(m,i) {
    let frame=load64(m+24)+i;let rate=load64(m+32);let scale=load64(m+40);let hz=load64(m+48);
    let end=video_samples_at(frame+1,rate,scale,hz);if end<0 {return -1;}
    return end-video_samples_at(frame,rate,scale,hz);
}
fn video_async_samples(a) {
    if video_async_failed(a) || !load64(a+120) || video_async_accepted(a)>=load64(a+56) {return -1;}
    return ve_audio_count(load64(a+120),video_async_accepted(a))-load64(a+152);
}
fn ve_stage_pcm(a,p,count,wait) {
    if video_async_failed(a) {return -1;}
    let need=video_async_samples(a);
    if p<=0 || count<0 || count>need || (!count && need) {return vid_async_poison(a);}
    let ready=vid_async_reserve(a,wait);if ready!=1 {return ready;}
    let i=video_async_accepted(a);let m=load64(a+120);let at=load64(a+152);
    let slot=m+64+(i%load64(a+8))*load64(m+8);
    bytes_copy(slot+at*load64(m+16),p,count*load64(m+16));
    store64(a+152,at+count);
    if count==need {store64(a+160,i+1);}
    return 1;
}
fn video_async_pcm(a,p,count) {return ve_stage_pcm(a,p,count,0);}
fn video_async_pcm_wait(a,p,count) {return ve_stage_pcm(a,p,count,1);}
fn ve_queued_pcm(x) {
    let queue=load64(x+8448);let m=load64(queue+120);
    if !m {return 1;}
    let i=load64(x+56)-load64(m+24);
    let pcm=m+64+(i%load64(queue+8))*load64(m+8);
    return video_pcm_write(load64(x+24),pcm,ve_audio_count(m,i));
}
fn ve_consume(x,p,planar,i,w,h) {
    // Device adapters can process this slot while the GPU is busy.
    if !load64(x+120) && !ve_queued_pcm(x) {return ve_fail(x);}
    return ve_frame(x,p,planar);
}
fn ve_detach(x,queue,ok,c,d,e) {
    let m=load64(queue+120);if m {syscall(11,m,load64(m),0,0,0,0);}
    store64(x+8448,0);if !ok {ve_fail(x);}return 0;
}
// The queue borrows the export. Join with video_async_close or abort
// before touching the export again. Only the producer owns the lifetime.
fn video_export_queue(x,capacity) {
    if x<=0 || load64(x+8448) || !load64(x+96) || load64(x+72) || load64(x+80) ||
       capacity<1 || capacity>64 {return 0;}
    let v=vm_video(load64(x+8));let d=load64(x+120);let create=0;let join=0;
    let limit=load64(x+48);if !limit {limit=vm_frame_limit(load64(x+8));}
    let callback=native_callback(ve_consume);let release=native_callback(ve_detach);
    if !callback || !release {return 0;}
    if d {
        if !load64(d+40) || !ffi_call(load64(d+40),d,0,0,0,0,0) {return 0;}
        create=load64(d+48);join=load64(d+56);
    }
    let m=0;
    if load64(x+24) && !load64(x+32) {m=ve_audio_slots(x,v,capacity);if !m {return 0;}}
    let a=vid_async_start(load64(v+112),load64(v+120),capacity,x,callback,
                          limit-load64(x+56),create,join);
    if !a {
        if m {syscall(11,m,load64(m),0,0,0,0);}
        return 0;
    }
    store64(a+120,m);store64(a+144,release);store64(x+8448,a);return a;
}
// Main-tier limits in Annex A. The same conservative leaky bucket used
// for AVC can check these levels, each with a one-second CPB.
fn ve_hevc_level(minimum,sizes,n,rate,scale,bits) {
    if minimum<=90 && avce_budget(sizes,n,rate,scale,bits,6000,6000) {return 90;}
    if minimum<=93 && avce_budget(sizes,n,rate,scale,bits,10000,10000) {return 93;}
    if minimum<=120 && avce_budget(sizes,n,rate,scale,bits,12000,12000) {return 120;}
    if minimum<=123 && avce_budget(sizes,n,rate,scale,bits,20000,20000) {return 123;}
    if minimum<=150 && avce_budget(sizes,n,rate,scale,bits,25000,25000) {return 150;}
    if minimum<=153 && avce_budget(sizes,n,rate,scale,bits,40000,40000) {return 153;}
    if minimum<=180 && avce_budget(sizes,n,rate,scale,bits,60000,60000) {
        if minimum<=156 {return 156;}return 180;
    }
    if minimum<=183 && avce_budget(sizes,n,rate,scale,bits,120000,120000) {return 183;}
    return 186;
}
// Check the actual packet sizes only for files whose parameter sets we
// own. Streams have already sent their initialization data. Recompute the
// geometry floor independently for a snapshot cut from a larger movie.
fn ve_signal(m) {
    if load64(m+48) || load64(m+16)==4 {return 1;}
    let v=vm_video(m);let n=load64(v+40);let sizes=alloc(n*4+416);if sizes<=0 {return 0;}
    let bytes=0;let i=0;
    while i<n {
        let len=load64(vm_entry(v,i)+8);vid_put32(sizes+4*i,len);
        bytes=bytes+len;i=i+1;
    }
    let cfg=load64(v+96);let rate=load64(v+8);let scale=load64(v+16);
    let w=load64(v+112);let h=load64(v+120);let ok=1;
    if load64(m+120)==VIDEO_HEVC {
        let minimum=hevce_level((w+7)& -8,(h+7)& -8,rate,scale);
        let level=ve_hevc_level(minimum,sizes,n,rate,scale,bytes*8);
        if load8(cfg+12)!=level {
            // Regenerate hvcC, VPS and SPS together, including emulation
            // prevention. The PPS and wavefront layout stay unchanged.
            let scratch=sizes+n*4;
            let len=hevce_config(scratch,scratch+32,scratch+288,w,h,rate,scale,level);
            ok=len==load64(v+104);
            if ok {bytes_copy(cfg,scratch+32,len);}
        }
    }else {
        let minimum=avce_level_idc((w+15)>>4,(h+15)>>4,rate,scale);
        let level=avce_movie_level(minimum,sizes,n,rate,scale,bytes*8);
        store8(cfg+3,level);store8(cfg+11,level);
    }
    syscall(11,sizes,4*n+416,0,0,0,0);return ok;
}
fn video_export_finish(x) {
    if x<=0 || load64(x+8448) || load64(x+72) {return 0;}
    if load64(x+80) {return 1;}
    store64(x+72,1);let e=load64(x);let n=load64(x+56);
    if !n || (load64(x+48) && n!=load64(x+48)) {return 0;}
    if load64(x+16)==VIDEO_HIGH && (!video_high_finish(e) || !ve_high_drain(x,e)) {return 0;}
    let c=load64(x+24);store64(x+24,0);
    if c && !video_pcm_close(c) {return 0;}
    if load64(x+64)!=n || (load64(x+96)==1 && !ve_signal(load64(x+8))) {return 0;}
    store64(x+80,1);store64(x+72,0);return 1;
}
fn video_export_close(x) {
    if x<=0 || load64(x+8448) {return 0;}
    return ve_release(x,video_export_finish(x));
}
