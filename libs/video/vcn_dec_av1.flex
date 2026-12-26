// AV1 Main 8-bit to VA-API 1.x on Linux x86-64. The native decoder has
// already validated the sequence, references, frame header and tile sizes.
// No film grain, large-scale tiles, quantization matrices or super-resolution.
import "av1_decode.flex";
import "vcn_params.flex";

fn vcn_dec_segments(p,d) {
    if !load8(d+3840) {return 1;}
    store8(p,1|(load8(d+3841)<<1)|(load8(d+3842)<<2)|(load8(d+3846)<<3));
    store64(p+132,load64(d+4024));
    let i=0;
    while i<8 {
        let f=av1d_segment(d,i);let q=p+4+16*i;let v=load64(f);
        store8(q,v);store8(q+1,v>>8);
        let j=1;
        while j<=4 {
            v=load8(f+7+j);store8(q+2*j,v);store8(q+2*j+1,-(v>>7));j=j+1;
        }
        if load8(f+12) {store8(q+10,load8(f+12)-1);}
        store8(q+12,load8(f+13));store8(q+14,load8(f+14));i=i+1;
    }
    return 1;
}
fn vcn_dec_filter(p,d) {
    bytes_copy(p+682,d+912,4);
    store8(p+686,load8(d+916)|(load8(d+917)<<3)|(load8(d+918)<<4));
    let i=0;
    while i<10 {store8(p+687+i,load8(d+920+i)-128);i=i+1;}
    i=0;
    while i<6 {store8(p+697+i,load64(d+560+8*i));i=i+1;}
    let q=load8(d+536);let lf=load8(d+4008);let tx=0;
    if !av1d_lossless(d) {tx=1+load8(d+522);}
    let modes=(load8(d+4009)<<6)|(tx<<7)|(load8(d+524)<<9)|(load8(d+523)<<10)|(load8(d+530)<<11);
    if q {modes=modes|1|(word_high_bit(q)<<1);}
    if lf {modes=modes|8|(word_high_bit(lf)<<4);}
    bytes_store32(p+708,modes);
    if load8(d+944) {
        store8(p+712,load8(d+944)-3);store8(p+713,load8(d+945));
        i=0;
        while i<(2<<load8(d+945)) {
            let at=d+948+2*i;
            store8(p+714+(i>>1)+8*(i&1),(load8(at)<<2)|vid_min(3,load8(at+1)));i=i+1;
        }
    }
    if load8(d+984) {
        store8(p+730,load8(d+985)|(load8(d+986)<<2)|(load8(d+987)<<4)|((load8(d+988)-6)<<6));
        store8(p+731,load8(d+989)==load8(d+988));
    }
    return 1;
}
fn vcn_dec_motion(p,d) {
    let i=1;
    while i<8 {
        let q=p+732+(i-1)*56;let src=av1d_global(d,i);let bit=1<<i;
        if load8(d+528)&bit {store8(q,1);}
        if load8(d+537)&bit {
            store8(q,3-((load8(d+542)&bit)!=0));store8(q+36,!(load8(d+538)&bit));
        }
        let j=0;
        while j<6 {bytes_store32(q+4+4*j,load64(src+8*j));j=j+1;}
        i=i+1;
    }
    return 1;
}
fn vcn_dec_axis(dst,edges,count,sb) {
    let i=0;
    while i<count && i<63 {
        let n=(load64(edges+8*i+8)-load64(edges+8*i)+sb-1)/sb-1;
        store8(dst+2*i,n);store8(dst+2*i+1,n>>8);i=i+1;
    }
    return 1;
}
// VADecPictureParameterBufferAV1. A slot number refers to our rotating
// surface pool. The eight logical references may alias the same surface.
fn vcn_dec_picture(e,d,p,id) {
    bytes_fill(p,0,1160);
    let hints=load8(d+264);if hints {store8(p+1,hints-1);}
    store8(p+3,video_av1_matrix(d));
    let seq=load8(d+275)|((av1d_sb(d)==128)<<1)|(load8(d+258)<<2)|(load8(d+259)<<3)|
            (load8(d+260)<<4)|(load8(d+261)<<5)|(load8(d+263)<<6)|((hints!=0)<<7)|
            (load8(d+276)<<8)|(load8(d+269)<<9)|(load8(d+272)<<11)|(3<<12)|(load8(d+274)<<15);
    bytes_store32(p+4,seq);bytes_store32(p+8,id);bytes_store32(p+12,-1);
    bytes_store32(p+32,(av1d_width(d)-1)|((av1d_height(d)-1)<<16));
    let i=0;
    while i<8 {
        let slot=av1d_ref(d,i);let ref=-1;
        if slot && (load8(d+512) || !load8(d+533)) {ref=bytes_load32(e+352+4*(slot-1));}
        bytes_store32(p+40+i*4,ref);i=i+1;
    }
    bytes_copy(p+72,d+545,7);store8(p+79,load8(d+526));store8(p+80,load8(d+519));
    vcn_dec_segments(p+84,d);
    let cols=load64(d+608);let rows=load64(d+616);
    store8(p+416,cols);store8(p+417,rows);
    vcn_dec_axis(p+418,d+1024,cols,av1d_sb(d));vcn_dec_axis(p+544,d+1552,rows,av1d_sb(d));
    bytes_store32(p+672,load64(d+640));
    let flags=load8(d+512)|(load8(d+533)<<2)|(load8(d+534)<<3)|(load8(d+540)<<4)|
              (load8(d+513)<<5)|(load8(d+514)<<6)|(load8(d+515)<<7)|(av1d_intrabc(d)<<8)|
              (load8(d+516)<<10)|(load8(d+518)<<11)|(load8(d+529)<<12)|(load8(d+520)<<13)|
              (load8(d+541)<<14)|(load8(d+525)<<15);
    bytes_store32(p+676,flags);store8(p+680,8);store8(p+681,load8(d+517));
    vcn_dec_filter(p,d);vcn_dec_motion(p,d);return vcn_param(e,0,p,1160);
}
// One VASliceParameterBufferAV1 per tile. The input buffer spans the
// original tile bytes, including any intervening size or group headers.
fn vcn_dec_tiles(e,d,spans) {
    let cols=load64(d+608);let n=cols*load64(d+616);let p=e+20480;
    let base=load64(spans);let end=base;let i=0;
    bytes_fill(p,0,n*40);
    while i<n {
        let tile=load64(spans+16*i);let bytes=load64(spans+16*i+8);let q=p+40*i;
        bytes_store32(q,bytes);bytes_store32(q+4,tile-base);
        bytes_store32(q+12,(i/cols)|((i%cols)<<16));
        end=tile+bytes;i=i+1;
    }
    return vcn_param_array(e,4,p,40,n) && vcn_param(e,5,base,end-base);
}
