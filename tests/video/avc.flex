// Decode-order regression vectors. Five solid 16x16 YUV frames, compressed
// with x264 High, bframes=3, b-adapt=0, scenecut=0, qp=23. Omit the SEI.
// The B reference is returned before the two disposable B pictures.
import "../../scripts/lib/host.flex";
import "../../libs/video/avc.flex";
import "../../libs/video/mp4.flex";

// Dense High Profile residuals can exceed a signed 16-bit intermediate.
// Each mask bit selects +1 or -1 in raster order. With flat weights,
// the two test pixels have unrounded residuals of -36638 and +36507.
fn avct_wide_residual(mask,qp,index,sum,expected) {
    let block=h_take(512);let weights=bytes_fill(h_take(64),16,64);
    let pixels=bytes_fill(h_take(64),128,64);let i=0;
    while i<64 {
        store64(block+8*i,2*((mask>>i)&1)-1);i=i+1;
    }
    av8_add(pixels,8,block,qp,weights);
    h_assert(load64(block+8*index)==sum,"8x8 transform precision");
    h_assert(load8(pixels+index)==expected,"8x8 clipping after rounding");
    return 1;
}

fn avct_frame(b,packet,n,i) {
    let yuv=avc_decode(b,packet,n);h_assert(yuv,"AVC picture");
    let j=0;
    while j<384 {
        let v=40+i*20;
        if j>=320 {v=210-i*15;}
        else if j>=256 {v=50+i*10;}
        h_assert(load8(yuv+j)==v,"AVC decode-order sample");j=j+1;
    }
    return 1;
}
fn avct_clip(cfg,idr,p,br,b1,b2) {
    let b=avc_open(h_unhex(cfg),43,16,16);h_assert(b,"High avcC");
    let a=h_unhex(idr);let n=vid_u32(a)+4;
    let next=h_unhex(p);let size=vid_u32(next)+4;
    h_assert(!avc_decode(b,next,size),"P without reference");
    let i=5;
    while i<n {
        vid_put32(a,i-4);h_assert(!avc_decode(b,a,i),"truncated IDR");
        i=i+1;
    }
    vid_put32(a,n-4);avct_frame(b,a,n,0);
    h_assert(!avc_decode(b,next,size-1),"truncated packet");
    vid_put32(next,size-7);h_assert(!avc_decode(b,next,size-3),"truncated P");
    vid_put32(next,size-4);avct_frame(b,next,size,4);
    let mid=h_unhex(br);avct_frame(b,mid,vid_u32(mid)+4,2);
    let first=h_unhex(b1);avct_frame(b,first,vid_u32(first)+4,1);
    let last=h_unhex(b2);avct_frame(b,last,vid_u32(last)+4,3);
    avct_frame(b,a,n,0);
    return avc_close(b);
}
// Optional interoperability mode. Bypass presentation buffering so the
// caller can compare each native result to the corresponding packet PTS.
fn avct_movie(path) {
    let r=video_read_open(path);
    h_assert(r && video_codec(r)==VIDEO_AVC,"AVC track");
    let w=video_width(r);let h=video_height(r);let bytes=w*h*3/2;
    let b=avc_open(video_config(r),video_config_size(r),w,h);h_assert(b,"avcC");
    let i=0;
    while i<video_frames(r) {
        let yuv=avc_decode(b,video_packet(r,i),video_sample_size(r,i));
        h_assert(yuv,"AVC packet");h_assert(h_write(1,yuv,bytes)==bytes,"AVC YUV");
        i=i+1;
    }
    avc_close(b);syscall(3,load64(r+8),0,0,0,0,0);
    return vid_drop_index(r);
}
fn main(argc,argv) {
    if argc==2 {return avct_movie(load64(argv+8));}
    avct_wide_residual(0xb98c021c30c00841,48,0,-36638,0);
    avct_wide_residual(0x5c970821a830cf37,49,59,36507,255);
    avct_clip("0164000affe100166764000aacd95e84000003000400000300c03c48965801000668ebe3cb22c0fdf8f800",
        "0000001265888400fffe841fc0a61506479892870ddf",
        "00000011419a246c7ffca26de0a4e781e20bf189f0",
        "00000007419e4278afe081","00000008019e617449ffe280","00000008019e636a49ffe281");
    avct_clip("0164000affe100166764000aacd95e84000003000400000300c03c48965801000668cbe3cb22c0fdf8f800",
        "0000001465888400fc46280008c8c700010d98e00021c980",
        "00000012419a246c7c6e28001b8e000206b1c0004043",
        "00000006419e42785d40","00000006019e617413a8","00000006019e636a13a8");
    return 0;
}
