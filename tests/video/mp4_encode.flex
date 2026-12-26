// End-to-end native MP4 export, including atomic failure and random access.
import "../../scripts/lib/host.flex";
import "../../libs/video.flex";

fn enc_movie_budget() {
    let sizes=h_take(40);let i=0;
    while i<10 {vid_put32(sizes+4*i,8);i=i+1;}
    h_assert(avce_movie_level(42,sizes,10,5,1,640)==42,"respect size and timing level");
    // Both clips average about 12 Mb/s. In the first the second sample
    // fills a 20 Mbit buffer exactly. One extra byte needs a larger CPB.
    vid_put32(sizes,1500000);vid_put32(sizes+4,1500000);
    h_assert(avce_movie_level(30,sizes,10,5,1,24000512)==32,"burst at buffer limit");
    vid_put32(sizes,1500001);
    h_assert(avce_movie_level(30,sizes,10,5,1,24000520)==40,"burst above buffer limit");
    h_assert(avce_movie_level(30,sizes,10,30000,1001,24000520)==50,"fractional average rate");
    h_assert(avce_movie_level(60,sizes,1,2147483647,4294967295,12000008)==60,
             "maximum timing terms");
    return 1;
}

fn enc_movie_pixels(src,w,h,t) {
    let y=0;
    while y<h {
        let x=0;
        while x<w {
            let tx=x-2*t;
            let c=0x203050+0x10101*((x+y)>>2);
            if tx>=0 && tx<22 && y>=6 && y<32 {c=0x22aaff;}
            if x+3*t>56 && x+3*t<74 && y>h/2 {c=0xff4a12;}
            bytes_store32(src+4*(w*y+x),c|((x+t)<<24));x=x+1;
        }
        y=y+1;
    }
    return src;
}
fn enc_movie_fail(path,src) {
    h_assert(!video_mp4_open(0,16,16,24,1,1,1,21) && !video_mp4_open(path,15,16,24,1,1,1,21) &&
             !video_mp4_open(path,16,16,24,1,1,0,21) && !video_mp4_open(path,16,16,24,1,1,1,52),
             "writer arguments");
    h_assert(!video_mp4_frame(0,src) && !video_mp4_yuv(0,src) &&
             !video_mp4_close(0) && !video_mp4_abort(0),"null writer");
    let v=video_mp4_open(path,16,16,24,1,1,2,21);
    h_assert(v && video_mp4_frame(v,src) && !video_mp4_close(v),"short close");
    v=video_mp4_open(path,16,16,24,1,1,1,21);
    h_assert(v && video_mp4_frame(v,src) && !video_mp4_yuv(v,src) && !video_mp4_close(v),"overrun");
    v=video_mp4_open(path,16,16,24,1,1,1,21);
    h_assert(v && video_mp4_frame(v,src) && !video_mp4_frame(v,0) && !video_mp4_close(v),
             "failed input after final frame");
    v=video_mp4_open(path,16,16,24,1,1,1,21);
    h_assert(v && !video_mp4_frame(v,0) && !video_mp4_frame(v,src) && !video_mp4_close(v),
             "invalid input poisons writer");
    v=video_mp4_open(path,16,16,24,1,1,1,21);
    h_assert(v && video_mp4_frame(v,src) && !video_mp4_abort(v),"explicit abort");
    v=video_mp4_record(path,16,16,24,1,2,21);
    h_assert(v && !video_mp4_close(v),"empty recording");
    v=video_mp4_record(path,16,16,24,2147483648,2,21);
    h_assert(v && video_mp4_yuv(v,src) && !video_mp4_yuv(v,src) && !video_mp4_close(v),
             "recording duration overflow");
    v=video_mp4_record(path,16,16,24,1,2,21);
    h_assert(v && video_mp4_yuv(v,src) && !video_mp4_abort(v),"discard recording");
    return 1;
}
fn enc_movie_check(path,src,w,h,n) {
    let r=video_open(path);
    h_assert(r && video_decoder_ready(r) && video_codec(r)==VIDEO_AVC &&
             video_width(r)==w && video_height(r)==h && video_frames(r)==n &&
             video_timescale(r)==24000 && video_duration(r)==1001*n,"MP4 track");
    let e=video_h264_open(w,h,24000,1001,17,19);let bytes=w*h*3/2;
    h_assert(e && video_config_size(r)==video_h264_config_size(e) &&
             h_bytes(video_config(r),video_h264_config(e),video_config_size(r)),"configuration");
    let frames=h_take(bytes*n);let i=0;
    while i<n {
        let packet=video_h264_frame(e,enc_movie_pixels(src,w,h,i));
        h_assert(packet && video_h264_size(e)==video_sample_size(r,i) &&
                 h_bytes(video_packet(r,i),packet,video_h264_size(e)),"packet equivalence");
        h_assert(video_is_key(r,i)==(i%17==0) && video_pts(r,i)==1001*i &&
                 video_dts(r,i)==1001*i && video_sample_duration(r,i)==1001,"sample table");
        let p=video_read_yuv(r);h_assert(p,"decode movie");
        bytes_copy(frames+i*bytes,p,bytes);i=i+1;
    }
    h_assert(!video_read_yuv(r),"end of stream");
    i=0;
    while i<n {
        let frame=(i*17+2)%n;
        h_assert(video_seek(r,frame),"seek compressed video");
        let p=video_read_yuv(r);
        h_assert(p && h_bytes(frames+bytes*frame,p,bytes),"seek changed output");
        i=i+1;
    }
    video_h264_close(e);return video_close(r);
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"mp4_encode scratch.mp4");
    enc_movie_budget();
    let path=load64(argv+8);let w=82;let h=46;let n=36;let src=h_take(w*h*4);
    let v=video_mp4_open(path,16,16,24,1,1,1,0);
    bytes_fill(src,128,384);
    h_assert(v && video_mp4_yuv(v,src) && video_mp4_close(v),"YUV input");
    let old=h_read(path);let size=h_file_size;
    enc_movie_fail(path,src);
    let after=h_read(path);h_assert(h_file_size==size && h_bytes(old,after,size),"atomic failure");
    v=video_mp4_record(path,w,h,24000,1001,17,19);h_assert(v,"start recording");
    let t=0;
    while t<n {
        h_assert(video_mp4_frame(v,enc_movie_pixels(src,w,h,t)),"record frame");t=t+1;
    }
    h_assert(video_mp4_close(v),"finish recording");
    old=h_read(path);size=h_file_size;
    h_assert(vid_tag(old+36,"mdat") && vid_tag(old+32+vid_u64(old+40)+4,"moov"),"trailing index");
    enc_movie_check(path,src,w,h,n);
    v=video_mp4_open(path,w,h,24000,1001,17,n,19);h_assert(v,"open movie");
    let i=0;
    while i<n {
        h_assert(video_mp4_frame(v,enc_movie_pixels(src,w,h,i)),"RGBA input");
        bytes_fill(src,0,w*h*4);i=i+1;
    }
    after=h_read(path);h_assert(h_file_size==size && h_bytes(old,after,size),"premature publication");
    h_assert(video_mp4_close(v),"publish movie");
    enc_movie_check(path,src,w,h,n);
    h_print(1,"Native H.264/MP4 streaming, timing, seeking and atomicity passed\n");return 0;
}
