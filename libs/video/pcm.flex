// Sample-accurate AAC track for a borrowed mux. Attach before opening the
// output. Finish this handle before the mux. An aborted or failed audio
// stream poisons the entire movie, including on an open-ended recording.
import "mux.flex";
import "wav.flex";
import "aac_encode.flex";

// 0 mux, 8 AAC encoder, 16 sample stride, 24 samples submitted, 32 optional
// WAV, 40 expected sample count, 64 input hop, 4160 zero hop.
fn video_pcm_open(m,rate,channels,bitrate,samples) {
    if m<=0 || load64(m+16) || load64(vm_audio(m)) {return 0;}
    let c=alloc(8256);if c<=0 {return 0;}
    let e=video_aac_open(rate,channels,bitrate);
    if !e || !video_mux_aac(m,video_aac_config(e),video_aac_config_size(e),
                            bitrate,video_aac_delay(e),samples) {
        video_aac_close(e);syscall(11,c,8256,0,0,0,0);return 0;
    }
    store64(c,m);store64(c+8,e);store64(c+16,channels*2);store64(c+40,samples);
    return c;
}
fn video_pcm_samples(c) {if c<=0 {return 0;}return load64(c+24);}
fn vpcm_fail(c) {store64(load64(c)+24,1);return 0;}
fn vpcm_release(c,ok) {
    if !ok {vpcm_fail(c);}
    video_wav_close(load64(c+32));video_aac_close(load64(c+8));
    syscall(11,c,8256,0,0,0,0);return ok;
}
fn video_pcm_abort(c) {if c>0 {vpcm_release(c,0);}return 0;}
fn vpcm_emit(c,p,duration) {
    let e=load64(c+8);let packet=video_aac_frame(e,p);
    if !packet || !video_mux_audio(load64(c),packet,video_aac_size(e),duration) {return vpcm_fail(c);}
    return 1;
}
fn vpcm_limit(c) {
    if load64(load64(c)+16)>=2 {return VID_STREAM_TICKS-1024;}
    return 1023998976;
}
fn vpcm_write(c,p,count) {
    let total=video_pcm_samples(c);let expected=load64(c+40);
    if count<0 || (count && p<=0) || count>vpcm_limit(c)-total ||
       (expected && count>expected-total) {return vpcm_fail(c);}
    let stride=load64(c+16);
    while count {
        let start=total&1023;let n=vid_min(1024-start,count);
        bytes_copy(c+64+start*stride,p,n*stride);
        total=total+n;count=count-n;p=p+n*stride;
        if !(total&1023) && !vpcm_emit(c,c+64,1024) {return 0;}
    }
    store64(c+24,total);return 1;
}
// Interleaved S16LE. The submitted chunk may straddle any number of hops.
fn video_pcm_write(c,p,count) {
    if c<=0 || load64(c+32) || load64(load64(c)+24) {return 0;}
    return vpcm_write(c,p,count);
}
fn video_pcm_close(c) {
    if c<=0 {return 0;}
    let total=video_pcm_samples(c);let expected=load64(c+40);
    if !total || (expected && expected!=total) || load64(load64(c)+24) {return video_pcm_abort(c);}
    let tail=total&1023;
    if tail {
        let stride=load64(c+16);
        bytes_fill(c+64+stride*tail,0,stride*(1024-tail));
        if !vpcm_emit(c,c+64,1024) {return video_pcm_abort(c);}
    }else {tail=1024;}
    // One hop of priming. The drain packet carries only the valid tail.
    return vpcm_release(c,vpcm_emit(c,c+4160,tail));
}
// Round the absolute video clock to the nearest sample, with no accumulated
// error even when the frame period is not a whole number of samples.
fn video_samples_at(frames,rate,scale,hz) {
    if frames<0 || frames>VID_STREAM_FRAMES || rate<1 || rate>2147483647 || scale<1 ||
       scale>4294967295 || frames*scale>VID_STREAM_TICKS || hz<1 || hz>768000 {return -1;}
    return (frames*scale*hz+rate/2)/rate;
}
fn video_pcm_wav(m,path,bitrate) {
    if m<=0 {return 0;}
    let w=video_wav_open(path);if !w {return 0;}
    // Keep the source identity on the mux, including after the WAV has
    // closed and a final replay can still be saved. Reuse reader scratch.
    if syscall(5,load64(w),w+64,0,0,0,0) {return video_wav_close(w);}
    let v=vm_video(m);let hz=video_wav_rate(w);let channels=video_wav_channels(w);
    let samples=video_samples_at(load64(v+24)/load64(v+16),load64(v+8),load64(v+16),hz);
    if !bitrate {bitrate=vid_min(128000,6*hz)*channels;}
    let c=video_pcm_open(m,hz,channels,bitrate,samples);
    if !c {return video_wav_close(w);}
    let a=vm_audio(m);store64(a+144,load64(w+64));store64(a+152,load64(w+72));
    store64(c+32,w);return c;
}
// Align a WAV to the requested video frame boundary. Trim surplus samples
// or append silence to a short source. No resampling or pitch changes.
fn video_pcm_sync(c,frames) {
    if c<=0 || !load64(c+32) || load64(load64(c)+24) {return 0;}
    let w=load64(c+32);let v=vm_video(load64(c));
    let target=video_samples_at(frames,load64(v+8),load64(v+16),video_wav_rate(w));
    if target<video_pcm_samples(c) || target>vpcm_limit(c) {return vpcm_fail(c);}
    while video_pcm_samples(c)<target {
        let remaining=video_wav_samples(w)-video_pcm_samples(c);
        let count=vid_min(target-video_pcm_samples(c),1024);let p=c+4160;
        if remaining>0 {
            count=vid_min(count,remaining);p=video_wav_read(w,count);
            if !p {return vpcm_fail(c);}
        }
        if !vpcm_write(c,p,count) {return 0;}
    }
    return 1;
}
