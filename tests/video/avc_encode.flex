// No external decoder, file or fixture is needed. Compare the entire
// filtered, padded reference per picture to an independent AVC decode.
import "../../scripts/lib/host.flex";
import "../../libs/video/avc_encode.flex";

fn enc_reject() {
    h_assert(!video_h264_open(1,2,24,1,1,21) && !video_h264_open(16,3,24,1,1,21) &&
             !video_h264_open(2,0,24,1,1,21) && !video_h264_open(4098,4096,24,1,1,21) &&
             !video_h264_open(16386,16,24,1,1,21) &&
             !video_h264_open(4096,4096,1000,1,1,21),"dimensions and level");
    h_assert(!video_h264_open(2,2,0,1,1,21) && !video_h264_open(2,2,24,0,1,21) &&
             !video_h264_open(2,2,2147483648,1,1,21) && !video_h264_open(2,2,24,4294967296,1,21) &&
             !video_h264_open(2,2,24,1,0,21) && !video_h264_open(2,2,24,1,1000001,21) &&
             !video_h264_open(2,2,24,1,1,-1) && !video_h264_open(2,2,24,1,1,52),"rates and QP");
    h_assert(!video_h264_config(0) && !video_h264_config_size(0) &&
             !video_h264_frame(0,0) && !video_h264_yuv(0,0) &&
             !video_h264_size(0) && !video_h264_is_key(0) && !video_h264_close(0),"null encoder");
    let e=video_h264_open(2,2,1,4294967295,1,0);
    h_assert(e && !video_h264_is_key(e) && !video_h264_size(e),"initial packet");
    let p=h_zero(h_take(16),16);
    h_assert(video_h264_frame(e,p) && !video_h264_yuv(e,0) && !video_h264_frame(e,p) &&
             !video_h264_is_key(e) && !video_h264_size(e),"sticky frame failure");
    return video_h264_close(e);
}
fn enc_colors() {
    let e=video_h264_open(6,2,24,1,48,21);h_assert(e,"tiny cropped encoder");
    let b=load64(e+8);let rgba=h_take(48);let i=0;
    while i<12 {
        let c=255<<(((i%6)/2)*8);
        bytes_store32(rgba+4*i,c|(i<<24));i=i+1;
    }
    avce_input(b,rgba,0);
    let p=load64(b+184);let luma=h_unhex("3fad20");
    let u=h_unhex("662af0");let v=h_unhex("f01a76");i=0;
    while i<256 {
        let x=vid_min((i%16)/2,2);
        h_assert(load8(p+i)==load8(luma+x),"red green blue limited luma");
        i=i+1;
    }
    i=0;
    while i<64 {
        let x=vid_min(i%8,2);
        h_assert(load8(p+256+i)==load8(u+x) && load8(p+320+i)==load8(v+x),
                 "BT.709 chroma and extension");
        i=i+1;
    }
    let yuv=h_unhex("101112131415161718191a1b1c1d1e1f2021");
    avce_input(b,yuv,1);
    h_assert(load8(p+255)==27 && load8(p+256)==28 && load8(p+319)==30 &&
             load8(p+320)==31 && load8(p+383)==33,"packed YUV and padded edges");
    return video_h264_close(e);
}
fn enc_pattern(buf,w,h,t) {
    let i=0;let seed=71+17*t;
    while i<w*h {
        let x=i%w;let y=i/w;let z=x+t;
        if y>h/2 {z=x+3*t;}
        let v=((z*23+y*19)^(z*y))&255;
        if t==4 || t==5 {v=255*((x+y+t)&1);}
        if t==6 {v=0;}
        if t==7 {v=255;}
        if t==8 || t==9 {
            seed=(seed*1664525+1013904223)&4294967295;v=seed>>24;
        }
        store8(buf+i,v);
        if !(i&3) {
            store8(buf+w*h+i/4,((v+23)*5)&255);
            store8(buf+w*h*5/4+i/4,255-v);
        }
        i=i+1;
    }
    return buf;
}
fn enc_sequence(w,h,qp,interval,frames) {
    let mark=h_mark();let src=h_take(w*h*3/2);
    let e=video_h264_open(w,h,30000,1001,interval,qp);h_assert(e,"encoder open");
    let c=video_h264_config(e);let len=video_h264_config_size(e);
    let b=avc_open(c,len,w,h);let recon=load64(e+8);
    h_assert(b && load8(c+1)==66 && load8(c+2)==192 &&
             !avc_full_range(b) && avc_matrix(b)==1 && load64(b+3712)==1,"SPS and PPS");
    let padded=load64(b+48)*load64(b+56)*384;let t=0;
    while t<frames {
        enc_pattern(src,w,h,t);
        let packet=video_h264_yuv(e,src);let bytes=video_h264_size(e);
        h_assert(packet && video_h264_is_key(e)==(t%interval==0) &&
                 (load8(packet+4)&31)==1+4*video_h264_is_key(e) &&
                 vid_u32(packet)==bytes-4,"packet, IDR and length");
        let p=avc_decode_coded(b,packet,bytes,0,0,0);
        h_assert(p,"decode encoded packet");
        let expected=load64(load64(recon+3736));
        h_assert(bytes_common_prefix(p,expected,padded)==padded,"encoder reference drift");
        t=t+1;
    }
    avc_close(b);video_h264_close(e);h_reset(mark);return 1;
}
fn enc_static() {
    let e=video_h264_open(320,176,24,1,24,21);let bytes=320*176*3/2;
    let src=h_take(bytes);bytes_fill(src,128,bytes);
    h_assert(video_h264_yuv(e,src) && video_h264_size(e)<bytes/50,"intra compression");
    let i=1;
    while i<24 {
        h_assert(video_h264_yuv(e,src) && video_h264_size(e)<16 && !video_h264_is_key(e),
                 "P-skip run across whole picture");i=i+1;
    }
    h_assert(video_h264_yuv(e,src) && video_h264_is_key(e),"IDR after frame_num wrap");
    return video_h264_close(e);
}
// A row boundary may split a skip run or change the alignment of a PCM
// block. The scheduling decision must never be visible in the access unit.
fn enc_parallel(qp) {
    let w=194;let h=126;let src=h_take(w*h*3/2);
    let serial=video_h264_open(w,h,24,1,7,qp);
    let parallel=video_h264_open(w,h,24,1,7,qp);
    h_assert(serial && parallel && !video_h264_set_threads(0,0) &&
             !video_h264_set_threads(serial,-1) && !video_h264_set_threads(serial,13) &&
             video_h264_set_threads(serial,1),"thread limit");
    let i=0;
    while i<13 {
        enc_pattern(src,w,h,i);
        if i>=10 {bytes_fill(src,128,w*h*3/2);}
        if i==3 {h_assert(video_h264_set_threads(parallel,2),"two workers");}
        if i==8 {h_assert(video_h264_set_threads(parallel,0),"automatic workers");}
        let a=video_h264_yuv(serial,src);let b=video_h264_yuv(parallel,src);
        let n=video_h264_size(serial);
        h_assert(a && b && n==video_h264_size(parallel) && h_bytes(a,b,n),"thread-dependent output");
        i=i+1;
    }
    video_h264_close(serial);return video_h264_close(parallel);
}
fn main() {
    enc_reject();enc_colors();enc_static();
    enc_parallel(0);enc_parallel(20);
    enc_sequence(2,2,0,1,8);enc_sequence(66,2,7,5,16);enc_sequence(2,48,20,7,15);
    enc_sequence(94,50,21,33,70);
    let qp=0;while qp<=51 {enc_sequence(50,34,qp,13,16);qp=qp+1;}
    h_print(1,"Native AVC reference, colour, skip and QP checks passed\n");return 0;
}
