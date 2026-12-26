// Feed tightly packed planar or RGBA pictures on stdin. The output file
// contains the av1C followed by the unmodified samples, each prefixed by
// its length. Stdout carries the local reconstruction for interop tests.
import "../../scripts/lib/host.flex";
import "../../libs/video/av1_encode.flex";
import "../../libs/video/av1_decode.flex";

fn av1test_source(p,n) {
    let i=0;
    while i<n {
        let got=syscall(0,0,p+i,n-i,0,0,0);
        if got!=-4 {h_assert(got>0,"truncated AV1 encoder input");i=i+got;}
    }
    return 1;
}
fn av1test_record(fd,buf,p,n) {
    vid_put32(buf,n);return h_write(fd,buf,4)==4 && h_write(fd,p,n)==n;
}
fn av1test_pack(e,out,w,h) {
    let reference=load64(e+144);let plane=0;let start=out;
    while plane<3 {
        let stride=load64(e+24)>>(plane!=0);let y=0;
        let size=w>>(plane!=0);
        while y<(h>>(plane!=0)) {
            bytes_copy(out,reference+av1e_offset(e,plane,0,y),size);
            out=out+size;y=y+1;
        }
        plane=plane+1;
    }
    return out-start;
}
fn av1test_stream(argv) {
    let w=h_number(load64(argv+8));let h=h_number(load64(argv+16));
    let vary=h_equal(load64(argv+24),"vary");let qp=26;
    if !vary {qp=h_number(load64(argv+24));}
    let interval=h_number(load64(argv+32));let count=h_number(load64(argv+40));
    let rgba=h_number(load64(argv+48));let path=load64(argv+56);
    let e=video_av1_open(w,h,24000,1001,interval,qp);h_assert(e,"AV1 open");
    let bytes=w*h*3/2;if rgba {bytes=4*w*h;}
    let src=h_take(bytes);let buf=h_take(4);
    let fd=syscall(2,path,0x80241,420,0,0,0);h_assert(fd>=0,"AV1 test output file");
    h_assert(av1test_record(fd,buf,video_av1_config(e),video_av1_config_size(e)),"AV1 config");
    let i=0;
    while i<count {
        av1test_source(src,bytes);
        if vary {h_assert(video_av1_qp(e,(17*i)%52),"AV1 per-picture quantizer");}
        let p=0;
        if rgba {p=video_av1_frame(e,src);}else {p=video_av1_yuv(e,src);}
        let n=video_av1_size(e);
        h_assert(p && n && video_av1_is_key(e)==!(i%interval),"AV1 packet cadence");
        h_assert(av1test_record(fd,buf,p,n) && h_write(1,src,av1test_pack(e,src,w,h))==w*h*3/2,"AV1 output");
        i=i+1;
    }
    h_close(fd);return video_av1_close(e);
}
fn av1test_reject() {
    h_assert(!video_av1_open(0,8,1,1,1,1) && !video_av1_open(8,0,1,1,1,1) &&
             !video_av1_open(7,8,1,1,1,1) && !video_av1_open(8,3,1,1,1,1) &&
             !video_av1_open(16386,8,1,1,1,1) && !video_av1_open(8,16386,1,1,1,1) &&
             !video_av1_open(4098,4096,1,1,1,1),"AV1 invalid dimensions");
    h_assert(!video_av1_open(8,8,0,1,1,1) && !video_av1_open(8,8,1,0,1,1) &&
             !video_av1_open(8,8,2147483648,1,1,1) && !video_av1_open(8,8,1,4294967296,1,1) &&
             !video_av1_open(8,8,1,1,0,1) && !video_av1_open(8,8,1,1,1000001,1) &&
             !video_av1_open(8,8,1,1,1,-1) && !video_av1_open(8,8,1,1,1,52),"AV1 invalid settings");
    h_assert(!video_av1_config(0) && !video_av1_config_size(0) && !video_av1_frame(0,0) &&
             !video_av1_yuv(0,0) && !video_av1_qp(0,0) && !video_av1_size(0) &&
             !video_av1_is_key(0) && !video_av1_close(0),"AV1 null handle");
    let e=video_av1_open(2,2,2147483647,4294967295,1000000,0);
    h_assert(e && !video_av1_size(e) && !video_av1_is_key(e),"AV1 initial packet");
    let src=h_zero(h_take(16),16);let p=video_av1_frame(e,src);
    let n=video_av1_size(e);let copy=h_slice(p,n);
    h_assert(p && n && video_av1_is_key(e) && !video_av1_qp(e,52) &&
             !video_av1_qp(e,-1) && !load64(e+80) && video_av1_qp(e,51) &&
             video_av1_size(e)==n && h_bytes(p,copy,n),"AV1 borrowed packet across QP changes");
    h_assert(!video_av1_yuv(e,0) && !video_av1_size(e) && !video_av1_is_key(e) &&
             !video_av1_frame(e,src) && !video_av1_qp(e,26),"AV1 sticky input failure");
    video_av1_close(e);
    e=video_av1_open(8,8,24,1,1,26);h_assert(e,"AV1 bounded writer open");
    store64(e+168,load64(e+160)+6);
    h_assert(!video_av1_yuv(e,h_zero(h_take(96),96)) && !video_av1_size(e) &&
             !video_av1_is_key(e),"AV1 exhausted tile buffer");
    return video_av1_close(e);
}
// Exercise each quantizer context, adaptive and non-adaptive bits, carry
// propagation, guard bytes, and exact termination with the range reader.
fn av1test_entropy() {
    let c=h_take(64);let p=h_take(65540)+2;let d=h_zero(h_take(AV1D_STATE_BYTES),AV1D_STATE_BYTES);
    let a=h_take(AV1T_CDF_BYTES);let b=av1d_cdf(d);let q=0;
    while q<160 {
        av1t_cdfs(a,q);av1t_cdfs(b,q);
        av1e_start(c,p,p+65536);
        let seed=119;let i=0;
        while i<4096 {
            seed=(seed*1664525+1013904223)&4294967295;
            av1e_symbol(c,a+AV1T_COEFF_BASE,4,seed>>30);
            av1e_symbol(c,a+AV1T_INTRA_FRAME_Y_MODE,13,seed%13);
            av1e_symbol(c,a+AV1T_SKIP,2,seed&1);
            av1e_binary(c,35+(seed%32700),(seed>>5)&1);
            av1e_literal(c,seed,7);i=i+1;
        }
        let n=av1e_finish(c);h_assert(n && av1d_range_init(d,p,n),"AV1 range start");
        seed=119;i=0;
        while i<4096 {
            seed=(seed*1664525+1013904223)&4294967295;
            h_assert(av1d_symbol(d,AV1T_COEFF_BASE,4)==seed>>30 &&
                     av1d_symbol(d,AV1T_INTRA_FRAME_Y_MODE,13)==seed%13 &&
                     av1d_symbol(d,AV1T_SKIP,2)==(seed&1) &&
                     av1d_bool(d,35+(seed%32700))==((seed>>5)&1) &&
                     av1d_literal(d,7)==(seed&127),"AV1 arithmetic symbol mismatch");
            i=i+1;
        }
        h_assert(av1d_range_end(d) && h_bytes(a,b,AV1T_MODEL_BYTES),"AV1 CDF adaptation and trailing bits");
        q=q+41;
    }
    bytes_fill(p-1,177,6);av1e_start(c,p,p+3);
    h_assert(av1e_digit(c,7) && av1e_digit(c,255) && av1e_digit(c,514) &&
             h_bytes(p,h_unhex("080102"),3) && !av1e_finish(c) &&
             load8(p-1)==177 && load8(p+3)==177,"AV1 two-unit carry, bounded finish");
    av1e_start(c,p,p+3);
    h_assert(!av1e_digit(c,256) && !av1e_finish(c) && load8(p-1)==177,"AV1 carry before first byte");
    return 1;
}
fn av1test_colors() {
    let e=video_av1_open(6,2,24,1,24,0);h_assert(e,"AV1 colour open");
    let rgba=h_take(48);let i=0;
    while i<12 {
        bytes_store32(rgba+4*i,(255<<(((i%6)/2)*8))|(i<<24));i=i+1;
    }
    let out=h_take(18);let yuv=h_unhex("3f3fadad20203f3fadad2020662af0f01a76");
    h_assert(video_av1_frame(e,rgba) && av1test_pack(e,out,6,2)==18 &&
             h_bytes(out,yuv,18),"AV1 BT.709 primary colours");
    h_assert(video_av1_yuv(e,yuv) && av1test_pack(e,out,6,2)==18 &&
             h_bytes(out,yuv,18),"AV1 planar primary colours");
    return video_av1_close(e);
}
fn av1test_texture(p,w,h,pan) {
    let i=0;
    while i<w*h {
        let v=((i%w+pan)%w)+((i/w+h-pan/3)%h)*w;
        let s=((v*1664525+1013904223)&4294967295)^v;
        store8(p+i,((s*22695477+1)&4294967295)>>24);
        i=i+1;
    }
    while i<w*h*3/2 {store8(p+i,96+((i*3+pan)&63));i=i+1;}
    return 1;
}
fn av1test_roundtrip(w,h,frames) {
    let bytes=w*h*3/2;let src=h_take(bytes);let recon=h_take(bytes);
    let e=video_av1_open(w,h,30000,1001,8,22);h_assert(e,"AV1 encoder open");
    let config=video_av1_config(e);let len=video_av1_config_size(e);let frozen=h_slice(config,len);
    let d=video_av1_decoder_open(config,len,w,h);
    h_assert(d && vid_u32(config)==0x811f0c00 && load8(config+4)==10 &&
             !video_av1_full_range(d) && video_av1_matrix(d)==1,"AV1 Main av1C and colour");
    let first=0;let i=0;
    while i<frames {
        let pan=0;if i>1 {pan=3*(i-1);}
        av1test_texture(src,w,h,pan);
        let qp=22;if i>=4 {qp=(i-4)*17%52;}
        h_assert(video_av1_qp(e,qp),"AV1 QP update");
        let p=video_av1_yuv(e,src);let n=video_av1_size(e);let key=!(i%8);
        h_assert(p && n && video_av1_is_key(e)==key && h_bytes(config,frozen,len),
                 "AV1 sample, key cadence and stable config");
        if key {h_assert(h_bytes(p,config+4,len-4) && load8(p+len-4)==50,"AV1 key sequence OBU");}
        else {h_assert(load8(p)==50,"AV1 inter OBU");}
        let decoded=video_av1_decode(d,p,n);
        h_assert(decoded && av1test_pack(e,recon,w,h)==bytes && h_bytes(decoded,recon,bytes),
                 "AV1 decoder disagrees with local reconstruction");
        if !qp {h_assert(h_bytes(src,decoded,bytes),"AV1 lossless Walsh-Hadamard");}
        if !i {first=n;}
        if i==1 {
            h_assert(n*8<first && (load8(load64(e+152))&3)==3,"AV1 unchanged picture skip");
            if h>=64 {h_assert(load8(load64(e+152))==67,"AV1 merged superblock");}
        }
        if i==2 {
            let idx=0;let count=load64(e+24)*load64(e+32)/64;
            let translated=0;let fresh=0;let nearest=0;
            while idx<count {
                let mode=load8(load64(e+152)+idx);
                if (mode&2) && bytes_load32(load64(e+224)+idx*4)==av1e_mv(3,-1) {
                    translated=translated+1;
                    if mode&4 {fresh=fresh+1;}else {nearest=nearest+1;}
                }
                idx=idx+1;
            }
            h_assert(translated>count/2 && fresh && nearest,"AV1 NEWMV and NEARESTMV");
        }
        i=i+1;
    }
    video_av1_decoder_close(d);return video_av1_close(e);
}
// A pan across an exact texture with chroma. Include displacement in
// both directions so an accidental swap of global MV components fails.
fn av1test_pan(src,w,h,dx,dy) {
    let c=0;
    while c<3 {
        let sub=c!=0;let stride=w>>sub;let height=h>>sub;
        let y=0;
        while y<height {
            let row=(y+height+(dy>>sub))%height;
            let x=0;
            while x<stride {
                let i=row*stride+(x+stride+(dx>>sub))%stride;
                let v=((i*1664525+1013904223)&4294967295)^i;
                store8(src,((v*22695477+1)&4294967295)>>24);
                src=src+1;x=x+1;
            }
            y=y+1;
        }
        c=c+1;
    }
    return 1;
}
fn av1test_global(qp) {
    let w=192;let h=128;let bytes=w*h*3/2;
    let src=h_take(bytes);let recon=h_take(bytes);
    let e=video_av1_open(w,h,24,1,16,qp);h_assert(e,"AV1 pan open");
    let d=video_av1_decoder_open(video_av1_config(e),video_av1_config_size(e),w,h);
    h_assert(d,"AV1 pan configuration");
    let i=0;
    while i<5 {
        let dx=0;let dy=0;
        if i&1 {dx=12;dy=-4;}
        av1test_pan(src,w,h,dx,dy);
        if i==3 {store8(src+4352,load8(src+4352)^255);}
        let p=video_av1_yuv(e,src);let n=video_av1_size(e);
        h_assert(p && n,"AV1 translated picture");
        if i {
            let mv=av1e_mv(12,-4);if !(i&1) {mv=av1e_mv(-12,4);}
            h_assert(load64(e+984)==mv,"AV1 explicit LAST translation");
        }
        let decoded=video_av1_decode(d,p,n);
        h_assert(decoded && av1test_pack(e,recon,w,h)==bytes && h_bytes(decoded,recon,bytes),
                 "AV1 translated reconstruction");
        if !qp {h_assert(h_bytes(src,decoded,bytes),"AV1 lossless pan");}
        i=i+1;
    }
    video_av1_decoder_close(d);return video_av1_close(e);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc==1 {
        av1test_reject();av1test_entropy();av1test_colors();
        av1test_roundtrip(134,78,12);av1test_roundtrip(4102,34,5);
        av1test_global(0);av1test_global(26);
        h_print(1,"Native AV1 range, colour, keyframes, motion, tiles and reconstruction passed\n");
        return 0;
    }
    h_assert(argc==8,"av1_encode width height qp interval count rgba output");
    return av1test_stream(argv);
}
