// Native gfx1201 encoder round trips. Compare coded-size YUV so a drift
// hidden in the cropped right/bottom padding fails immediately.
import "../../scripts/lib/host.flex";
import "../../libs/video/mp4_encode.flex";
import "../../libs/video/rdna_encode.flex";

fn re_decode(e,d,packet,t) {
    let n=video_h264_size(e);let key=t%load64(e+24)==0;
    h_assert(packet && n>5 && vid_u32(packet)==n-4 && video_h264_is_key(e)==key &&
             load8(packet+4)==65+36*key && load64(e+32)==t+1,"AVC packet and IDR cadence");
    let p=avc_decode_coded(d,packet,n,0,0,0);h_assert(p,"native decode of RDNA packet");
    let expected=load64(load64(load64(e+8)+3736));
    let bytes=load64(d+48)*load64(d+56)*384;
    h_assert(bytes_common_prefix(p,expected,bytes)==bytes,"filtered RDNA reference drift");
    return p;
}
fn re_decoder(e,w,h) {
    h_assert(e,"encoder open");
    let d=avc_open(video_h264_config(e),video_h264_config_size(e),w,h);
    h_assert(d,"decoder open");return d;
}
fn re_escape() {
    let src=h_take(512);let a=h_take(800);let b=h_take(800);let n=0;
    while n<512 {
        // Cross word boundaries with all four protected bytes, ordinary
        // zero pairs, and consecutive escapes in longer zero runs.
        let value=(n*31+17)&255;
        if n%23<6 {value=0;}
        if n%23==6 {value=n%5;}
        store8(src+n,value);n=n+1;
        let len=avce_nal(a,65,src,n);
        h_assert(vge_nal(b,65,src,n)==len && bytes_common_prefix(a,b,len)==len,"NAL escaping");
    }
    return 0;
}
fn re_reject(dir) {
    h_assert(!video_rdna_encoder_open(dir,0) && !video_rdna_encoder_yuv(0,0) &&
             !video_rdna_encoder_surface(0,0,0) && !video_rdna_encoder_close(0),"null arguments");
    let e=video_h264_open(2,2,24,1,1,21);
    h_assert(e && !video_rdna_encoder_open(dir,e),"closed HSA");
    if !hsa_open() {h_die(hsa_error());}
    h_assert(!video_rdna_encoder_open("",e) &&
             !video_rdna_encoder_open("/no-such-video-encoder-modules",e),"invalid kernel directory");
    let g=video_rdna_encoder_open(dir,e);h_assert(g,"encoder attachment");
    let p=h_take(16);bytes_fill(p,128,16);
    hsa_pending_sync=1;
    let busy=!video_rdna_encoder_open(dir,e) && !video_rdna_encoder_yuv(g,p) &&
             !video_rdna_encoder_surface(g,p,16);
    hsa_pending_sync=0;
    h_assert(busy && !video_rdna_encoder_yuv(g,0) && !video_rdna_encoder_surface(g,0,16) &&
             !video_rdna_encoder_surface(g,p+1,16) && !video_rdna_encoder_surface(g,p,15) &&
             !video_h264_size(e) && !load64(e+32),"no advancement on invalid input or busy queue");
    video_rdna_encoder_close(g);
    h_assert(video_h264_yuv(e,p),"CPU fallback after detach");
    return video_h264_close(e);
}
fn re_pattern(src,w,h,t) {
    let size=w*h;let seed=71+17*t;let i=0;
    while i<size*3/2 {
        let x=i%w;let y=i/w;let z=x+t;
        let v=((z*23+y*19)^(z*y))&255;
        if t==2 || t==3 {v=255*((x+y+t)&1);}
        if t==4 {v=0;}
        if t==5 {v=255;}
        if t>=6 {
            seed=(seed*1664525+1013904223)&4294967295;v=seed>>24;
            if t==7 && x>=16 && x<32 {v=128;}
        }
        store8(src+i,v);i=i+1;
    }
    return src;
}
fn re_sequence(dir,w,h,qp,interval,frames,cpu) {
    let mark=h_mark();let src=h_take(w*h*3/2);
    let e=video_h264_open(w,h,30000,1001,interval,qp);let d=re_decoder(e,w,h);
    let g=video_rdna_encoder_open(dir,e);h_assert(g,"sequence attach");
    let t=0;let pcm=0;
    while t<frames {
        re_pattern(src,w,h,t%10);let packet=0;
        if cpu && (t==1 || t==3) {packet=video_h264_yuv(e,src);}
        else {
            if cpu && t==5 {
                video_rdna_encoder_close(g);g=video_rdna_encoder_open(dir,e);
                h_assert(g,"attach after a P picture");
            }
            packet=video_rdna_encoder_yuv(g,src);
        }
        re_decode(e,d,packet,t);
        let i=load64(d+48)*load64(d+56);let m=load64(d+192);
        while i {pcm=pcm+(load8(m+29)==7);i=i-1;m=m+32;}
        t=t+1;
    }
    if !qp && w*h>=1024 {h_assert(pcm,"low-QP PCM escape");}
    video_rdna_encoder_close(g);avc_close(d);video_h264_close(e);h_reset(mark);
    return 0;
}
fn re_motion(dir) {
    let w=128;let h=96;let src=h_take(w*h*3/2);let n=w*h;
    let e=video_h264_open(w,h,60,1,32,21);let d=re_decoder(e,w,h);
    let g=video_rdna_encoder_open(dir,e);h_assert(g,"motion attach");
    bytes_fill(src,128,n*3/2);
    let p=video_rdna_encoder_yuv(g,src);re_decode(e,d,p,0);
    h_assert(video_h264_size(e)<n/50,"compressed constant IDR");
    p=video_rdna_encoder_yuv(g,src);re_decode(e,d,p,1);
    h_assert(video_h264_size(e)<16,"whole-frame P skip");
    let seed=123;let i=0;
    while i<n {
        seed=(seed*1664525+1013904223)&4294967295;
        store8(src+i,48+((seed>>24)&127));i=i+1;
    }
    p=video_rdna_encoder_yuv(g,src);let ref=re_decode(e,d,p,2);
    let y=2;
    while y<h {
        bytes_copy(src+y*w,ref+(y-2)*w+3,w-3);y=y+1;
    }
    p=video_rdna_encoder_yuv(g,src);ref=re_decode(e,d,p,3);
    let mv=load64(load64(d+200)+384*(2*8+3));
    h_assert(avc_mv_dx(mv)==12 && avc_mv_dy(mv)== -8,"decoded translated P16x16 vector");
    // Generate all sixteen luma phases with the independent CPU decoder.
    // Large, aperiodic detail makes a different vector an expensive fit.
    let scratch=h_take(512);bytes_copy(src,ref,n);i=0;
    while i<16 {
        let dx=(i&3)-2;let dy=(i>>2)-2;
        let x=16*((i&3)+1);y=16*((i>>2)+1);
        let k=0;
        while k<16 {
            let bx=x+4*(k&3);let by=y+4*(k>>2);
            avc_mc_luma_block(scratch,ref,w,h,4*bx+dx,4*by+dy);
            let row=0;
            while row<4 {
                bytes_store32(src+(by+row)*w+bx,bytes_load32(scratch+4*row));row=row+1;
            }
            k=k+1;
        }
        i=i+1;
    }
    p=video_rdna_encoder_yuv(g,src);re_decode(e,d,p,4);
    i=0;
    while i<16 {
        let index=((i>>2)+1)*8+(i&3)+1;mv=load64(load64(d+200)+384*index);
        h_assert(avc_mv_dx(mv)==(i&3)-2 && avc_mv_dy(mv)==(i>>2)-2,"decoded quarter-sample phase");
        i=i+1;
    }
    video_rdna_encoder_close(g);avc_close(d);return video_h264_close(e);
}

fn re_colour(rgba,w,h,t) {
    let y=0;
    while y<h {
        let x=0;
        while x<w {
            let tx=x-3*t;let v=0x203050+0x10101*((x+y)>>2);
            if tx>=0 && tx<42 && y>=6 && y<82 {v=0x22aaff;}
            if x+2*t>56 && x+2*t<116 && y>h/2 {v=0xff4a12;}
            if y>=h-2 || x>=w-2 {v=(0x10101*((x+7*y+t)&255))^0x5a3210;}
            bytes_store32(rgba+4*(w*y+x),v|((x+t)<<24));x=x+1;
        }
        y=y+1;
    }
    return 0;
}
// Mux exactly one packet per call. Leave the cropped reconstruction on
// disk for an optional byte-for-byte comparison with a second decoder.
fn re_movie(dir,path,raw) {
    let w=190;let h=106;let frames=37;let n=w*h;let bytes=n*3/2;
    let a=video_mp4_open(path,w,h,30000,1001,17,frames,21);
    let b=video_h264_open(w,h,30000,1001,17,21);let d=re_decoder(a,w,h);
    let ga=video_rdna_encoder_open(dir,a);let gb=video_rdna_encoder_open(dir,b);
    let texture=hsa_alloc_gpu(n*4);h_assert(ga && gb && texture,"surface encoders");
    let out=h_take(bytes*frames);let rgba=h_take(n*4);let yuv=h_take(bytes);
    let t=0;let size=0;let error=0;
    while t<frames {
        re_colour(rgba,w,h,t);avce_rgba(rgba,w,h,yuv,w,n);
        h_assert(!hsa_upload(texture,rgba,n*4),"surface upload");
        let p=video_rdna_encoder_surface(ga,texture,n*4);
        let q=video_rdna_encoder_yuv(gb,yuv);let len=video_h264_size(a);
        h_assert(p && q && len==video_h264_size(b) &&
                 bytes_common_prefix(p,q,len)==len,"surface and planar packet equality");
        let ref=re_decode(a,d,p,t);let crop=avc_output_into(d,ref,out+t*bytes);
        let i=0;
        while i<bytes {
            let diff=load8(crop+i)-load8(yuv+i);error=error+diff*diff;i=i+1;
        }
        h_assert(video_mp4_sample(load64(a+120),p,len,video_h264_is_key(a)),"mux RDNA sample");
        size=size+len;t=t+1;
    }
    h_assert(size*8<bytes*frames && error<32*bytes*frames,"movie compression and distortion");
    video_rdna_encoder_close(ga);video_rdna_encoder_close(gb);hsa_free(texture);
    avc_close(d);video_h264_close(b);
    h_assert(video_mp4_close(a),"publish RDNA movie");
    return h_save_bytes(raw,out,bytes*frames,420);
}
fn main(argc,argv) {
    h_assert(argc==4,"rdna_encode KERNEL_DIR OUTPUT.mp4 RECONSTRUCTION.yuv");
    let dir=load64(argv+8);re_escape();re_reject(dir);
    re_sequence(dir,2,2,0,1,9,0);re_sequence(dir,2,50,51,7,10,0);
    re_sequence(dir,66,2,18,4,10,0);re_sequence(dir,94,50,21,33,36,1);
    let qp=0;
    while qp<=51 {re_sequence(dir,50,34,qp,7,10,0);qp=qp+1;}
    re_motion(dir);re_movie(dir,load64(argv+16),load64(argv+24));
    h_print(1,"RDNA AVC motion, reconstruction, all QPs, CPU handoff and MP4 checks passed\n");
    return hsa_close();
}
