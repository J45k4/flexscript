// Stream packed RGBA8 or planar 4:2:0 frames through stdin/stdout.
import "lib/host.flex";
import "../libs/video.flex";

fn fv_read(p,n) {
    let start=p;
    while n {
        let k=syscall(0,0,p,n,0,0,0);
        if k>0 {p=p+k;n=n-k;}
        else if !k && p==start {return 0;} // clean EOF between frames
        else if k!=-4 {return -1;}
    }
    return 1;
}
fn fv_annexb_suffix(path) {
    let n=h_len(path);
    return (n>=4 && h_equal(path+n-4,".264")) ||
           (n>=5 && load8(path+n-5)==46 && (load8(path+n-4)|32)==104 && h_equal(path+n-3,"264"));
}
fn fv_encode(argc,argv) {
    let name=0;let codec=0;let w=0;let h=0;let frames= -1;
    let format="rgba";let qp= -1;let threads=0;
    let rate=24;let scale=1;let interval=48;let path=0;let arg=2;
    while arg<argc {
        let key=load64(argv+arg*8);
        h_assert(arg+1<argc,"missing option value");
        let value=load64(argv+arg*8+8);
        if h_equal(key,"--codec") {name=value;}
        else if h_equal(key,"--input") {format=value;}
        else if h_equal(key,"--qp") {qp=h_number(value);}
        else if h_equal(key,"--threads") {threads=h_number(value);}
        else if h_equal(key,"--width") {w=h_number(value);}
        else if h_equal(key,"--height") {h=h_number(value);}
        else if h_equal(key,"--frames") {frames=h_number(value);}
        else if h_equal(key,"--fps") {rate=h_number(value);}
        else if h_equal(key,"--scale") {scale=h_number(value);}
        else if h_equal(key,"--keyint") {interval=h_number(value);}
        else if h_equal(key,"--output") {path=value;}
        else {h_die("unknown encoder option");}
        arg=arg+2;
    }
    let annexb=fv_annexb_suffix(path);
    if !name {name="qtrle";if vid_mp4_suffix(path) || annexb {name="h264";}}
    let h264=h_equal(name,"h264");let planar=h_equal(format,"yuv420p");
    h_assert(planar || h_equal(format,"rgba"),"expected --input rgba or yuv420p");
    h_assert(frames && frames<=1000000 && (frames>0 || h264),"expected --frames 1..1000000");
    let v=0;let tmp=0;let fd= -1;
    if h264 {
        if qp<0 {qp=21;}
        h_assert(qp<=51 && !((w|h)&1),"H.264 requires even dimensions and --qp 0..51");
        h_assert(threads<=12,"expected --threads 0..12");
        if annexb {
            v=video_h264_open(w,h,rate,scale,interval,qp);
            if v {
                tmp=h_take(4096);fd=file_atomic_begin(path,tmp);
                if fd<0 {video_h264_close(v);h_die("invalid H.264 output path");}
            }
        }else if frames<0 {v=video_mp4_record(path,w,h,rate,scale,interval,qp);}
        else {v=video_mp4_open(path,w,h,rate,scale,interval,frames,qp);}
        if v && threads {video_h264_set_threads(v,threads);}
    }else {
        h_assert(!planar && qp<0 && !threads,"--qp, --threads and YUV input require H.264");
        if h_equal(name,"qtrle") {codec=VIDEO_QTRLE;}
        if h_equal(name,"rpza") {codec=VIDEO_RPZA;}
        h_assert(codec,"expected --codec h264, qtrle or rpza");
        h_assert(!vid_mp4_suffix(path) && !annexb,"use .mov for QuickTime codecs");
        v=video_mov_open(path,codec,w,h,rate,scale,interval,frames);
    }
    h_assert(v,"check --output, dimensions, frame count, rate and key interval");
    let bytes=w*h*4;if planar {bytes=w*h*3/2;}
    let frame=alloc(bytes);let ok=frame>0;let i=0;
    let end=0;
    while ok && !end && (frames<0 || i<frames) {
        let input=fv_read(frame,bytes);
        if !input && frames<0 {end=1;ok=i>0;}
        else if input!=1 {ok=0;}
        else {
            if annexb {ok=avce_frame(v,frame,planar) && video_h264_write_annexb(v,fd);}
            else if planar {ok=video_mp4_yuv(v,frame);}
            else if h264 {ok=video_mp4_frame(v,frame);}
            else {ok=video_mov_frame(v,frame);}
            i=i+1;
        }
    }
    if frame>0 {syscall(11,frame,bytes,0,0,0,0);}
    if annexb {
        video_h264_close(v);ok=file_atomic_finish(path,tmp,fd,ok);
    }else if !ok {
        if h264 {video_mp4_abort(v);}else {video_mov_abort(v);}
        h_die("incomplete frame input or movie write failed");
    }else if h264 {ok=video_mp4_close(v);}else {ok=video_mov_close(v);}
    h_assert(ok,"movie publication failed");return 0;
}
fn fv_audio_info(a) {
    h_print(1,"audio_codec=aac\n");
    h_print(1,h_cat3("audio_rate=",h_int(video_audio_rate(a)),"\n"));
    h_print(1,h_cat3("audio_channels=",h_int(video_audio_channels(a)),"\n"));
    h_print(1,h_cat3("audio_samples=",h_int(video_audio_samples(a)),"\n"));
    return 0;
}
fn fv_pcm(path,start) {
    let a=video_audio_open(path);h_assert(a,"unsupported or missing AAC track");
    h_assert(video_audio_seek(a,start),"invalid PCM sample offset");
    while video_audio_position(a)<video_audio_samples(a) {
        let p=video_audio_read(a);
        if !p {
            let at=video_audio_position(a);video_audio_close(a);
            h_die(h_cat("invalid or unsupported AAC data at PCM sample ",h_int(at)));
        }
        let n=video_audio_count(a)*video_audio_channels(a)*2;
        if h_write(1,p,n)!=n {video_audio_close(a);h_die("output failure");}
    }
    video_audio_close(a);return 0;
}
fn fv_info(r) {
    let name="qtrle";let codec=video_codec(r);
    if codec==VIDEO_RPZA {name="rpza";}
    if codec==VIDEO_AVC {name="h264";}
    if codec==VIDEO_HEVC {name="hevc";}
    h_print(1,h_cat3("codec=",name,"\n"));
    if codec==VIDEO_AVC && video_config_size(r)>=4 {
        h_print(1,h_cat3("avc_profile_idc=",h_int(load8(video_config(r)+1)),"\n"));
        h_print(1,h_cat3("avc_level_idc=",h_int(load8(video_config(r)+3)),"\n"));
    }
    h_print(1,h_cat3("width=",h_int(video_width(r)),"\n"));
    h_print(1,h_cat3("height=",h_int(video_height(r)),"\n"));
    h_print(1,h_cat3("frames=",h_int(video_frames(r)),"\n"));
    h_print(1,h_cat3("timescale=",h_int(video_timescale(r)),"\n"));
    h_print(1,h_cat3("duration_ticks=",h_int(video_duration(r)),"\n"));
    let ready=video_decoder_ready(r);
    if vid_planar(r) && ready {
        h_print(1,h_cat3("bit_depth=",h_int(video_depth(r)),"\n"));
    }
    h_print(1,h_cat3("decoder_ready=",h_int(ready),"\n"));
    return 0;
}
fn fv_decode(r,yuv,frame) {
    if !video_decoder_ready(r) || (yuv && !vid_planar(r)) {
        video_close(r);h_die("unsupported video configuration or pixel format");
    }
    let i=0;let n=video_width(r)*video_height(r)*4;
    if yuv {n=video_yuv_bytes(r);}
    let end=video_frames(r);
    if frame>=0 {
        if !video_seek(r,frame) {video_close(r);h_die("invalid frame or failed seek");}
        i=frame;end=frame+1;
    }
    while i<end {
        let p=0;
        if yuv {p=video_read_yuv(r);}else {p=video_read_frame(r);}
        if !p {video_close(r);h_die(h_cat("invalid or unsupported video at display frame ",h_int(i)));}
        if h_write(1,p,n)!=n {video_close(r);h_die("output failure");}
        i=i+1;
    }
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc>1 && h_equal(load64(argv+8),"encode") {return fv_encode(argc,argv);}
    if argc==3 || argc==4 {
        let cmd=load64(argv+8);let path=load64(argv+16);
        let info=h_equal(cmd,"info");let yuv=h_equal(cmd,"yuv");
        let packet=h_equal(cmd,"packet");let decode=yuv || h_equal(cmd,"decode");
        if h_equal(cmd,"pcm") {
            let start=0;if argc==4 {start=h_number(load64(argv+24));}
            return fv_pcm(path,start);
        }
        if argc==3 && info {
            let r=video_open(path);let a=video_audio_open(path);
            h_assert(r || (a && !video_has_picture_track(a)),"invalid or unsupported MP4/MOV file");
            if r {fv_info(r);video_close(r);}
            if a {fv_audio_info(a);video_audio_close(a);}
            return 0;
        }
        if decode || (argc==4 && packet) {
            let i=-1;if argc==4 {i=h_number(load64(argv+24));}
            let r=video_open(path);h_assert(r,"invalid or unsupported MP4/MOV video");
            if packet {
                let p=video_packet(r,i);let size=video_sample_size(r,i);
                h_assert(p && h_write(1,p,size)==size,"invalid sample index or output failure");
            }else {fv_decode(r,yuv,i);}
            video_close(r);return 0;
        }
    }
    h_die("flexvideo info FILE\nflexvideo pcm FILE [START_SAMPLE]\nflexvideo decode|yuv FILE [FRAME]\nflexvideo packet FILE INDEX\nflexvideo encode --width W --height H --output FILE [--fps 24 --scale 1 --keyint 48]\n  .mp4 or .h264 [--frames N --codec h264 --qp 21 --input rgba|yuv420p --threads 0]\n  .mov --frames N [--codec qtrle|rpza --input rgba]");
    return 1;
}
