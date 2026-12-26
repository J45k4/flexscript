// Shared by the film and flight game. A clean render can stay on the
// device. HUD and windowed runs record the same pixels seen by the player.
import "../../libs/video/rdna_export.flex";
import "../../libs/video/rdna_capture.flex";
import "options.flex";

// 0 export, 8 async queue, 16 colour converter, 24 device encoder,
// 32 RGBA bytes, 40 replay path, 48 saved manually, 56 compact AVC movie.
fn orb_record_requested(argc,argv,path) {
    return vid_mp4_suffix(path) || orb_flag(argc,argv,"--instant-replay") || orb_flag(argc,argv,"--connect");
}
fn orb_record_abort(c) {
    if c>0 {
        video_async_abort(load64(c+8));video_export_abort(load64(c));
        video_mp4_abort(load64(c+56));video_rdna_capture_close(load64(c+16));
        syscall(11,c,64,0,0,0,0);
    }
    return 0;
}
fn orb_record_open(argc,argv,dir,path,w,h,rate,scale,frames,surface,live) {
    let name=b_option(argc,argv,"--codec","h264");let codec=VIDEO_AVC;
    if h_equal(name,"high") {codec=VIDEO_HIGH;}
    else if h_equal(name,"hevc") {codec=VIDEO_HEVC;}
    else if !h_equal(name,"h264") {return 0;}
    let interval=orb_arg(argc,argv,"--keyint","48");let qp=orb_arg(argc,argv,"--qp","19");
    let bframes=0;
    if codec==VIDEO_HIGH {bframes=orb_arg(argc,argv,"--bframes","2");}
    else if orb_flag(argc,argv,"--bframes") {return 0;}
    let device=orb_flag(argc,argv,"--rdna-encode");let bps=orb_arg(argc,argv,"--bitrate","0");
    let audio=b_option(argc,argv,"--audio",0);let abps=orb_arg(argc,argv,"--audio-bitrate","0");
    let slots="0";if live {slots="3";}
    let capacity=orb_arg(argc,argv,"--async",slots);let fragment=orb_arg(argc,argv,"--fragment","0");
    let replay=b_option(argc,argv,"--instant-replay",0);let host=b_option(argc,argv,"--connect",0);
    let span=orb_arg(argc,argv,"--replay-frames","600");let bytes=orb_arg(argc,argv,"--replay-bytes","67108864");
    let port=b_option(argc,argv,"--port",0);let timeout=orb_arg(argc,argv,"--timeout","10000");
    if (path && !vid_mp4_suffix(path)) || (host && (path || !port || !h_number(port) || h_number(port)>65535)) ||
       (port && !host) || (device && codec!=VIDEO_AVC) || (!audio && abps) ||
       (replay && (!vid_mp4_suffix(replay) || h_equal(path,replay))) ||
       (audio && (h_equal(audio,path) || h_equal(audio,replay))) {return 0;}
    let c=alloc(64);if c<=0 {return 0;}
    store64(c+24,device);store64(c+32,w*h*4);store64(c+40,replay);
    if surface && !device {store64(c+16,video_rdna_capture_open(dir,w,h));}
    if path && codec==VIDEO_AVC && !device && !audio && !bps && !fragment && !replay {
        let movie=0;
        if frames {movie=video_mp4_open(path,w,h,rate,scale,interval,frames,qp);}
        else {movie=video_mp4_record(path,w,h,rate,scale,interval,qp);}
        if !movie {return orb_record_abort(c);}
        store64(c+56,movie);
        if capacity {
            let a=video_async_open(movie,capacity);if !a {return orb_record_abort(c);}
            store64(c+8,a);store64(c+56,0);
        }
        return c;
    }
    let x=video_export_create(codec,w,h,rate,scale,interval,frames,qp,bframes);
    store64(c,x);
    if !x || (bps && !video_export_bitrate(x,bps)) || (audio && !video_export_wav(x,audio,abps)) ||
       (device && !video_export_rdna(x,dir)) {return orb_record_abort(c);}
    if (host || path) && replay && !video_export_replay(x,span,bytes) {return orb_record_abort(c);}
    if host {
        if !fragment {fragment=6;}
        if !video_export_connect(x,host,port,fragment,timeout) {return orb_record_abort(c);}
    }else if path {
        if !video_export_file(x,path,fragment) {return orb_record_abort(c);}
    }else if fragment || !replay || !video_export_buffer(x,span,bytes) {return orb_record_abort(c);}
    if capacity {
        let a=video_export_queue(x,capacity);if !a {return orb_record_abort(c);}
        store64(c+8,a);
    }
    return c;
}
fn orb_record_device(c) {return c && (load64(c+16) || load64(c+24));}
// If the encoder is still busy with every slot, render into the usual
// scratch surface and wait only when submitting the finished picture.
fn orb_record_target(c) {
    if !c || !load64(c+24) || !load64(c+8) {return 0;}
    return video_async_target(load64(c+8));
}
fn orb_record_picture(c,p,surface) {
    let x=load64(c);let a=load64(c+8);let bytes=load64(c+32);
    if surface && load64(c+24) {
        if a {return video_async_surface_wait(a,p,bytes)==1;}
        return video_export_surface(x,p,bytes);
    }
    if surface {p=video_rdna_capture_yuv(load64(c+16),p,bytes);}
    if a {
        if surface {return video_async_yuv_wait(a,p)==1;}
        return video_async_frame_wait(a,p)==1;
    }
    if x {return ve_frame(x,p,surface);}
    return vid_mp4_encode(load64(c+56),p,surface);
}
// A replay hotkey takes a synchronous snapshot between submissions. The
// ring continues to record and later key presses can replace that clip.
fn orb_record_snapshot(c) {
    if !c || !load64(c+40) {return 0;}
    if load64(c+8) && !video_async_flush(load64(c+8)) {return 0;}
    if !video_export_save(load64(c),load64(c+40)) {return 0;}
    store64(c+48,1);return 1;
}
fn orb_record_close(c) {
    let x=load64(c);let a=load64(c+8);let ok=1;
    if a {ok=video_async_close(a);store64(c+8,0);}
    if !ok {return orb_record_abort(c);}
    let saved=1;
    if load64(c+40) && !load64(c+48) {
        if !video_export_finish(x) {return orb_record_abort(c);}
        saved=video_export_save(x,load64(c+40));
        if !saved {h_print(2,"Replay unavailable or cannot publish clip\n");}
    }
    if x {ok=video_export_close(x);}
    if load64(c+56) {ok=video_mp4_close(load64(c+56));}
    video_rdna_capture_close(load64(c+16));syscall(11,c,64,0,0,0,0);return ok && saved;
}
