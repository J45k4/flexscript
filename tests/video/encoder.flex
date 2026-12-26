// An independent driver with opaque, noncontiguous surface IDs. Use the
// native HEVC encoder as a packet fixture, delay one picture until the
// next input, and advertise our own parameter sets and rate controller.
// No Radeon runtime or access to the export session's layout.
import "../../scripts/lib/host.flex";
import "../../libs/video.flex";

// 0 mode for failure injection, 8 close count, 16 queue balance,
// 24 submitted, 32 finishing, 40 bitrate, 48 encoder, 56 hvcC size,
// 64 hvcC, 320 temporary header, 448 writer, 512 solid input frame.
fn test_device_open(s,d) {
    if video_encoder_width(s)!=32 || video_encoder_height(s)!=32 ||
       video_encoder_rate(s)!=30 || video_encoder_scale(s)!=1 ||
       video_encoder_interval(s)!=3 || video_encoder_qp(s)!=22 || video_encoder_bframes(s) {return 0;}
    let e=video_hevc_open(32,32,30,1,3,22);if !e {return 0;}
    store64(d+48,e);
    let len=hevce_config(d+448,d+64,d+320,32,32,30,1,150);
    store64(d+56,len);
    if load64(d)==1 {store8(d+64,0);}
    // A Main 10 summary wrapped around an 8-bit SDR SPS must fail even
    // if the driver's surface and header-length checks all succeeded.
    if load64(d)==12 {store8(d+65,2);vid_put16(d+81,0xfafa);}
    if load64(d)==13 {len=hevce_config_depth(d+448,d+64,d+320,32,32,30,1,150,10);}
    if !video_encoder_bind(s,"test-device",d,d+64,len,0,81) {return video_hevc_close(e);}
    return load64(d)!=10; // fail after binding and require a close
}
fn test_device_id(i) {return 503+127*i;}
fn test_device(s,op,p,kind,i,qp) {
    if op==VIDEO_ENC_CAPS {
        if !p || (kind!=VIDEO_HEVC && kind!=VIDEO_HEVC10) {return 0;}
        return VIDEO_CAP_SURFACE|VIDEO_CAP_TARGET|VIDEO_CAP_ASYNC|VIDEO_CAP_DRIVER_BITRATE;
    }
    if op==VIDEO_ENC_OPEN {return test_device_open(s,p);}
    let d=video_encoder_context(s);let mode=load64(d);
    if op==VIDEO_ENC_CLOSE {
        video_hevc_close(load64(d+48));store64(d+8,load64(d+8)+1);return 1;
    }
    if op==VIDEO_ENC_BITRATE {store64(d+40,p);return 1;}
    if op==VIDEO_ENC_QUEUE {store64(d+16,load64(d+16)+1);return mode!=2;}
    if op==VIDEO_ENC_UNQUEUE {store64(d+16,load64(d+16)-1);return 1;}
    if op==VIDEO_ENC_TARGET {return test_device_id(p);}
    if op==VIDEO_ENC_SURFACE {
        if kind || (p!=42 && p!=test_device_id(i)) {return 0;}
        if i<0 {return p;}return test_device_id(i);
    }
    if op==VIDEO_ENC_SUBMIT {
        if kind!=VIDEO_INPUT_SURFACE || load64(d+24)!=i || (load64(d+40) && qp!= -1) ||
           (!i && p!=42) || (i && p!=test_device_id((i-1)%2)) {return 0;}
        store64(d+24,i+1);return 1;
    }
    if op==VIDEO_ENC_FINISH {store64(d+32,1);return mode!=3;}
    if op==VIDEO_ENC_RECEIVE {
        if mode==4 {return -1;}
        if mode==5 {return 1;} // missing packet
        if mode==6 {return 0;} // failed to drain
        if !load64(d+32) && p+1==load64(d+24) {return 0;}
        let e=load64(d+48);bytes_fill(d+512,30+10*p,4096);
        let packet=video_hevc_frame(e,d+512);
        if mode==7 {p=99;} // future PTS
        // Hardware often emits an access unit delimiter before the slice.
        // Reuse the consumed input as packet scratch until the next receive.
        let n=video_hevc_size(e);let key=video_hevc_is_key(e);
        if !packet || n>4096-7 {return -1;}
        vid_put32(d+512,3);vid_put16(d+516,0x4601);store8(d+518,0x10+32*(!key));
        bytes_copy(d+519,packet,n);
        return video_encoder_packet(s,d+512,7+n,key,p);
    }
    return 0;
}
fn test_device_start(d) {
    return video_export_open(native_callback(test_device),d,VIDEO_HEVC,32,32,30,1,3,0,22,0);
}
fn test_device_annex(path) {
    let d=h_zero(h_take(4608),4608);let x=test_device_start(d);
    h_assert(x && video_export_annexb(x,path) && video_export_surface(x,42,0) &&
             video_export_close(x) && load64(d+8)==1,"delayed raw output");
    let p=h_read(path);
    h_assert(h_file_size>13 && vid_u32(p)==1 && vid_u16(p+4)==0x4601 && load8(p+6)==0x10 &&
             vid_u32(p+7)==1 && vid_u16(p+11)==0x4001,"delimiter precedes repeated VPS");
    return 1;
}
fn test_device_read(d,path,n) {
    let v=video_open(path);let len=load64(d+56);
    h_assert(v && video_codec(v)==VIDEO_HEVC && video_frames(v)==n &&
             video_config_size(v)==len && h_bytes(video_config(v),d+64,len),"preserve device headers");
    let i=0;
    while i<n {h_assert(video_read_yuv(v),"device output decode");i=i+1;}
    return video_close(v);
}
fn test_device_record(path) {
    let d=h_zero(h_take(4608),4608);let x=test_device_start(d);
    h_assert(x && h_equal(video_export_backend(x),"test-device") && video_export_surface_type(x)==81 &&
             (video_export_caps(x)&VIDEO_CAP_TARGET) && !video_export_threads(x,2) &&
             video_export_bitrate(x,400000) && video_export_qp(x)== -1 && load64(d+40)==400000 &&
             video_export_replay(x,4,65536) && video_export_file(x,path,0),"custom driver setup");
    h_assert(video_export_surface(x,42,0) && video_export_frames(x)==1 && !video_export_packets(x),
             "first input delayed");
    let a=video_export_queue(x,2);
    h_assert(a && load64(d+16)==1 && !video_export_surface(x,42,0),"borrow export");
    let i=0;
    while i<6 {
        let handle=video_async_target_wait(a);
        h_assert(handle==test_device_id(i%2) && handle==video_async_target(a),"opaque target");
        if i&1 {handle=42;}
        h_assert(video_async_surface_wait(a,handle,0)==1,"queued handle");i=i+1;
    }
    h_assert(video_async_close(a) && !load64(d+16) && video_export_frames(x)==7 &&
             video_export_packets(x)==6 && video_export_finish(x) && video_export_packets(x)==7 &&
             video_export_finish(x) && !video_export_surface(x,42,0),"delayed packet drain");
    let clip=h_cat(path,".replay.mp4");
    h_assert(video_export_replay_frames(x)==4 && video_export_save(x,clip) && video_export_close(x) &&
             load64(d+8)==1,"driver replay and single close");
    test_device_read(d,path,7);test_device_read(d,clip,4);return 1;
}
fn test_device_errors(path) {
    let saved=h_read(path);let size=h_file_size;
    let mode=1;
    while mode<=11 {
        let d=h_zero(h_take(4608),4608);store64(d,mode);
        let x=test_device_start(d);
        if mode==1 || mode==10 {h_assert(!x,"reject invalid headers or partial open");}
        else {
            h_assert(x && video_export_file(x,path,0),"failure setup");
            if mode==2 {
                h_assert(!video_export_queue(x,1) && !load64(d+16) &&
                         video_export_surface(x,42,0),"queue rollback leaves synchronous use available");
                video_export_abort(x);
            }else if mode==11 {
                let a=video_export_queue(x,2);
                h_assert(a && video_async_target(a)==test_device_id(0),"abort with a borrowed slot");
                video_async_abort(a);h_assert(!video_export_close(x),"cannot publish aborted queue");
            }else if mode==8 || mode==9 {
                let a=video_export_queue(x,2);h_assert(a,"bad input queue");
                if mode==8 {h_assert(video_async_frame(a,d+512)== -1,"reject unsupported host input");}
                else {h_assert(video_async_surface(a,999,0)== -1,"reject unknown surface ID");}
                h_assert(video_async_failed(a) && !video_async_close(a) && !video_export_close(x),
                         "queue failure sticks");
            }else {
                let ok=video_export_surface(x,42,0);
                h_assert(ok==(mode!=4 && mode!=5) && !video_export_close(x),"fail invalid packet or drain");
            }
        }
        let got=h_read(path);
        h_assert(!load64(d+16) && load64(d+8)==1 && h_file_size==size && h_bytes(got,saved,size),
                 "failure releases driver and preserves existing movie");
        mode=mode+1;
    }
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"encoder scratch.mp4");let path=load64(argv+8);
    let cpu=video_encoder_cpu();let device=native_callback(test_device);
    let bad=h_zero(h_take(4608),4608);store64(bad,12);
    h_assert(!video_export_open(device,bad,VIDEO_HEVC10,32,32,30,1,3,0,22,0) &&
             load64(bad+8)==1,"reject Main 10 label on 8-bit stream");
    store64(bad,13);
    h_assert(!video_export_open(device,bad,VIDEO_HEVC,32,32,30,1,3,0,22,0) &&
             load64(bad+8)==2,"reject 10-bit stream in 8-bit session");
    let caps=video_encoder_caps(cpu,0,VIDEO_HIGH);
    h_assert((caps&VIDEO_CAP_BFRAMES) && (caps&VIDEO_CAP_ASYNC) && !(caps&VIDEO_CAP_SURFACE) &&
             !video_encoder_caps(0,0,VIDEO_AVC) && !video_encoder_caps(cpu,0,999) &&
             !video_encoder_caps(device,0,VIDEO_HEVC) && !video_encoder_caps(device,1,VIDEO_AVC) &&
             !video_export_open(device,1,VIDEO_HEVC,32,32,30,1,3,0,22,1),"capability negotiation");
    let x=video_export_create(VIDEO_HIGH,32,32,30,1,3,0,22,1);
    h_assert(x && h_equal(video_export_backend(x),"cpu") && !video_export_surface_type(x) &&
             video_export_file(x,path,0),"default CPU backend");
    let a=video_export_queue(x,1);
    h_assert(a && !video_async_target(a) && !video_async_failed(a) && video_async_close(a),
             "querying a CPU target is harmless");
    video_export_abort(x);
    test_device_record(path);test_device_errors(path);test_device_annex(h_cat(path,".hevc"));
    h_print(1,"Encoder backends passed device handles, delayed output, replay and cleanup\n");return 0;
}
