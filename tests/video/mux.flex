// Repackage the reordered High fixture from pictures.flex with short,
// interleaved AAC. Check editing, sample tables and failure publication.
import "../../scripts/lib/host.flex";
import "../../libs/video/mux.flex";
import "../../libs/video/replay.flex";
import "../../libs/video/read.flex";

fn check_mux_clock(frames,rate,scale) {
    let c=h_unhex("0164000affe100186764000aacd94426c044000003000400000300c83c48965801000668ebe3cb22c0fdf8f800");
    let m=video_mux_create(VIDEO_AVC,64,64,rate,scale,frames,c,45);
    h_assert(m && video_mux_reorder(m,2),"High mux configuration");
    bytes_fill(c,0,45);return m;
}
fn check_mux_new(frames) {return check_mux_clock(frames,24000,1001);}
fn check_mux_write(path,frames,fragment) {
    let m=check_mux_new(frames);let a=h_unhex("1190");let samples=0;
    if frames {samples=10010;}
    h_assert(video_mux_aac(m,a,2,128000,1024,samples) &&
             !video_mux_aac(m,a,2,128000,1024,samples),"single audio track");
    h_assert(video_mux_file(m,path,fragment) && !video_mux_reorder(m,0),"file sink");
    let silence=h_unhex("21100000001c");let packets=h_take(40);
    store64(packets,h_unhex("000000266588840033fffedf32f814cdc589cecc805c9e94c25c763716bf83028621f03eb790963f9081"));
    store64(packets+8,h_unhex("0000000a419a246c42bffe388dc0"));
    store64(packets+16,h_unhex("00000008419e427885ff09b9"));
    store64(packets+24,h_unhex("00000008019e617442bf0c38"));
    store64(packets+32,h_unhex("00000008019e636a42bf0c39"));
    let i=0;
    while i<5 {
        h_assert(video_mux_audio(m,silence,6,1024) && video_mux_audio(m,silence,6,1024),"AAC packet");
        let p=load64(packets+i*8);
        h_assert(video_mux_video(m,p,vid_u32(p)+4,!i,load8("04213"+i)-48),"reordered packet");
        i=i+1;
    }
    h_assert(video_mux_audio(m,silence,6,794) && video_mux_close(m),"partial last audio packet");
    return 1;
}
fn check_mux_read(path) {
    let a=video_audio_open(path);let r=video_open(path);
    h_assert(r && video_frames(r)==5 && video_duration(r)==5005 && video_timescale(r)==24000,"video track");
    h_assert(a && video_audio_rate(a)==48000 && video_audio_channels(a)==2 &&
             video_audio_samples(a)==10010 && video_frames(a)==11,"edited audio track");
    let i=0;
    while i<5 {
        h_assert(video_frame_pts(r,i)==(i+2)*1001 && video_dts(r,i)==i*1001 &&
                 video_is_key(r,i)==!i && video_read_yuv(r),"presentation order");
        i=i+1;
    }
    h_assert(video_seek(r,2) && video_read_yuv(r),"seek inside GOP");
    i=0;
    while i<10010 {
        let p=video_audio_read(a);h_assert(p && !load64(p),"PCM silence");i=i+video_audio_count(a);
    }
    h_assert(i==10010 && !video_audio_read(a) && video_audio_seek(a,10009) &&
             video_audio_read(a) && video_audio_count(a)==1,"exact audio end");
    video_close(r);video_audio_close(a);return 1;
}
fn check_mux_bad(path) {
    let key=h_unhex("000000266588840033fffedf32f814cdc589cecc805c9e94c25c763716bf83028621f03eb790963f9081");
    let p=h_unhex("0000000a419a246c42bffe388dc0");
    let m=check_mux_new(0);
    h_assert(video_mux_file(m,path,0) && video_mux_video(m,key,42,1,0) &&
             !video_mux_video(m,p,14,0,0) && !video_mux_close(m),"duplicate timestamp");
    m=check_mux_new(0);
    h_assert(video_mux_file(m,path,1) && video_mux_video(m,key,42,1,0) &&
             video_mux_video(m,p,14,0,2) && !video_mux_close(m),"missing timestamp");
    m=check_mux_new(2);
    h_assert(!video_mux_stream(m,-1,1,0) && video_mux_file(m,path,0) &&
             video_mux_video(m,key,42,1,0) && !video_mux_close(m),"short movie");
    m=check_mux_new(1);
    h_assert(video_mux_aac(m,h_unhex("1190"),2,128000,1024,0) && video_mux_file(m,path,0) &&
             video_mux_video(m,key,42,1,0) && video_mux_audio(m,h_unhex("21100000001c"),6,1024) &&
             !video_mux_close(m),"empty audio");
    return 1;
}
// Speed through more than 27 hours by submitting an already compressed
// IDR and silence at 10 fps. Both absolute track clocks cross 2^32, and
// the last 17 pictures must still produce a small, zero-based recording.
fn check_mux_long_replay(path) {
    let m=check_mux_clock(0,50000,5000);
    let key=h_unhex("000000266588840033fffedf32f814cdc589cecc805c9e94c25c763716bf83028621f03eb790963f9081");
    let silence=h_unhex("21100000001c");
    h_assert(video_mux_aac(m,h_unhex("1190"),2,128000,1024,0) &&
             video_mux_replay(m,17,8192) && video_mux_buffer(m),"long replay setup");
    let i=0;let samples=0;
    while i<1000032 {
        while samples<(i+1)*4800+1024 {
            h_assert(video_mux_audio(m,silence,6,1024),"continuous AAC");samples=samples+1024;
        }
        h_assert(video_mux_video(m,key,42,1,i),"continuous IDR");i=i+1;
    }
    h_assert(!load64(vm_video(m)+80) && !load64(vm_audio(m)+80) &&
             video_mux_replay_frames(m)==17 && video_mux_save(m,path) && video_mux_close(m),
             "constant space replay beyond the file index cap");
    let v=video_open(path);let a=video_audio_open(path);
    h_assert(v && a && video_frames(v)==17 && video_duration(v)==85000 &&
             video_audio_samples(a)==81600 && video_seek(v,16) && video_read_yuv(v) &&
             video_audio_seek(a,81599) && video_audio_read(a) && video_audio_count(a)==1,
             "rebased long replay");
    video_close(v);video_audio_close(a);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"mux scratch.mp4");let path=load64(argv+8);
    check_mux_write(path,5,0);check_mux_read(path);check_mux_bad(path);check_mux_read(path);
    check_mux_write(path,0,0);check_mux_read(path);
    check_mux_write(path,5,2);check_mux_read(path);
    check_mux_write(path,0,1);check_mux_read(path);
    check_mux_long_replay(path);
    return 0;
}
