import "../../scripts/lib/host.flex";
import "../../libs/video.flex";

// Repair the length field so every short prefix exercises the parser.
fn check_packet(codec,w,h,src,packet,out) {
    let cap=video_bound(codec,w,h);
    store8(packet,42);store8(packet+cap,93);store8(out-1,73);store8(out+w*h*4,74);
    h_assert(!video_encode(codec,w,h,src,0,packet,cap-1) && load8(packet)==42,"capacity");
    let n=video_encode(codec,w,h,src,0,packet,cap);
    h_assert(n>4 && n<=cap && load8(packet+cap)==93,"bound");
    let tag=0;if codec==VIDEO_RPZA {tag=0xe1000000;}
    let i=4;
    while i<n {
        vid_put32(packet,tag|i);
        h_assert(!video_decode(codec,w,h,packet,i,0,out),"accepted truncated key");
        i=i+1;
    }
    vid_put32(packet,tag|n);
    h_assert(video_decode(codec,w,h,packet,n,0,out),"key");
    h_assert(load8(out-1)==73 && load8(out+w*h*4)==74,"output guard");
    return n;
}
fn check_movie(path,src) {
    let v=video_mov_open(path,VIDEO_QTRLE,1,1,24,1,48,2);
    h_assert(v && video_mov_frame(v,src) && video_mov_frame(v,src) && video_mov_close(v),"publish");
    v=video_mov_open(path,VIDEO_RPZA,4,4,24,1,48,2);
    h_assert(v && video_mov_frame(v,src) && !video_mov_close(v),"partial close");
    v=video_mov_open(path,VIDEO_RPZA,4,4,24,1,48,1);
    h_assert(v && video_mov_frame(v,src),"abort setup");video_mov_abort(v);
    let r=video_read_open(path);
    h_assert(r && video_width(r)==1 && video_height(r)==1 && video_frames(r)==2 &&
             video_codec(r)==VIDEO_QTRLE,"original movie");
    h_assert(video_read_frame(r) && video_read_frame(r) && !video_read_frame(r),"sample count");
    return video_read_close(r);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let src=h_take(4096);let p=h_take(4096);let dst=h_take(4096)+8;let prev=h_take(4096);
    h_assert(!video_bound(0,1,1) && !video_bound(VIDEO_QTRLE,0,1) &&
             !video_bound(VIDEO_RPZA,4096,2160),"dimensions");
    let i=0;
    while i<128 {bytes_store32(src+i*4,i);i=i+1;}
    check_packet(VIDEO_QTRLE,600,1,src,p,dst);
    h_assert(bytes_common_prefix(src,dst,2400)==2400,"literal and repeated pixels");
    bytes_copy(prev,src,2400);
    h_assert(video_encode(VIDEO_QTRLE,600,1,src,prev,p,4096)==7,"unchanged");
    h_assert(!video_decode(VIDEO_QTRLE,600,1,p,7,0,dst),"missing reference");
    store8(src+2399,37);
    let n=video_encode(VIDEO_QTRLE,600,1,src,prev,p,4096);
    h_assert(n<40 && video_decode(VIDEO_QTRLE,600,1,p,n,prev,dst) &&
             bytes_common_prefix(src,dst,2400)==2400,"extended skip");
    vid_put16(p+6,1);
    h_assert(!video_decode(VIDEO_QTRLE,600,1,p,n,prev,dst),"bad line span");
    bytes_store32(src,0xff0000ff);bytes_store32(src+4,0xff00ff00);
    bytes_store32(src+8,0xffff0000);
    h_assert(check_packet(VIDEO_RPZA,4,4,src,p,dst)==36,"raw block");
    vid_put32(p,0xe100000c);vid_put32(p+4,0x7fff8000);vid_put32(p+8,0x1b1b1b1b);
    h_assert(video_decode(VIDEO_RPZA,4,4,p,12,0,dst),"palette");
    h_assert(load8(dst)==0 && load8(dst+4)==82 && load8(dst+8)==165 &&
             load8(dst+12)==255 && load8(dst+3)==255,"selector order");
    vid_put32(p,0xe100000b);
    h_assert(!video_decode(VIDEO_RPZA,4,4,p,11,0,dst),"short palette");
    vid_put32(p,0xe1000005);store8(p+4,128);
    h_assert(!video_decode(VIDEO_RPZA,4,4,p,5,0,dst),"skip without reference");
    store8(p+4,129);h_assert(!video_decode(VIDEO_RPZA,4,4,p,5,prev,dst),"excess blocks");
    store8(p+4,224);h_assert(!video_decode(VIDEO_RPZA,4,4,p,5,prev,dst),"bad opcode");
    let flat=h_take(2112);
    h_assert(check_packet(VIDEO_RPZA,132,4,flat,p,dst)==10 && load8(p+4)==191,"solid run");
    h_assert(video_encode(VIDEO_RPZA,132,4,flat,flat,p,4096)==6 && load8(p+4)==159,"skip run");
    check_movie(load64(argv+8),src);return 0;
}
