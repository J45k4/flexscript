// Native Main 10 packet and reconstruction tests. With arguments, read
// yuv420p10le frames from stdin, save Annex B and write decoded planes
// to stdout for an independent comparison with FFmpeg.
import "../../scripts/lib/host.flex";
import "../../libs/video/hevc_encode.flex";

fn enc10_decoder(e,w,h) {
    let cfg=video_hevc_config(e);let len=video_hevc_config_size(e);
    let b=hevc_open(cfg,len,w,h);
    h_assert(b && load8(cfg+1)==2 && vid_u32(cfg+2)==0x20000000 &&
             vid_u16(cfg+6)==0x9000 && vid_u32(cfg+8)==0 &&
             load8(cfg+16)==253 && vid_u16(cfg+17)==0xfafa &&
             load8(cfg+21)==0x4f && load8(cfg+22)==3,"Main 10 hvcC fields");
    h_assert(hevc_depth(b)==10 && !hevc_full_range(b) && hevc_matrix(b)==9 &&
             !hevc_max_reorder(b) && hevc_width(b)==((w+7)&-8) &&
             hevc_height(b)==((h+7)&-8),"Main 10 SPS, crop and matrix");
    return b;
}
fn enc10_picture(e,b,src,poc) {
    let packet=video_hevc10_yuv(e,src);let bytes=video_hevc_size(e);
    h_assert(packet && bytes>6 && video_hevc_is_key(e)==!poc,"Main 10 packet");
    let p=packet;
    if !poc {
        let n=vid_u32(p);
        h_assert(n>=35 && n+10<bytes && vid_u16(p+4)==0x4e01,"HDR10 prefix SEI");
        p=p+4+n;
    }
    h_assert(p+4+vid_u32(p)==packet+bytes && vid_u16(p+4)==(((1+19*(!poc))<<9)|1),
             "Main 10 slice type and length");
    let coded=hevc_decode_coded(b,packet,bytes,0,0,0);
    h_assert(coded && hevc_poc(b)==poc && hevc_slice_type(b)==1+(!poc) &&
             load64(b+584)==load64(e+16),"Main 10 native decode, POC and QP");
    let recon=load64(e+8);let ref=load64(load64(recon+496));let area=load64(b+528);
    h_assert(bytes_common_prefix(coded,ref,4*area)==4*area,"Main 10 reference and motion");
    h_assert(bytes_common_prefix(load64(b+504),load64(recon+504),area/2)==area/2,
             "Main 10 block metadata");
    return packet;
}
// Preserve the original Main encoder's length-prefixed output. These
// samples came from the original 8-bit driver, one IDR followed by a P.
fn enc10_main_regression() {
    let e=video_hevc_open(8,8,24000,1001,5,23);let src=h_take(97);let i=0;
    while i<96 {store8(src+i,17+3*(i%8)+4*(i/8));i=i+1;}
    store8(src+96,load8(src));
    let idr=h_unhex("000000142801acf0c9a7d45d2997a74e60794c8bf64d5cf0");
    let pred=h_unhex("0000001a0201d00d3c46975819e241a1eb939593ffffffeb14beb816edd0");
    let p=video_hevc_yuv(e,src);
    h_assert(p && video_hevc_size(e)==24 && h_bytes(p,idr,24),"Main 8-bit IDR regression");
    p=video_hevc_yuv(e,src+1);
    h_assert(p && video_hevc_size(e)==30 && h_bytes(p,pred,30),"Main 8-bit P regression");
    return video_hevc_close(e);
}
fn enc10_headers() {
    let scratch=h_take(416);let out=scratch+32;let tmp=scratch+288;
    let len=hevce_config_depth(scratch,out,tmp,386,226,24000,1001,90,10);
    h_assert(len>23 && load8(out+12)==90,"Main 10 initial level");
    // Export can raise the level after checking the actual packet sizes.
    h_assert(hevce_config_depth(scratch,out,tmp,386,226,24000,1001,186,10)==len &&
             load8(out+12)==186 && load8(out+1)==2 && vid_u16(out+17)==0xfafa,
             "Main 10 regenerated hvcC size and level");
    let b=hevc_open(out,len,386,226);
    h_assert(b && hevc_depth(b)==10 && hevc_matrix(b)==9 && load64(b+400),
             "Main 10 regenerated parameter sets");
    hevc_close(b);
    bytes_fill(out,92,64);
    h_assert(!hevce_hdr10_sei(out+1,35,tmp) && load8(out)==92 && load8(out+36)==92 &&
             hevce_hdr10_sei(out+1,36,tmp)==36 && load8(out+37)==92,"bounded HDR10 prefix SEI");
    h_assert(hevce_pad_depth(out,8,8,111,64,10)==8 && !hevce_pad_depth(out,8,8,116,64,10) &&
             hevce_pad_depth(out,8,11,116,64,10)==11,"Main 10 CABAC bin limit");
    return 0;
}
fn enc10_reject() {
    h_assert(!video_hevc10_open(0,8,24,1,1,22) && !video_hevc10_open(8,3,24,1,1,22) &&
             !video_hevc10_open(4098,4096,24,1,1,22) && !video_hevc10_open(8,8,0,1,1,22) &&
             !video_hevc10_open(8,8,24,0,1,22) && !video_hevc10_open(8,8,24,1,0,22) &&
             !video_hevc10_open(8,8,24,1,1,-1) && !video_hevc10_open(8,8,24,1,1,52) &&
             !video_hevc10_yuv(0,0),"Main 10 open and null handle");
    let src=h_zero(h_take(48),48);
    let e=video_hevc10_open(6,2,24,1,1,20);
    h_assert(e && !video_hevc_size(e) && !video_hevc_write_annexb(e,1) &&
             !video_hevc_set_threads(e,-1) && !video_hevc_set_threads(e,13),
             "Main 10 empty packet and thread limits");
    let p=video_hevc10_yuv(e,src);let bytes=video_hevc_size(e);
    h_assert(p && !video_hevc_qp(e,52) && !video_hevc_qp(e,-1) && load64(e+16)==20 &&
             video_hevc_qp(e,51) && bytes==video_hevc_size(e) && video_hevc_is_key(e) &&
             !video_hevc_write_annexb(e,-1),"Main 10 QP update and borrowed packet");
    hevc_put16(src+34,1024); // last sample, including the scalar tail of Cr
    h_assert(!video_hevc10_yuv(e,src) && !video_hevc_is_key(e) && !video_hevc_size(e),
             "Main 10 out-of-range word");
    hevc_put16(src+34,0);
    h_assert(!video_hevc10_yuv(e,src) && !video_hevc_qp(e,10) && !video_hevc_set_threads(e,1),
             "Main 10 sticky error");
    video_hevc_close(e);
    e=video_hevc10_open(6,2,24,1,1,20);hevc_put16(src+6,0x8000);
    h_assert(!video_hevc10_yuv(e,src),"Main 10 packed lane overflow");
    video_hevc_close(e);hevc_put16(src+6,0);
    e=video_hevc10_open(6,2,24,1,1,20);
    h_assert(!video_hevc10_yuv(e,0),"Main 10 null input");video_hevc_close(e);
    e=video_hevc10_open(6,2,24,1,1,20);
    h_assert(!video_hevc_yuv(e,src),"reject 8-bit YUV on Main 10");video_hevc_close(e);
    e=video_hevc10_open(6,2,24,1,1,20);
    h_assert(!video_hevc_frame(e,src),"reject RGBA8 on Main 10");video_hevc_close(e);
    e=video_hevc_open(6,2,24,1,1,20);
    h_assert(!video_hevc10_yuv(e,src),"reject 10-bit YUV on Main");return video_hevc_close(e);
}
fn enc10_precision() {
    let w=34;let h=18;let samples=w*h;let src=h_take(3*samples);
    let e=video_hevc10_open(w,h,24000,1001,4,0);let b=enc10_decoder(e,w,h);
    let i=0;
    while i<8 {
        // All four values in each plane would collapse to the same
        // 8-bit code if the input were right-shifted by two.
        let j=0;
        while j<3*samples {
            let v=512+(i&3);
            if j>=2*samples {v=500+((i+1)&3);}
            if j>=5*samples/2 {v=707-(i&3);}
            hevc_put16(src+j,v);j=j+2;
        }
        enc10_picture(e,b,src,i%4);
        h_assert(h_bytes(src,hevc_output(b),3*samples),"Main 10 one-code luma and chroma changes");
        i=i+1;
    }
    hevc_close(b);return video_hevc_close(e);
}
fn enc10_scores() {
    let a=h_zero(h_take(2048),2048);let b=h_take(2048);let i=0;
    while i<2048 {hevc_put16(b+i,1023);i=i+2;}
    let n=4;
    while n<=32 {
        h_assert(hevce_sad(a,b,64,n)==n*n*1023 && hevce_sad(b,a,64,n)==n*n*1023 &&
                 hevce_squared_error(a,b,64,n)==n*n*1023*1023 && !hevce_sad(b,b,64,n),
                 "Main 10 full-scale packed SAD and squared error");
        n=n*2;
    }
    return 0;
}
fn enc10_wavefront() {
    let w=386;let h=226;let bytes=3*w*h;let src=h_take(bytes);
    let e=video_hevc10_open(w,h,24000,1001,4,20);let b=enc10_decoder(e,w,h);
    let serial=video_hevc10_open(w,h,24000,1001,4,20);
    h_assert(load64(b+400) && video_hevc_set_threads(serial,1) && video_hevc_set_threads(e,2),
             "Main 10 WPP setup");
    let cfg=video_hevc_config(e);let len=video_hevc_config_size(e);
    let copy=bytes_copy(h_take(len),cfg,len);
    let i=0;let seed=123;
    while i<6 {
        let j=0;
        while j<bytes {
            seed=(seed*1664525+1013904223)&4294967295;
            let v=64+((j/(2*w)+3*(j/2%w)+5*i)%877);
            if i==3 {v=seed>>22;}
            hevc_put16(src+j,v);j=j+2;
        }
        if i==2 {h_assert(video_hevc_set_threads(e,12),"Main 10 WPP ceiling");}
        if i==4 {h_assert(video_hevc_set_threads(e,0),"Main 10 WPP automatic");}
        let qp=(17*i)%52;
        h_assert(video_hevc_qp(e,qp) && video_hevc_qp(serial,qp),"Main 10 variable QP");
        let p=enc10_picture(e,b,src,i%4);let q=video_hevc10_yuv(serial,src);
        h_assert(q && video_hevc_size(e)==video_hevc_size(serial) &&
                 h_bytes(p,q,video_hevc_size(e)),"Main 10 WPP scheduling drift");
        h_assert(video_hevc_config(e)==cfg && video_hevc_config_size(e)==len &&
                 h_bytes(cfg,copy,len),"Main 10 stable configuration");
        i=i+1;
    }
    video_hevc_close(serial);hevc_close(b);return video_hevc_close(e);
}
fn enc10_stream(argv) {
    let w=h_number(load64(argv+8));let h=h_number(load64(argv+16));
    let vary=h_equal(load64(argv+24),"vary");let qp=0;
    if !vary {qp=h_number(load64(argv+24));}
    let interval=h_number(load64(argv+32));let count=h_number(load64(argv+40));
    let e=video_hevc10_open(w,h,24000,1001,interval,qp);let b=enc10_decoder(e,w,h);
    let bytes=3*w*h;let src=h_take(bytes);
    let fd=syscall(2,load64(argv+48),0x80241,420,0,0,0);h_assert(fd>=0,"Main 10 stream open");
    let i=0;
    while i<count {
        let j=0;
        while j<bytes {
            let got=syscall(0,0,src+j,bytes-j,0,0,0);
            if got!=-4 {h_assert(got>0,"truncated Main 10 input");j=j+got;}
        }
        if vary {h_assert(video_hevc_qp(e,(13+17*i)%52),"Main 10 per-frame QP");}
        let p=enc10_picture(e,b,src,i%interval);let first=vid_u32(p);
        h_assert(video_hevc_write_annexb(e,fd) && first==vid_u32(p),"Main 10 Annex B");
        h_assert(file_atomic_write(1,hevc_output(b),bytes),"Main 10 native output");
        i=i+1;
    }
    h_close(fd);hevc_close(b);return video_hevc_close(e);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc==1 {
        enc10_main_regression();enc10_headers();
        enc10_reject();enc10_scores();enc10_precision();enc10_wavefront();
        h_print(1,"Native HEVC Main 10 precision, packet, reference and WPP checks passed\n");
        return 0;
    }
    h_assert(argc==7,"hevc10 width height qp interval count out.hevc");
    return enc10_stream(argv);
}
