import "../../scripts/lib/host.flex";
import "../../libs/video.flex";

// Two red 16x16 frames encoded with x264 Baseline. Omit the optional SEI.
fn check_avc() {
    let config=h_unhex("0142c00affe100156742c00ada7b011000000300100000030320f1226a01000568ce0f2c80");
    let idr=h_unhex("000000136588840bf118a00024731c0004436380009ad6");
    let delta=h_unhex("00000005419a202bd4");
    let b=avc_open(config,37,16,16);h_assert(b,"avcC");
    h_assert(!avc_decode(b,delta,9),"missing reference");
    let n=5;
    while n<23 {
        vid_put32(idr,n-4);h_assert(!avc_decode(b,idr,n),"truncated IDR");
        n=n+1;
    }
    vid_put32(idr,19);
    let frame=avc_decode(b,idr,23);h_assert(frame,"IDR");
    let expected=h_take(384);
    bytes_fill(expected,81,256);bytes_fill(expected+256,90,64);bytes_fill(expected+320,240,64);
    h_assert(bytes_common_prefix(frame,expected,384)==384,"YUV red");
    h_assert(!avc_decode(b,delta,8),"truncated P");
    frame=avc_decode(b,delta,9);
    h_assert(frame && bytes_common_prefix(frame,expected,384)==384,"P reference");
    return avc_close(b);
}
fn main(argc,argv) {
    h_environment(argc,argv);check_avc();
    if argc==1 {return 0;}
    let r=video_open(load64(argv+8));h_assert(r,"MP4 open");
    if argc==3 {
        let i=h_number(load64(argv+16));
        h_assert(video_seek(r,i) && !video_pixels(r) && video_next(r),"seek and next");
        let n=video_width(r)*video_height(r)*4;
        h_assert(h_write(1,video_pixels(r),n)==n,"frame");
        h_assert(video_seek(r,0) && video_next(r) && !video_seek(r,video_frames(r)),"rewind");
        h_assert(h_write(1,video_pixels(r),n)==n,"first frame");
    }else {
        let i=0;let row=h_take(40);
        h_assert(video_frame_index(r,-1)==-1 && video_sample_index(r,video_frames(r))==-1,"order bounds");
        while i<video_frames(r) {
            let sample=video_sample_index(r,i);
            h_assert(video_frame_index(r,sample)==i && video_frame_pts(r,i)==video_pts(r,sample),"inverse order");
            if i {h_assert(video_frame_pts(r,i)>=video_frame_pts(r,i-1),"display timestamps");}
            store64(row,video_sample_size(r,i));store64(row+8,video_dts(r,i));
            store64(row+16,video_pts(r,i));store64(row+24,video_sample_duration(r,i));
            store64(row+32,video_is_key(r,i));h_assert(h_write(1,row,40)==40,"table");i=i+1;
        }
    }
    video_close(r);return 0;
}
