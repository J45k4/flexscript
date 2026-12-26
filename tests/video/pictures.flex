// Fixed vectors from an original 64x64 solid red clip and stereo silence.
// These tests run with only the native compiler, including on machines
// without the encoders used to generate the interoperability suite.
import "../../scripts/lib/host.flex";
import "../../libs/video.flex";

fn check_red(p,wide) {
    h_assert(p,"missing red picture");
    let i=0;
    while i<6144 {
        let v=load8(p+i);let target=81;
        if i>=4096 {target=90;}if i>=5120 {target=240;}
        if wide {
            v=load8(p+2*i)|(load8(p+2*i+1)<<8);
            target=324;if i>=4096 {target=359;}if i>=5120 {target=958;}
        }
        h_assert(v==target,"red plane value");i=i+1;
    }
    return 1;
}
// Optionally wrap these same packets in MP4 for the hardware suite. Keep
// the single chunk and timing tables from the native writer, replace the
// sample entry and insert signed composition offsets for the B pictures.
fn red_movie(path,config,len,packets,order) {
    let frames=h_len(order);let sizes=h_take(4*frames);
    let data=h_zero(h_take(2048),2048);
    vid_box(data,"ftyp",20);bytes_copy(data+8,"isom",4);bytes_copy(data+16,"isom",4);
    vid_put32(data+20,1);bytes_copy(data+24,"mdat",4);
    let out=data+36;let i=0;
    while i<frames {
        let packet=load64(packets+i*8);let size=4+vid_u32(packet);
        vid_put32(sizes+4*i,size);bytes_copy(out,packet,size);
        out=out+size;i=i+1;
    }
    vid_put64(data+28,out-data-20);
    let moov=h_zero(h_take(1024),1024);
    let end=moov+vid_movie(moov,VIDEO_QTRLE,64,64,24,1,frames,frames,sizes);
    let trak=vid_child(moov,"trak",8);let mdia=vid_child(trak,"mdia",8);
    let minf=vid_child(mdia,"minf",8);let stbl=vid_child(minf,"stbl",8);
    let desc=vid_child(stbl,"stsd",102);let entry=desc+16;
    let tail=desc+vid_u32(desc);let extra=len+8;let ctts=16+8*frames;
    let add=extra+ctts;let type="avc1";let tag="avcC";
    if frames==3 {type="hvc1";tag="hvcC";}
    vid_put32(moov,vid_u32(moov)+add);vid_put32(trak,vid_u32(trak)+add);
    vid_put32(mdia,vid_u32(mdia)+add);vid_put32(minf,vid_u32(minf)+add);
    vid_put32(stbl,vid_u32(stbl)+add);vid_put32(desc,vid_u32(desc)+extra);
    vid_box(entry,type,86+extra);bytes_fill(entry+50,0,32);vid_put16(entry+82,24);
    bytes_copy(out,moov,tail-moov);out=out+tail-moov;
    vid_box(out,tag,extra);bytes_copy(out+8,config,len);out=out+extra;
    vid_box(out,"ctts",ctts);store8(out+8,1);vid_put32(out+12,frames);
    i=0;
    while i<frames {
        vid_put32(out+16+i*8,1);vid_put32(out+20+i*8,load8(order+i)-48-i);i=i+1;
    }
    bytes_copy(out+ctts,tail,end-tail);
    h_assert(file_atomic_save(path,data,out+ctts+end-tail-data),"write MP4 fixture");
    return 1;
}
fn check_high(path) {
    // x264 High, one I, one P, three B pictures in decode order.
    let config=h_unhex("0164000affe100186764000aacd94426c044000003000400000300c83c48965801000668ebe3cb22c0fdf8f800");
    let b=avc_open(config,45,64,64);h_assert(b,"High avcC");
    let key=h_unhex("000000266588840033fffedf32f814cdc589cecc805c9e94c25c763716bf83028621f03eb790963f9081");
    h_assert(!avc_decode(b,key,41),"short AVC NAL");
    let packets=h_take(40);store64(packets,key);
    store64(packets+8,h_unhex("0000000a419a246c42bffe388dc0"));
    store64(packets+16,h_unhex("00000008419e427885ff09b9"));
    store64(packets+24,h_unhex("00000008019e617442bf0c38"));
    store64(packets+32,h_unhex("00000008019e636a42bf0c39"));
    let i=0;
    while i<5 {
        let p=load64(packets+8*i);check_red(avc_decode(b,p,4+vid_u32(p)),0);i=i+1;
    }
    if path {red_movie(path,config,45,packets,"04213");}
    return avc_close(b);
}
fn check_main10(path) {
    // x265 Main 10, one I, one P, one B picture.
    let config=h_unhex("0102200000009000000000001ef000fcfdfafa00000f03a00001001840010c01ffff02200000030090000003000003001e913024a10001002942010102200000030090000003000003001ea0208104d9644e4932bc05a02000000300200000030321a2000100074401c172b42240");
    let b=hevc_open(config,110,64,64);h_assert(b && hevc_depth(b)==10,"Main 10 hvcC");
    let key=h_unhex("000000142801af1d80f7cfc17ffd4807f4bd85da8f5af1f0");
    h_assert(!hevc_decode(b,key,23),"short HEVC NAL");
    let packets=h_take(24);store64(packets,key);
    store64(packets+8,h_unhex("0000000b0201d0115784318e40fa84"));
    store64(packets+16,h_unhex("0000000a0001e024bf8614c0c820"));
    let i=0;
    while i<3 {
        let p=load64(packets+8*i);check_red(hevc_decode(b,p,4+vid_u32(p)),1);i=i+1;
    }
    if path {red_movie(path,config,110,packets,"021");}
    return hevc_close(b);
}
fn check_silence() {
    let a=aac_open(h_unhex("119056e500"),5);
    h_assert(a && aac_rate(a)==48000 && aac_channels(a)==2,"AAC-LC config");
    let p=h_unhex("21100000001c");let pcm=aac_decode(a,p,6);
    h_assert(pcm,"AAC silence");let i=0;
    while i<4096 {h_assert(!load8(pcm+i),"silent PCM");i=i+1;}
    h_assert(!aac_decode(a,p,3),"short AAC packet");
    return aac_close(a);
}
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==1 || argc==3,"pictures [AVC.mp4 HEVC.mp4]");
    let avc=0;let hevc=0;
    if argc==3 {avc=load64(argv+8);hevc=load64(argv+16);}
    check_high(avc);check_main10(hevc);check_silence();return 0;
}
