// The movie adapters use display timestamps, so reordered AVC/HEVC
// pictures and untrimmed encoder priming do not shift frame interpolation.
import "core.flex";
import "../video/read.flex";
import "../video/copy_audio.flex";

// State owns the video reader, optional audio reader and export session.
// Payload fields after them are duration, output count, first PTS and
// the reduced rate numerator and denominator for the MP4 writer.
fn im_movie_close(m,ok) {
    if m<=0 {return 0;}
    let x=load64(m+16);let a=load64(m+8);
    if ok && a {ok=video_export_aac_sync(x,a,1);}
    if ok {ok=video_export_close(x);}else {video_export_abort(x);}
    video_audio_close(a);video_close(load64(m));
    syscall(11,m,64,0,0,0,0);return ok;
}
fn im_movie_error(c,m,reason) {
    im_movie_close(m,0);return im_fail(c,reason);
}
fn im_movie_open(c,path,factor,cfr) {
    if c<=0 {return 0;}
    im_ok(c);
    if path<=0 || factor<1 || factor>8 {return im_fail(c,"Expected an input movie and a rate multiplier from 1 to 8");}
    let m=alloc(64);if m<=0 {return im_fail(c,"Cannot allocate movie state");}
    let r=video_open(path);store64(m,r);
    if !r || !video_decoder_ready(r) {return im_movie_error(c,m,"Cannot decode input movie");}
    if (video_width(r)|video_height(r))&1 {return im_movie_error(c,m,"H.264 output requires even dimensions");}
    let count=video_frames(r)*factor;let duration=video_duration(r);
    if count<1 || count>1000000 || duration<1 || duration>4294967295 ||
       video_timescale(r)<1 || video_timescale(r)>4294967295 {
        return im_movie_error(c,m,"Movie exceeds output timing or frame count bounds");
    }
    let start=video_frame_pts(r,0);let i=1;let prev=0;
    while i<video_frames(r) {
        let t=video_frame_pts(r,i)-start;
        if t<=prev || t>=duration {return im_movie_error(c,m,"Invalid movie presentation times");}
        if cfr && t*video_frames(r)!=duration*i {
            return im_movie_error(c,m,"Variable frame rate requires the CPU resampler");
        }
        prev=t;i=i+1;
    }
    let rate=count*video_timescale(r);let a=rate;let b=duration;
    while b {let rem=a%b;a=b;b=rem;}
    store64(m+24,duration);store64(m+32,count);store64(m+40,start);
    store64(m+48,rate/a);store64(m+56,duration/a);
    if video_has_audio_track(r) {
        let audio=video_audio_open(path);
        if !audio {return im_movie_error(c,m,"Input audio must be a supported AAC-LC track");}
        store64(m+8,audio);
    }
    return m;
}
fn im_movie_start(c,m,dst,backend,device,scale) {
    let r=load64(m);
    let x=video_export_open(backend,device,VIDEO_AVC,video_width(r)*scale,video_height(r)*scale,
                            load64(m+48),load64(m+56),48,load64(m+32),19,0);
    store64(m+16,x);
    if !x {return im_fail(c,"Cannot initialize H.264 export at this size and frame rate");}
    if load64(m+8) && !video_export_aac_begin(x,load64(m+8)) {
        return im_fail(c,"Unsupported AAC configuration or edit delay");
    }
    if !video_export_file(x,dst,0) {return im_fail(c,"Cannot open movie destination");}
    return 1;
}
fn im_movie_audio(m) {
    return !load64(m+8) || video_export_aac_sync(load64(m+16),load64(m+8),0);
}
