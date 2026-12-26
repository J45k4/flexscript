// One display-order input interface for all native video encoders. Audio,
// bitrate, replay and the sink are independent of the chosen picture codec.
// Submit frames, then close (drain) or abort. All failures are sticky once
// media submission starts. Setup failures leave ownership with the caller.
import "async.flex";
import "encoder_cpu.flex";
import "hdr10.flex";
import "bitrate.flex";
import "pcm.flex";
import "replay.flex";

// 0 encoder session, 8 mux, 16 codec, 24 PCM, 32 WAV mode, 40 rate control,
// 48 expected frames or 0, 56 accepted, 64 packets, 72 error, 80 drained,
// 88 QP, 96 sink (1 mux, 2 Annex B, 3 IVF), 104 raw fd, 112 key interval,
// 120 driver bitrate, 128..255 QP history in input order,
// 256/4352 raw output paths, 8448 active recording queue.
fn ve_release(x,ok) {
    let m=load64(x+8);venc_close(load64(x));
    video_rate_close(load64(x+40));
    if load64(x+24) {video_pcm_abort(load64(x+24));ok=0;}
    if load64(x+96)>=2 {
        video_mux_abort(m);ok=file_atomic_finish(x+256,x+4352,load64(x+104),ok);
    }else if ok {ok=video_mux_close(m);}
    else {video_mux_abort(m);}
    syscall(11,x,8456,0,0,0,0);return ok;
}
fn video_export_abort(x) {if x>0 && !load64(x+8448) {ve_release(x,0);}return 0;}
// Open the encoder before the mux. The backend supplies its own headers,
// so a hardware session never needs a shadow CPU encoder for the same codec.
fn video_export_open(backend,device,codec,w,h,rate,scale,interval,frames,qp,bframes) {
    if frames<0 || frames>1000000 {return 0;}
    let s=venc_open(backend,device,codec,w,h,rate,scale,interval,qp,bframes);
    if !s {return 0;}
    let x=alloc(8456);if x<=0 {return venc_close(s);}
    store64(x,s);store64(x+16,codec);store64(x+48,frames);store64(x+88,qp);store64(x+112,interval);
    let format=codec;if format==VIDEO_HIGH {format=VIDEO_AVC;}
    if format==VIDEO_HEVC10 {format=VIDEO_HEVC;}
    let m=video_mux_create(format,w,h,rate,scale,frames,load64(s+88),load64(s+96));
    store64(x+8,m);
    // Validate the SPS as well as the hvcC summary supplied by a driver.
    // Never label an 8-bit or SDR hardware stream as a Main 10 HDR master.
    if !m || (codec==VIDEO_HEVC10 && !load64(vm_video(m)+144)) ||
       (codec==VIDEO_HEVC && hevc_depth(load64(m+8784))!=8) ||
       !video_mux_reorder(m,load64(s+104)) {return video_export_abort(x);}
    return x;
}
fn video_export_create(codec,w,h,rate,scale,interval,frames,qp,bframes) {
    return video_export_open(video_encoder_cpu(),0,codec,w,h,rate,scale,interval,frames,qp,bframes);
}
fn video_export_backend(x) {if x<=0 {return 0;}return load64(load64(x)+176);}
fn video_export_caps(x) {if x<=0 {return 0;}return load64(load64(x)+8);}
fn video_export_surface_type(x) {if x<=0 {return 0;}return load64(load64(x)+112);}

// Backwards-compatible attachment. The mux may already have published
// its header. Swap only after a successful open with identical avcC.
fn ve_attach_baseline(x,backend,device) {
    if x<=0 || load64(x+8448) || load64(x+56) || load64(x+72) || load64(x+80) ||
       load64(x+16)!=VIDEO_AVC || !load64(load64(x)+168) || video_export_surface_type(x) {return 0;}
    let old=load64(x);
    let s=venc_open(backend,device,VIDEO_AVC,video_encoder_width(old),video_encoder_height(old),
                    video_encoder_rate(old),video_encoder_scale(old),video_encoder_interval(old),video_encoder_qp(old),0);
    if !s {return 0;}
    let len=load64(old+96);
    if !load64(s+168) || load64(s+104) || (load64(s+8)&VIDEO_CAP_DRIVER_BITRATE) ||
       load64(s+96)!=len || bytes_common_prefix(load64(s+88),load64(old+88),len)!=len {
        return venc_close(s);
    }
    store64(x,s);venc_close(old);return 1;
}

fn ve_idle(x) {
    if x<=0 {return 0;}
    let a=load64(x+8448);
    return !a || (!video_async_failed(a) && !video_async_pending(a));
}
fn video_export_threads(x,limit) {
    if x<=0 || load64(x+8448) || load64(x+56) || limit<0 || limit>12 {return 0;}
    return (video_export_caps(x)&VIDEO_CAP_THREADS) && venc_call(load64(x),VIDEO_ENC_THREADS,limit,0,0,0)==1;
}
fn video_export_bitrate(x,bps) {
    if !ve_idle(x) || load64(x+72) || load64(x+80) {return 0;}
    if video_export_caps(x)&VIDEO_CAP_DRIVER_BITRATE {
        if bps<1000 || bps>1000000000 || venc_call(load64(x),VIDEO_ENC_BITRATE,bps,0,0,0)!=1 {return 0;}
        store64(x+120,bps);return 1;
    }
    if load64(x+40) {return video_rate_target(load64(x+40),bps);}
    let v=vm_video(load64(x+8));
    let r=video_rate_open(load64(v+8),load64(v+16),load64(x+112),load64(x+88),bps);
    store64(x+40,r);return r!=0;
}
fn video_export_qp(x) {
    if x<=0 || load64(x+120) {return -1;}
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
    if !ve_idle(x) || load64(x+96)>=2 || load64(x+72) || load64(x+80) {return 0;}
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
    if !out || !ve_signal(x,out) {return video_mux_abort(out);}
    return video_mux_close(out);
}
fn ve_elementary(x,path,ivf) {
    if x<=0 || (load64(x+16)==VIDEO_AV1)!=ivf || load64(x+96) || load64(x+24) ||
       load64(load64(x+8)+72) {return 0;}
    let n=file_atomic_len(path,4064);if n<=0 {return 0;}bytes_copy(x+256,path,n+1);
    let fd=file_atomic_begin(x+256,x+4352);if fd<0 {return 0;}
    if ivf {
        let p=load64(x+8)+8320;let s=load64(x);
        bytes_copy(p,"DKIF",4);bytes_store32(p+4,32<<16);bytes_copy(p+8,"AV01",4);
        bytes_store32(p+12,video_encoder_width(s)|(video_encoder_height(s)<<16));
        bytes_store32(p+16,video_encoder_rate(s));bytes_store32(p+20,video_encoder_scale(s));
        store64(p+24,0);
        if !file_atomic_write(fd,p,32) {return file_atomic_finish(x+256,x+4352,fd,0);}
    }
    store64(x+96,2+ivf);store64(x+104,fd);return 1;
}
fn video_export_annexb(x,path) {return ve_elementary(x,path,0);}
fn video_export_ivf(x,path) {return ve_elementary(x,path,1);}
fn ve_ivf(x,p,n,key,pts) {
    let m=load64(x+8);let fd=load64(x+104);let header=m+8320;
    if pts!=load64(x+64) || n>67108862 || (!pts && !key) || !vm_picture(m,p,n,key) {return 0;}
    // Include a zero-length temporal delimiter at the start of each unit.
    bytes_store32(header,n+2);store64(header+4,pts);store8(header+12,18);store8(header+13,0);
    return file_atomic_write(fd,header,14) && file_atomic_write(fd,p,n);
}
fn ve_ivf_count(x,n) {
    let header=load64(x+8)+8320;bytes_store32(header,n);let written=0;
    while written<4 {
        let k=syscall(18,load64(x+104),header+written,4-written,24+written,0,0);
        if k>0 {written=written+k;}else if k!=-4 {return 0;}
    }
    return 1;
}
fn ve_fail(x) {store64(x+72,1);return 0;}
fn video_export_pcm(x,p,count) {
    if x<=0 || load64(x+8448) || load64(x+72) || load64(x+80) {return 0;}
    if !load64(x+96) || !video_pcm_write(load64(x+24),p,count) {return ve_fail(x);}
    return 1;
}
// Use the muxer's validated configuration and access units even for raw
// streams. A hardware encoder may return multiple NALs per picture.
fn ve_nal(fd,start,p,n) {
    return file_atomic_write(fd,start,4) && file_atomic_write(fd,p,n);
}
fn ve_annexb(x,p,n,key,pts) {
    let m=load64(x+8);let fd=load64(x+104);
    if (!load64(x+64) && !key) || !vm_timestamp(m,pts,key) || !vm_picture(m,p,n,key) {return 0;}
    let start=m+8320;vid_put32(start,1);
    if key {
        // An optional access unit delimiter must stay ahead of the
        // parameter sets inserted at each random access point.
        let hevc=load64(m+120)==VIDEO_HEVC;let first=load8(p+4);
        if (hevc && (first>>1)==35) || (!hevc && (first&31)==9) {
            let len=vid_u32(p);
            if !ve_nal(fd,start,p+4,len) {return 0;}
            p=p+4+len;n=n-4-len;
        }
        if hevc {
            let slot=load64(m+8784)+768;let i=0;
            while i<3 {
                if !ve_nal(fd,start,load64(slot),load64(slot+8)) {return 0;}
                slot=slot+16;i=i+1;
            }
        }else {
            let c=load64(vm_video(m)+96);let sps=vid_u16(c+6);let pps=vid_u16(c+9+sps);
            if !ve_nal(fd,start,c+8,sps) || !ve_nal(fd,start,c+11+sps,pps) {return 0;}
        }
    }
    while n {
        if n<5 {return 0;}
        let len=vid_u32(p);if !len || len>n-4 || !ve_nal(fd,start,p+4,len) {return 0;}
        p=p+4+len;n=n-4-len;
    }
    return 1;
}
fn ve_send(x,p,n,key,pts) {
    let r=load64(x+40);let dts=load64(x+64);
    if r && !video_rate_note(r,n,key,load64(x+128+8*(pts&15))) {return 0;}
    if load64(x+96)==2 {if !ve_annexb(x,p,n,key,pts) {return 0;}}
    else if load64(x+96)==3 {if !ve_ivf(x,p,n,key,pts) {return 0;}}
    else {
        if load64(x+32) && !video_pcm_sync(load64(x+24),dts+1) {return 0;}
        if !video_mux_video(load64(x+8),p,n,key,pts) {return 0;}
    }
    store64(x+64,dts+1);return 1;
}
// Drain in decode order. Always make the first receive after a successful
// deferred submit, even when audio failed, so a busy device releases input.
fn ve_receive(x,accepted,ok) {
    let s=load64(x);
    while load64(x+64)<accepted {
        if !load64(s+136) {
            let status=venc_call(s,VIDEO_ENC_RECEIVE,load64(x+64),0,0,0);
            if !status && !load64(s+136) {return ok;}
            if status!=1 || !load64(s+136) {return 0;}
        }
        let pts=load64(s+160);
        if !ok || pts>=accepted || (load64(x+40) && pts<accepted-16) ||
           !ve_send(x,load64(s+136),load64(s+144),load64(s+152),pts) {return 0;}
        store64(s+136,0);
    }
    return ok && !load64(s+136);
}
fn ve_frame(x,p,kind,bytes) {
    if x<=0 || load64(x+72) || load64(x+80) {return 0;}
    store64(x+72,1);
    let i=load64(x+56);let limit=load64(x+48);let s=load64(x);
    if !load64(x+96) || p<=0 || i>=vm_frame_limit(load64(x+8)) || (limit && i>=limit) ||
       !venc_accepts(s,kind) {return 0;}
    if kind==VIDEO_INPUT_SURFACE && !load64(x+8448) {
        if bytes<0 {return 0;}
        p=venc_call(s,VIDEO_ENC_SURFACE,p,bytes,-1,0);if p<=0 {return 0;}
    }
    let qp=video_export_qp(x);store64(x+128+8*(i&15),qp);
    if venc_call(s,VIDEO_ENC_SUBMIT,p,kind,i,qp)!=1 {return 0;}
    // Work on audio between device dispatch and completion. A delayed
    // picture can leave the same absolute WAV boundary pending.
    let ok=1;
    if load64(x+8448) {
        if load64(x+32) {ok=video_pcm_sync(load64(x+24),load64(x+64)+1);}
        else {ok=ve_queued_pcm(x);}
    }
    if !ve_receive(x,i+1,ok) {return 0;}
    store64(x+56,i+1);store64(x+72,0);return 1;
}
fn video_export_frame(x,rgba) {return x>0 && !load64(x+8448) && ve_frame(x,rgba,VIDEO_INPUT_RGBA,0);}
fn video_export_yuv(x,yuv) {return x>0 && !load64(x+8448) && ve_frame(x,yuv,VIDEO_INPUT_YUV,0);}
fn video_export_yuv10(x,yuv) {return x>0 && !load64(x+8448) && ve_frame(x,yuv,VIDEO_INPUT_YUV10,0);}
fn video_export_surface(x,p,bytes) {
    return x>0 && !load64(x+8448) && ve_frame(x,p,VIDEO_INPUT_SURFACE,bytes);
}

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
fn ve_consume(x,p,kind,i,w,h) {return ve_frame(x,p,kind,0);}
fn ve_detach(x,queue,ok,c,d,e) {
    let m=load64(queue+120);if m {syscall(11,m,load64(m),0,0,0,0);}
    venc_call(load64(x),VIDEO_ENC_UNQUEUE,0,0,0,0);
    store64(x+8448,0);if !ok {ve_fail(x);}return 0;
}
// The queue borrows the export. Join with video_async_close or abort
// before touching the export again. Only the producer owns the lifetime.
fn video_export_queue(x,capacity) {
    if x<=0 || load64(x+8448) || !load64(x+96) || load64(x+72) || load64(x+80) ||
       capacity<1 || capacity>64 || !(video_export_caps(x)&VIDEO_CAP_ASYNC) {return 0;}
    let v=vm_video(load64(x+8));let s=load64(x);
    let limit=load64(x+48);if !limit {limit=vm_frame_limit(load64(x+8));}
    let callback=native_callback(ve_consume);let release=native_callback(ve_detach);
    if !callback || !release {return 0;}
    let m=0;
    if load64(x+24) && !load64(x+32) {m=ve_audio_slots(x,v,capacity);if !m {return 0;}}
    store64(s+120,0);store64(s+128,0);
    let a=0;
    if venc_call(s,VIDEO_ENC_QUEUE,capacity,0,0,0)==1 {
        a=vid_async_start(load64(v+112),load64(v+120),capacity,x,callback,limit-load64(x+56),s);
    }
    if !a {
        venc_call(s,VIDEO_ENC_UNQUEUE,0,0,0,0);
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
fn ve_signal(x,m) {
    if !load64(load64(x)+168) || load64(m+48) || load64(m+16)==4 {return 1;}
    let v=vm_video(m);let n=load64(v+40);let sizes=alloc(n*4+416);if sizes<=0 {return 0;}
    let bytes=0;let i=0;
    while i<n {
        let len=load64(vm_entry(v,i)+8);vid_put32(sizes+4*i,len);
        bytes=bytes+len;i=i+1;
    }
    let cfg=load64(v+96);let rate=load64(v+8);let scale=load64(v+16);
    let w=load64(v+112);let h=load64(v+120);let ok=1;
    if load64(m+120)==VIDEO_HEVC {
        let ctb=32;let width=(w+7)& -8;let height=(h+7)& -8;
        if load64(load64(x)+168)==2 {ctb=64;width=(w+63)& -64;height=(h+15)& -16;}
        let minimum=hevce_level(width,height,rate,scale);
        let level=ve_hevc_level(minimum,sizes,n,rate,scale,bytes*8);
        if load8(cfg+12)!=level {
            // Regenerate hvcC, VPS and SPS together, including emulation
            // prevention. The PPS and wavefront layout stay unchanged.
            let scratch=sizes+n*4;
            let depth=8;if load64(x+16)==VIDEO_HEVC10 {depth=10;}
            let len=hevce_config_ctb(scratch,scratch+32,scratch+288,w,h,rate,scale,level,depth,ctb);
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
    store64(x+72,1);let n=load64(x+56);
    if !n || (load64(x+48) && n!=load64(x+48)) {return 0;}
    if venc_call(load64(x),VIDEO_ENC_FINISH,0,0,0,0)!=1 || !ve_receive(x,n,1) {return 0;}
    let c=load64(x+24);store64(x+24,0);
    if c && !video_pcm_close(c) {return 0;}
    if load64(x+64)!=n || (load64(x+96)==1 && !ve_signal(x,load64(x+8))) {return 0;}
    if load64(x+96)==3 && !ve_ivf_count(x,n) {return 0;}
    store64(x+80,1);store64(x+72,0);return 1;
}
fn video_export_close(x) {
    if x<=0 || load64(x+8448) {return 0;}
    return ve_release(x,video_export_finish(x));
}
