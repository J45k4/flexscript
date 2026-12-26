// Stream packed RGBA8 or planar 4:2:0 frames through stdin/stdout.
// Only the full CLI supplies callbacks for ROCr and system DNS.
import "host.flex";
import "../../libs/video.flex";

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
fn fv_hevc_suffix(path) {
    let n=h_len(path);
    return (n>=4 && h_equal(path+n-4,".265")) ||
           (n>=5 && (h_equal(path+n-5,".h265") || h_equal(path+n-5,".hevc")));
}
// Packed display-referred RGBA64LE from the film finisher. Convert in
// place with rounding. The alpha byte remains ignored by video codecs.
fn fv_narrow(p,count) {
    let i=0;
    while i<count {
        let v=load8(p+2*i)|(load8(p+2*i+1)<<8);store8(p+i,(v+128)/257);i=i+1;
    }
    return 1;
}
fn fv_submit(frame,planar,queue,x,mp4,mov) {
    if queue {
        if planar {return video_async_yuv_wait(queue,frame)==1;}
        return video_async_frame_wait(queue,frame)==1;
    }
    if x {return ve_frame(x,frame,planar);}
    if mp4 {return vid_mp4_encode(mp4,frame,planar);}
    return video_mov_frame(mov,frame);
}
fn fv_encode(argc,argv,device,connect) {
    let name=0;let codec=0;let w=0;let h=0;let frames= -1;
    let format="rgba";let qp= -1;let threads=0;let bframes= -1;
    let rate=24;let scale=1;let interval=48;let path=0;let arg=2;
    let audio=0;let abps=0;let bps=0;let fragment=0;let queue_size=0;
    let host=0;let port=0;let timeout=10000;let rdna=0;
    let replay=0;let replay_path=0;let replay_bytes=67108864;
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
        else if h_equal(key,"--bframes") {bframes=h_number(value);}
        else if h_equal(key,"--bitrate") {bps=h_number(value);h_assert(bps,"expected positive bitrate");}
        else if h_equal(key,"--audio") {audio=value;}
        else if h_equal(key,"--audio-bitrate") {abps=h_number(value);h_assert(abps,"expected positive audio bitrate");}
        else if h_equal(key,"--fragment") {fragment=h_number(value);}
        else if h_equal(key,"--connect") {host=value;}
        else if h_equal(key,"--port") {port=value;}
        else if h_equal(key,"--timeout") {timeout=h_number(value);}
        else if h_equal(key,"--async") {queue_size=h_number(value);}
        else if h_equal(key,"--rdna") {rdna=value;}
        else if h_equal(key,"--replay") {replay=h_number(value);}
        else if h_equal(key,"--replay-output") {replay_path=value;}
        else if h_equal(key,"--replay-bytes") {replay_bytes=h_number(value);}
        else if h_equal(key,"--output") {path=value;}
        else {h_die("unknown encoder option");}
        arg=arg+2;
    }
    let pipe=h_equal(path,"-");let raw264=fv_annexb_suffix(path);let raw265=fv_hevc_suffix(path);
    let annexb=raw264 || raw265;
    h_assert((host && !path && port) || (!host && !port && (path || replay_path)),
             "choose --output FILE, --connect HOST --port PORT or replay-only output");
    if host {
        h_assert(connect,"this static build supports fMP4 on stdout with --output -");
        let number=h_number(port);
        h_assert(number>=1 && number<=65535 && timeout>=1 && timeout<=3600000,"invalid TCP port or timeout");
    }
    if (pipe || host) && !fragment {fragment=6;}
    if !name {
        name="qtrle";
        if vid_mp4_suffix(path) || raw264 || pipe || host || !path {name="h264";}
        if raw265 {name="hevc";}
    }
    if h_equal(name,"h264") {codec=VIDEO_AVC;}
    if h_equal(name,"high") {codec=VIDEO_HIGH;}
    if h_equal(name,"hevc") || h_equal(name,"h265") {codec=VIDEO_HEVC;}
    if h_equal(name,"qtrle") {codec=VIDEO_QTRLE;}
    if h_equal(name,"rpza") {codec=VIDEO_RPZA;}
    h_assert(codec,"expected --codec h264, high, hevc, qtrle or rpza");
    let planar=h_equal(format,"yuv420p");let wide=h_equal(format,"rgba64le");
    let quicktime=codec==VIDEO_QTRLE || codec==VIDEO_RPZA;
    h_assert(planar || wide || h_equal(format,"rgba"),"expected --input rgba, rgba64le or yuv420p");
    h_assert(frames && frames<=1000000 && (frames>0 || !quicktime),"expected --frames 1..1000000");
    h_assert(video_bound(VIDEO_QTRLE,w,h) && rate && scale && interval,"invalid dimensions or timing");
    h_assert((!abps || audio) && (!audio || (!h_equal(audio,path) && !h_equal(audio,replay_path))),
             "use a separate --audio WAV source");
    h_assert(!replay_path || (!h_equal(replay_path,path) && replay && !annexb),
             "use --replay FRAMES with a distinct --replay-output CLIP.mp4");
    h_assert(!replay || replay_path,"expected --replay-output CLIP.mp4");
    h_assert(!annexb || (!audio && !fragment && ((codec==VIDEO_HEVC)==raw265)),
             "elementary output requires a matching codec without audio or fragments");
    h_assert(codec==VIDEO_HIGH || bframes<0,"--bframes requires --codec high");
    if bframes<0 {bframes=2*(codec==VIDEO_HIGH);}
    h_assert(!rdna || device,"--rdna requires the full flexvideo build");
    h_assert(!rdna || codec==VIDEO_AVC,"--rdna requires h264");
    let mov=0;let mp4=0;let x=0;let queue=0;let ok=1;
    if quicktime {
        h_assert(path && !pipe && !vid_mp4_suffix(path) && !annexb && !planar && qp<0 &&
                 !threads && !audio && !fragment && !queue_size && !bps && !replay,
                 "MOV requires packed RGBA input, a frame count and a .mov destination");
        mov=video_mov_open(path,codec,w,h,rate,scale,interval,frames);
        h_assert(mov,"invalid MOV output");
    }else {
        if qp<0 {qp=21;}
        h_assert(qp<=51 && bframes<=8 && threads<=12 && !((w|h)&1),
                 "expected even dimensions, --qp 0..51, --bframes 0..8 and --threads 0..12");
        // Preserve the compact one-chunk AVC layout for simple captures.
        if codec==VIDEO_AVC && !audio && !fragment && !annexb && !rdna && !bps && !replay {
            if frames<0 {mp4=video_mp4_record(path,w,h,rate,scale,interval,qp);}
            else {mp4=video_mp4_open(path,w,h,rate,scale,interval,frames,qp);}
            ok=mp4 && (!threads || video_h264_set_threads(mp4,threads));
            if ok && queue_size {
                queue=video_async_open(mp4,queue_size);ok=queue!=0;
                if queue {mp4=0;} // plain queue owns the movie
            }
        }else {
            let count=frames;if count<0 {count=0;}
            x=video_export_create(codec,w,h,rate,scale,interval,count,qp,bframes);
            ok=x && (!threads || video_export_threads(x,threads)) && (!bps || video_export_bitrate(x,bps)) &&
               (!audio || video_export_wav(x,audio,abps));
            if ok && rdna {ok=ffi_call(device,x,rdna,0,0,0,0);}
            if ok && replay && (path || host) {ok=video_export_replay(x,replay,replay_bytes);}
            if ok {
                if host {ok=ffi_call(connect,x,host,port,fragment,timeout,0);}
                else if pipe {ok=video_export_stream(x,1,fragment,0);}
                else if annexb {ok=video_export_annexb(x,path);}
                else if path {ok=video_export_file(x,path,fragment);}
                else {ok=!fragment && video_export_buffer(x,replay,replay_bytes);}
            }
            if ok && queue_size {queue=video_export_queue(x,queue_size);ok=queue!=0;}
        }
        if !ok {
            video_export_abort(x);video_mp4_abort(mp4);
            if rdna {ffi_call(device,0,0,0,0,0,0);}
            h_die("cannot start encoder, audio, queue or destination");
        }
    }
    let bytes=w*h*(4<<wide);if planar {bytes=w*h*3/2;}
    let frame=alloc(bytes);ok=frame>0;let i=0;let end=0;
    while ok && !end && (frames<0 || i<frames) {
        let input=fv_read(frame,bytes);
        if !input && frames<0 {end=1;ok=i>0;}
        else if input!=1 {ok=0;}
        else {
            if wide {fv_narrow(frame,w*h*4);}
            ok=fv_submit(frame,planar,queue,x,mp4,mov);i=i+1;
        }
    }
    if frame>0 {syscall(11,frame,bytes,0,0,0,0);}
    if queue {
        if ok {ok=video_async_close(queue);}else {video_async_abort(queue);}
    }
    let saved=1;
    if x {
        if ok && replay {
            ok=video_export_finish(x);
            if ok {saved=video_export_save(x,replay_path);}
        }
        if ok {ok=video_export_close(x);}else {video_export_abort(x);}
        if rdna {ffi_call(device,0,0,0,0,0,0);}
    }else if mp4 {
        if ok {ok=video_mp4_close(mp4);}else {video_mp4_abort(mp4);}
    }else if mov {
        if ok {ok=video_mov_close(mov);}else {video_mov_abort(mov);}
    }
    h_assert(ok,"incomplete input, encoding or publication failure");
    h_assert(saved,"replay unavailable or cannot publish clip");return 0;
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
// Decode an fMP4 pipe or a single incoming TCP stream. Bind only to
// loopback unless the caller explicitly requests a different interface.
fn fv_live(argc,argv,listen) {
    h_assert(argc>=3,"expected live yuv, decode or pcm");
    let cmd=load64(argv+16);let pcm=h_equal(cmd,"pcm");let rgba=h_equal(cmd,"decode");
    h_assert(pcm || rgba || h_equal(cmd,"yuv"),"expected live yuv, decode or pcm");
    let arg=3;let bind="127.0.0.1";let port=0;let timeout=10000;
    while arg<argc {
        h_assert(arg+1<argc,"missing option value");
        let key=load64(argv+8*arg);let value=load64(argv+8*arg+8);
        if h_equal(key,"--port") {port=value;}
        else if h_equal(key,"--bind") {bind=value;}
        else if h_equal(key,"--timeout") {timeout=h_number(value);}
        else {h_die("unknown live input option");}
        arg=arg+2;
    }
    let fd=0;
    if port {
        h_assert(listen,"this static build reads live fMP4 from stdin");
        let n=h_number(port);
        h_assert(n>=1 && n<=65535 && timeout>0 && timeout<=3600000,"invalid TCP port or timeout");
        let listener=ffi_call(listen,bind,port,0,0,0,0);h_assert(listener>=0,"cannot listen for fMP4");
        h_print(2,"Listening for one fMP4 stream\n");
        fd=tcp_accept(listener,net_now()+timeout);tcp_close(listener);
        h_assert(fd>=0,"no incoming fMP4 stream");
    }else {h_assert(argc==3,"expected --port PORT");timeout=0;}
    let s=video_live_open(fd,timeout);let ok=s && (!pcm || video_live_channels(s));let event=1;
    while ok && event>0 {
        event=video_live_next(s);
        if event>0 && (event==VIDEO_LIVE_SOUND)==pcm {
            let p=video_live_data(s);let bytes=video_live_bytes(s);
            if rgba {p=video_live_rgba(s);bytes=video_live_width(s)*video_live_height(s)*4;}
            ok=p && h_write(1,p,bytes)==bytes;
        }
    }
    video_live_close(s);if port {tcp_close(fd);}
    h_assert(ok && !event,"invalid or incomplete fMP4, missing track, timeout or output failure");
    return 0;
}
fn fv_main(argc,argv,device,connect,listen) {
    h_environment(argc,argv);
    if argc>1 && h_equal(load64(argv+8),"live") {return fv_live(argc,argv,listen);}
    if argc>1 && h_equal(load64(argv+8),"encode") {return fv_encode(argc,argv,device,connect);}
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
    h_print(2,"flexvideo info FILE\nflexvideo pcm FILE [START_SAMPLE]\nflexvideo decode|yuv FILE [FRAME]\nflexvideo packet FILE INDEX\n");
    h_print(2,"flexvideo live yuv|decode|pcm");
    if listen {h_print(2," [--port PORT --bind 127.0.0.1 --timeout MS]");}
    h_print(2,"\nflexvideo encode --width W --height H --output FILE [--fps 24 --scale 1 --keyint 48]\n");
    h_print(2,"  .mp4, .h264 or .hevc [--frames N --codec h264|high|hevc --qp 21 --bframes 2 --threads 0]\n");
    h_print(2,"  [--input rgba|rgba64le|yuv420p --bitrate BPS --audio PCM.wav --audio-bitrate BPS]\n");
    h_print(2,"  [--async SLOTS] [--fragment FRAMES] [--replay N --replay-output FILE --replay-bytes BYTES]\n");
    if device {h_print(2,"  [--rdna DIR] for H.264 on gfx1201\n");}
    h_print(2,"  Stream fMP4 via --output -");
    if connect {h_print(2," or --connect HOST --port PORT [--timeout MS]");}
    h_print(2,"\n  .mov --frames N [--codec qtrle|rpza --input rgba]\n");
    return 1;
}
