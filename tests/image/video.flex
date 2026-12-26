// A native reordered H.264 movie with a translating textured patch, a
// rational clock, mono AAC priming and a partial last audio packet.
import "../../libs/image/video.flex";
import "../../libs/video/mov.flex";
import "../../scripts/lib/host.flex";

fn iv_read_frames(c,path) {
    let m=video_mov_open(path,VIDEO_QTRLE,18,14,24,1,2,2);
    let p=h_take(18*14*4);bytes_fill(p,64,18*14*4);
    h_assert(m && video_mov_frame(m,p),"first animation frame");
    bytes_fill(p,218,18*14*4);
    h_assert(video_mov_frame(m,p) && video_mov_close(m),"second animation frame");
    let r=video_open(path);h_assert(r && !video_has_audio_track(r),"silent animation");
    h_assert(!image_video_read(0,r) && !image_video_read(c,0) && image_error(c),"invalid readers");
    let a=image_video_read(c,r);let b=image_video_read(c,r);
    h_assert(a && b && !image_error(c) && !image_video_read(c,r) && image_error(c),"frame boundaries");
    video_close(r);
    h_assert(image_has_alpha(a) && image_has_alpha(b) && image_width(a)==18 && image_height(a)==14 &&
             h_bytes(image_pixels(b),p,18*14*4),"owned animation frame and alpha");
    bytes_fill(p,64,18*14*4);
    h_assert(h_bytes(image_pixels(a),p,18*14*4),"earlier frame survives reader reuse and close");
    image_free(a);image_free(b);return 1;
}

fn iv_generate(path,count,audio) {
    let x=video_export_create(VIDEO_HIGH,130,74,24000,1001,12,count,17,2);
    let samples=video_samples_at(count,24000,1001,48000);
    h_assert(x && video_export_threads(x,1),"source encoder");
    if audio {h_assert(video_export_audio(x,48000,1,96000,samples),"source audio");}
    h_assert(video_export_file(x,path,0),"source destination");
    let frame=h_take(130*74*4);let pcm=h_take(2002*2);let i=0;
    while i<count {
        let j=0;
        while j<130*74 {
            let px=j%130;let py=j/130;
            let u=px-16-i*6;
            let v=24+((px*3+py*7+px*py)%22);
            if u>=0 && u<34 && py>=18 && py<56 {v=174+((u*53+py*67+u*py)%79);}
            bytes_store32(frame+4*j,0xff000000|v*65793);
            j=j+1;
        }
        if audio {
            // Sparse impulses distinguish a shifted stream from silent PCM.
            bytes_fill(pcm,0,4004);store8(pcm+2*(31+i*131)+1,49);
            h_assert(video_export_pcm(x,pcm,2002),"PCM packet");
        }
        h_assert(video_export_frame(x,frame),"source picture");i=i+1;
    }
    h_assert(video_export_close(x),"source export");return 1;
}
fn iv_audio(src,dst) {
    let a=video_audio_open(src);let b=video_audio_open(dst);
    h_assert(a && b && video_audio_rate(b)==48000 && video_audio_channels(b)==1 &&
             video_audio_samples(a)==video_audio_samples(b) &&
             video_frames(a)==video_frames(b),"preserve the audio clock and packet count");
    let i=0;
    while i<video_frames(a) {
        let p=video_packet(a,i);let q=video_packet(b,i);let n=video_sample_size(a,i);
        h_assert(p && q && video_sample_size(b,i)==n && h_bytes(p,q,n) &&
                 video_sample_duration(a,i)==video_sample_duration(b,i),"unaltered AAC packet");
        i=i+1;
    }
    while video_audio_position(a)<video_audio_samples(a) {
        let p=video_audio_read(a);let q=video_audio_read(b);
        h_assert(p && q && video_audio_count(a)==video_audio_count(b) &&
                 h_bytes(p,q,2*video_audio_count(a)),"AAC edit and priming");
    }
    h_assert(!video_audio_read(b),"AAC end");
    video_audio_close(a);video_audio_close(b);return 1;
}
fn iv_check(src,dst,count,factor,scale,audio,track) {
    let v=video_open(dst);let w=130*scale;let h=74*scale;
    h_assert(v && video_codec(v)==VIDEO_AVC && video_width(v)==w && video_height(v)==h &&
             video_frames(v)==factor*count && video_has_audio_track(v)==audio &&
             video_duration(v)*24000==1001*count*video_timescale(v),"MP4 geometry and duration");
    let pts=video_frame_pts(v,0);let i=0;
    while i<factor*count {
        let p=video_read_frame(v);
        h_assert(p && (video_frame_pts(v,i)-pts)*24000*factor==i*1001*video_timescale(v),
                 "constant frame rate in display order");
        if track {
            let n=0;let sum=0;let j=0;
            while j<w*h {
                if load8(p+4*j)>140 {sum=sum+j%w;n=n+1;}
                j=j+1;
            }
            let expected=32+6*vid_min(i,factor*(count-1))/factor;
            h_assert(n>1050*scale*scale && n<1500*scale*scale &&
                     sum/n>=(expected-2)*scale && sum/n<=(expected+3)*scale,
                     h_cat("moving foreground at frame ",h_int(i)));
        }
        i=i+1;
    }
    h_assert(!video_read_frame(v),"final picture boundary");video_close(v);
    if audio {iv_audio(src,dst);}
    return 1;
}
fn main(argc,argv) {
    h_assert(argc==2 || argc==4,"video SCRATCH_DIR [GPU_RESULT RESAMPLED_RESULT]");
    let dir=load64(argv+8);let src=h_cat(dir,"/source.mp4");let dst=h_cat(dir,"/out.mp4");
    if argc==4 {
        iv_check(src,load64(argv+16),9,1,2,1,1);
        iv_check(src,load64(argv+24),9,2,2,1,1);
        h_print(1,"PASS native RDNA texture and interpolated 2x exports with unchanged AAC\n");return h_reset(0);
    }
    let c=image_context_scalar();h_assert(c,"image context");
    iv_read_frames(c,h_cat(dir,"/animation.mov"));
    iv_generate(src,9,1);
    let v=video_open(src);h_assert(v && video_sample_index(v,1)!=1,"reordered input");video_close(v);
    h_assert(image_video_enhance(c,src,dst,2,1,0),image_error(c));
    iv_check(src,dst,9,2,1,1,1);
    let previous=h_read(dst);let n=h_file_size;
    h_assert(!image_video_enhance(c,src,dst,0,1,0) && !image_video_enhance(c,src,dst,9,1,0) &&
             !image_video_enhance(c,src,dst,1,0,0) && !image_video_enhance(c,src,dst,1,2,201) &&
             !image_video_enhance(c,"tests/image/restore-data/brick.png",dst,2,1,0) &&
             image_error(c),"invalid controls and container");
    let after=h_read(dst);
    h_assert(n==h_file_size && h_bytes(previous,after,n),"failed export preserves destination");
    h_assert(image_video_enhance(c,src,dst,3,6,40),image_error(c));
    iv_check(src,dst,9,3,1,1,0);
    let single=h_cat(dir,"/single.mp4");iv_generate(single,1,0);
    h_assert(image_video_enhance(c,single,single,8,1,0),image_error(c));
    iv_check(single,single,1,8,1,0,1);
    h_assert(im_movie_fraction(2147483647500000,4294967295000000)==32768,"long clock");
    image_context_free(c);
    h_print(1,"PASS native video interpolation, stabilization, final hold, audio and atomic export\n");
    return h_reset(0);
}
