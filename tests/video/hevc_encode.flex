// The file-mode test driver takes raw pictures on stdin. Write Annex B
// to the requested file and a second native decoder's YUV to stdout.
import "../../scripts/lib/host.flex";
import "../../libs/video/hevc_encode.flex";

fn enc265_picture(e,b,src,rgba,key) {
    let packet=0;
    if rgba {packet=video_hevc_frame(e,src);}else {packet=video_hevc_yuv(e,src);}
    let n=video_hevc_size(e);
    h_assert(packet && vid_u32(packet)==n-4 && video_hevc_is_key(e)==key &&
             vid_u16(packet+4)==(((1+19*key)<<9)|1),"HEVC packet, length, IDR");
    let coded=hevc_decode_coded(b,packet,n,0,0,0);h_assert(coded,"decode native HEVC packet");
    h_assert(hevc_slice_type(b)==1+key && load64(b+584)==load64(e+16),"HEVC slice type and QP");
    let recon=load64(e+8);let reference=load64(load64(recon+496));
    let bytes=4*load64(b+528);
    h_assert(bytes_common_prefix(coded,reference,bytes)==bytes,"HEVC reconstructed samples or motion");
    h_assert(bytes_common_prefix(load64(b+504),load64(recon+504),bytes/8)==bytes/8,"HEVC CU metadata");
    return n;
}
fn enc265_reject() {
    h_assert(!video_hevc_open(0,8,24,1,1,21) && !video_hevc_open(2,3,24,1,1,21) &&
             !video_hevc_open(7,8,24,1,1,21) && !video_hevc_open(16386,8,24,1,1,21) &&
             !video_hevc_open(4098,4096,24,1,1,21) && !video_hevc_open(4096,4096,500,1,1,21),
             "HEVC dimensions and level");
    h_assert(!video_hevc_open(8,8,0,1,1,21) && !video_hevc_open(8,8,24,0,1,21) &&
             !video_hevc_open(8,8,2147483648,1,1,21) && !video_hevc_open(8,8,24,4294967296,1,21) &&
             !video_hevc_open(8,8,24,1,0,21) && !video_hevc_open(8,8,24,1,1000001,21) &&
             !video_hevc_open(8,8,24,1,1,-1) && !video_hevc_open(8,8,24,1,1,52),
             "HEVC rate, interval and QP");
    h_assert(!video_hevc_size(0) && !video_hevc_is_key(0) && !video_hevc_config(0) &&
             !video_hevc_config_size(0) && !video_hevc_frame(0,0) && !video_hevc_yuv(0,0) &&
             !video_hevc_qp(0,0) && !video_hevc_write_annexb(0,1) && !video_hevc_close(0),
             "HEVC null handle");
    let e=video_hevc_open(2,2,1,4294967295,1000000,0);
    h_assert(e && !video_hevc_is_key(e) && !video_hevc_size(e) &&
             !video_hevc_write_annexb(e,1),"empty HEVC packet");
    let src=h_zero(h_take(16),16);
    let p=video_hevc_frame(e,src);let n=video_hevc_size(e);
    h_assert(p && !video_hevc_write_annexb(e,-1) && !video_hevc_qp(e,52) &&
             !video_hevc_qp(e,-1) && !load64(e+16) && video_hevc_qp(e,51) &&
             n==video_hevc_size(e) && vid_u32(p)==n-4 && video_hevc_is_key(e),"HEVC QP update");
    h_assert(!video_hevc_yuv(e,0) && !video_hevc_frame(e,src) && !video_hevc_size(e) &&
             !video_hevc_is_key(e) && !video_hevc_qp(e,25),"HEVC sticky frame failure");
    return video_hevc_close(e);
}
fn enc265_colors() {
    let e=video_hevc_open(6,2,24,1,24,22);h_assert(e,"HEVC tiny crop");
    let b=load64(e+8);let rgba=h_take(48);let i=0;
    while i<12 {
        bytes_store32(rgba+4*i,(255<<(((i%6)/2)*8))|(i<<24));i=i+1;
    }
    hevce_input(b,rgba,0);
    let y=h_unhex("3fad20");let u=h_unhex("662af0");let v=h_unhex("f01a76");
    i=0;
    while i<64 {
        let x=vid_min((i%8)/2,2);
        h_assert(hevc_get16(hevce_src(b,0,i%8,i/8))==load8(y+x),"HEVC BT.709 luma");
        if i<16 {
            x=vid_min(i%4,2);
            h_assert(hevc_get16(hevce_src(b,1,i%4,i/4))==load8(u+x) &&
                     hevc_get16(hevce_src(b,2,i%4,i/4))==load8(v+x),"HEVC BT.709 chroma");
        }
        i=i+1;
    }
    let yuv=h_unhex("101112131415161718191a1b1c1d1e1f2021");
    hevce_input(b,yuv,1);
    h_assert(hevc_get16(hevce_src(b,0,7,7))==27 && hevc_get16(hevce_src(b,1,3,3))==30 &&
             hevc_get16(hevce_src(b,2,3,3))==33,"HEVC planar edge extension");
    return video_hevc_close(e);
}
fn enc265_decoder(e,w,h) {
    let p=video_hevc_config(e);let len=video_hevc_config_size(e);
    let b=hevc_open(p,len,w,h);
    h_assert(b && load8(p+1)==1 && load8(p+22)==3 && hevc_depth(b)==8 &&
             !hevc_full_range(b) && hevc_matrix(b)==1 && !hevc_max_reorder(b) &&
             hevc_width(b)==((w+7)&-8) && hevc_height(b)==((h+7)&-8),"HEVC hvcC and crop");
    return b;
}
// Exercise mixed regular, bypass and terminating bins independently of
// the encoder's mode choices. Check guards on the bounded writer too.
fn enc265_cabac() {
    let e=video_hevc_open(8,8,24,1,1,21);let b=load64(e+8);
    let d=enc265_decoder(e,8,8);let data=h_take(65536);let t=0;
    while t<52 {
        let kind=1+(t&1);store64(b+576,kind);store64(b+584,t);
        let c=hevce_cabac(b,data,65536);let pass=0;
        while pass<2 {
            let i=0;let v=71+t;
            while i<4096+t {
                v=(v*1664525+1013904223)&4294967295;
                let ctx=v%161;if ctx==29 || ctx==30 {ctx=ctx-2;}
                let bit=v>>31;let n=i%33;let extra=v>>(32-n);
                if !pass {
                    hevce_bin(c,ctx,bit);
                    if !(i%7) {hevce_bypass(c,extra,n);}
                    if !(i%137) {hevce_terminate(c,0);}
                }else {
                    h_assert(hevc_bin(d,ctx)==bit,"HEVC regular bin");
                    if !(i%7) {h_assert(hevc_bypass_n(d,n)==extra,"HEVC bypass bins");}
                    if !(i%137) {h_assert(!hevc_terminate(d),"HEVC terminating zero");}
                }
                i=i+1;
            }
            if !pass {
                let bytes=hevce_terminate(c,1);
                h_assert(bytes>=2 && hevc_cabac_init(d,kind,t) &&
                         hevc_cabac_start(d,data,bytes),"HEVC arithmetic output");
            }
            pass=pass+1;
        }
        h_assert(hevc_terminate(d) && hevc_cabac_end(d),"HEVC CABAC stop bit");
        t=t+1;
    }
    let c=hevce_cabac(b,data+1,1);bytes_fill(data,92,32);
    h_assert(!hevce_bypass(c,1234,16) && !hevce_terminate(c,1) &&
             load8(data)==92 && load8(data+2)==92,"HEVC short CABAC output");
    let raw=bytes_fill(data+16,0,8);store8(raw+7,1);
    h_assert(!hevce_nal(data+1,10,20,raw,8) && load8(data)==92 && load8(data+11)==92,
             "HEVC bounded emulation prevention");
    h_assert(hevce_nal(data+1,13,20,raw,8)==13 && hevc_unescape(data+32,data+3,11)==8 &&
             h_bytes(raw,data+32,8),"HEVC escaped zero runs");
    h_assert(hevce_pad(data,8,11,120,64)==11 && hevc_get16(data+8)==0 && load8(data+10)==3 &&
             !hevce_pad(data,8,10,120,64),"HEVC cabac_zero_word and final prevention");
    hevc_close(d);return video_hevc_close(e);
}
fn enc265_vary() {
    let w=50;let h=34;let bytes=w*h*3/2;let src=h_take(bytes);
    let e=video_hevc_open(w,h,30000,1001,17,26);let b=enc265_decoder(e,w,h);
    let config=video_hevc_config(e);let len=video_hevc_config_size(e);
    let copy=bytes_copy(h_take(len),config,len);
    let i=0;let seed=17;
    while i<104 {
        let qp=(17*i+13)%52;
        h_assert(video_hevc_qp(e,qp),"valid HEVC QP");
        let j=0;
        while j<bytes {
            seed=(seed*1664525+1013904223)&4294967295;
            let v=seed>>24;
            if i%7<3 {v=((j%w+i)*(j/w+17))&255;}
            if i%7==3 {v=255*((i+j)&1);}
            if i%7==4 {v=255*(i&1);}
            store8(src+j,v);j=j+1;
        }
        enc265_picture(e,b,src,0,!(i%17));
        h_assert(hevc_poc(b)==i%17 && load64(b+584)==qp &&
                 config==video_hevc_config(e) && len==video_hevc_config_size(e) &&
                 h_bytes(config,copy,len),"HEVC QP, closed GOP and stable configuration");
        i=i+1;
    }
    hevc_close(b);return video_hevc_close(e);
}
fn enc265_static() {
    let e=video_hevc_open(320,176,24,1,260,21);let b=enc265_decoder(e,320,176);
    let bytes=320*176*3/2;let src=bytes_fill(h_take(bytes),128,bytes);
    let i=0;
    while i<=260 {
        let key=!(i%260);let n=enc265_picture(e,b,src,0,key);
        h_assert(hevc_poc(b)==i%260 && n<bytes/100,"HEVC POC wrap and intra compression");
        if !key {
            h_assert(n<32 && load8(hevc_meta(b,0,0)+1) &&
                     load8(hevc_meta(b,319,175)+1),"HEVC whole picture skip");
        }
        i=i+1;
    }
    hevc_close(b);return video_hevc_close(e);
}
fn enc265_pattern(x,y) {return 16+(5*x+3*y+((x^y)&15))%220;}
fn enc265_motion() {
    let w=128;let h=64;let src=bytes_fill(h_take(w*h*3/2),128,w*h*3/2);
    let e=video_hevc_open(w,h,24,1,24,12);let b=enc265_decoder(e,w,h);
    let i=0;let integer=0;let fractional=0;
    while i<6 {
        let j=0;
        while j<w*h {
            let x=j%w+4*(i>0)+(i>>1);let y=j/w;
            let v=enc265_pattern(x,y);
            if i && !(i&1) {v=(v+enc265_pattern(x-1,y)+1)>>1;}
            store8(src+j,v);j=j+1;
        }
        enc265_picture(e,b,src,0,!i);
        j=0;
        while j<w*h {
            let mv=hevc_ip_available(hevc_mv(b,j%w,j/w));
            if mv {
                let dx=hevc_ip_x(load64(mv));
                if dx==16 {integer=integer+1;}
                if dx&3 {fractional=fractional+1;}
            }
            j=j+8;
        }
        i=i+1;
    }
    h_assert(integer && fractional,"HEVC integer and fractional motion");
    hevc_close(b);return video_hevc_close(e);
}
// Decode every packet and compare row scheduling decisions across full
// and cropped CTUs. The serial stream must match even at a QP change.
fn enc265_parallel() {
    let w=386;let h=226;let bytes=w*h*3/2;let src=h_take(bytes);
    let a=video_hevc_open(w,h,24000,1001,4,19);
    let d=video_hevc_open(w,h,24000,1001,4,19);
    h_assert(a && d && !video_hevc_set_threads(0,0) && !video_hevc_set_threads(a,-1) &&
             !video_hevc_set_threads(a,13) && video_hevc_set_threads(a,1),"HEVC thread limits");
    let b=enc265_decoder(d,w,h);let config=video_hevc_config(a);let len=video_hevc_config_size(a);
    h_assert(load64(b+400) && len==video_hevc_config_size(d) &&
             h_bytes(config,video_hevc_config(d),len),"HEVC WPP configuration");
    let i=0;let seed=123;
    while i<7 {
        let j=0;
        while j<bytes {
            seed=(seed*1664525+1013904223)&4294967295;
            let v=enc265_pattern(j%w+3*i,j/w);
            if i==3 {v=seed>>24;}
            if i>4 {v=128;}
            store8(src+j,v);j=j+1;
        }
        if i==1 {h_assert(video_hevc_set_threads(d,2),"HEVC two workers");}
        if i==3 {h_assert(video_hevc_set_threads(d,12),"HEVC worker ceiling");}
        if i==4 {h_assert(video_hevc_set_threads(d,0),"HEVC automatic workers");}
        let qp=(19+i*11)%52;
        h_assert(video_hevc_qp(a,qp) && video_hevc_qp(d,qp),"HEVC WPP QP update");
        let p=video_hevc_yuv(a,src);let n=enc265_picture(d,b,src,0,!(i%4));
        h_assert(p && video_hevc_size(a)==n && h_bytes(p,load64(d+80),n),"HEVC scheduling drift");
        i=i+1;
    }
    hevc_close(b);video_hevc_close(a);return video_hevc_close(d);
}
fn enc265_stream(argv) {
    let w=h_number(load64(argv+8));let h=h_number(load64(argv+16));
    let vary=h_equal(load64(argv+24),"vary");let qp=26;
    if !vary {qp=h_number(load64(argv+24));}
    let interval=h_number(load64(argv+32));
    let count=h_number(load64(argv+40));let rgba=h_number(load64(argv+48));
    let path=load64(argv+56);let e=video_hevc_open(w,h,24000,1001,interval,qp);
    h_assert(e,"HEVC encoder open");
    let b=enc265_decoder(e,w,h);
    let bytes=w*h*3/2;if rgba {bytes=4*w*h;}
    let src=h_take(bytes);
    let fd=syscall(2,path,0x80241,420,0,0,0);h_assert(fd>=0,"HEVC stream open");
    let i=0;
    while i<count {
        let j=0;
        while j<bytes {
            let got=syscall(0,0,src+j,bytes-j,0,0,0);
            if got!=-4 {h_assert(got>0,"truncated HEVC input");j=j+got;}
        }
        if vary {h_assert(video_hevc_qp(e,(13+17*i)%52),"HEVC per-frame QP");}
        let length=enc265_picture(e,b,src,rgba,!(i%interval));
        h_assert(video_hevc_write_annexb(e,fd) && vid_u32(load64(e+80))==length-4,"HEVC Annex B");
        h_assert(file_atomic_write(1,hevc_output(b),w*h*3/2),"native HEVC output");
        i=i+1;
    }
    h_close(fd);hevc_close(b);return video_hevc_close(e);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    if argc==1 {
        enc265_reject();enc265_colors();enc265_cabac();enc265_static();enc265_motion();
        enc265_vary();enc265_parallel();
        h_print(1,"Native HEVC references, motion, colour, POC wrap, WPP and QP checks passed\n");
        return 0;
    }
    h_assert(argc==8,"hevc_encode width height qp interval count rgba out.hevc");
    return enc265_stream(argv);
}
