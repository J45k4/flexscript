// Single-layer HEVC Main / Main 10. The configuration and slice headers are RBSPs
// until the NAL is complete. All multi-byte fields in hvcC are big endian.
import "hevc.flex";

// Small MSB-first writer for parameter sets and slice headers. A partial
// byte lives in the output with its unused low bits set to zero.
fn hevce_start(w,p,capacity) {
    store64(w,p);store64(w+8,0);store64(w+16,capacity*8);store64(w+24,0);
    return w;
}
fn hevce_put(w,v,n) {
    let pos=load64(w+8);
    if n<0 || n>32 || pos+n>load64(w+16) {store64(w+24,1);return 0;}
    let dst=load64(w);
    while n {
        let p=dst+(pos>>3);let used=pos&7;let bits=vid_min(n,8-used);
        let b=0;if used {b=load8(p);}
        n=n-bits;
        store8(p,b|(((v>>n)&((1<<bits)-1))<<(8-used-bits)));
        pos=pos+bits;
    }
    store64(w+8,pos);return 1;
}
fn hevce_ue(w,v) {return hevce_put(w,v+1,1+2*word_high_bit(v+1));}
fn hevce_se(w,v) {return hevce_ue(w,2*hevc_abs(v)-(v>0));}
fn hevce_align(w) {
    let n=8-(load64(w+8)&7);
    if load64(w+24) || !hevce_put(w,1<<(n-1),n) {return 0;}
    return load64(w+8)>>3;
}
// Insert prevention bytes only into the payload. Every RBSP or row
// substream passed here ends in a stop bit.
fn hevce_escape(dst,limit,src,n) {
    if n<1 || n>limit {return 0;}
    let p=dst;let end=src+n;let zeros=0;
    limit=limit+dst;
    while src<end {
        if zeros<2 && end-src>=8 && hevc_no_zero(load64(src)) {
            if limit-p<8 {return 0;}
            store64(p,load64(src));p=p+8;src=src+8;zeros=0;
        }else {
            let v=load8(src);src=src+1;
            if zeros==2 && v<4 {
                if p>=limit {return 0;}
                store8(p,3);p=p+1;zeros=0;
            }
            if p>=limit {return 0;}
            store8(p,v);p=p+1;
            if v {zeros=0;}else {zeros=zeros+1;}
        }
    }
    return p-dst;
}
fn hevce_nal(dst,limit,kind,src,n) {
    if n<1 || n+2>limit {return 0;}
    vid_put16(dst,(kind<<9)|1); // nuh_layer_id = 0, temporal_id_plus1 = 1
    let bytes=hevce_escape(dst+2,limit-2,src,n);
    if !bytes {return 0;}
    return bytes+2;
}

// Annex A picture dimensions and luma throughput. Test the latter by
// division to keep the 6.2 limit times a 32-bit time base in range.
fn hevce_fits(x,y,r,s,ps,sr) {
    return x*y<=ps && x*x<=8*ps && y*y<=8*ps && (x*y*r+s-1)/s<=sr;
}
fn hevce_level(x,y,r,s) {
    if hevce_fits(x,y,r,s,552960,16588800) {return 90;}
    if hevce_fits(x,y,r,s,983040,33177600) {return 93;}
    if hevce_fits(x,y,r,s,2228224,66846720) {return 120;}
    if hevce_fits(x,y,r,s,2228224,133693440) {return 123;}
    if hevce_fits(x,y,r,s,8912896,267386880) {return 150;}
    if hevce_fits(x,y,r,s,8912896,534773760) {return 153;}
    if hevce_fits(x,y,r,s,8912896,1069547520) {return 156;}
    if hevce_fits(x,y,r,s,35651584,1069547520) {return 180;}
    if hevce_fits(x,y,r,s,35651584,2139095040) {return 183;}
    if hevce_fits(x,y,r,s,35651584,4278190080) {return 186;}
    return 0;
}
fn hevce_profile(w,level,depth) {
    if depth==10 {
        hevce_put(w,2,8);hevce_put(w,0x20000000,32); // Main 10 only
    }else {
        hevce_put(w,1,8);hevce_put(w,0x60000000,32); // Main, also decodable by Main 10
    }
    hevce_put(w,0x9000,16);hevce_put(w,0,32); // progressive, frame-only
    return hevce_put(w,level,8);
}
fn hevce_ordering(w) {
    hevce_put(w,0,1);hevce_ue(w,1); // two decoded pictures, including current
    hevce_ue(w,0);return hevce_ue(w,0); // no reordering or extra latency
}
fn hevce_vps(w,level,depth) {
    hevce_put(w,0x0c01ffff,32); // VPS 0, one layer and one nested temporal layer
    hevce_profile(w,level,depth);hevce_ordering(w);
    hevce_put(w,0,6);hevce_ue(w,0); // layer id 0, one layer set
    return hevce_put(w,0,2); // timing in VUI only, no extension
}
fn hevce_vui(w,rate,scale,depth) {
    hevce_put(w,1,1);hevce_put(w,1,8); // square pixels
    hevce_put(w,0,1);hevce_put(w,1,1); // overscan unspecified, signal type
    hevce_put(w,5,3);hevce_put(w,0,1);hevce_put(w,1,1);
    // H.273 primaries, transfer and matrix. Both paths use limited range.
    if depth==10 {hevce_put(w,0x091009,24);} // BT.2020, ST 2084, BT.2020 non-constant
    else {hevce_put(w,0x010101,24);} // BT.709
    hevce_put(w,1,1);hevce_ue(w,1);hevce_ue(w,1); // chroma centred on each 2x2
    hevce_put(w,0,4); // no neutral chroma, fields, field info or display window
    hevce_put(w,1,1);hevce_put(w,scale,32);hevce_put(w,rate,32);
    hevce_put(w,1,1);hevce_ue(w,0); // one clock tick per picture
    return hevce_put(w,0,2); // no HRD or bitstream restriction
}
fn hevce_sps_ctb(w,level,width,height,rate,scale,depth,ctb) {
    hevce_put(w,1,8);hevce_profile(w,level,depth);
    hevce_ue(w,0);hevce_ue(w,1); // SPS 0, 4:2:0
    let x=(-width)&7;let y=(-height)&7;
    if ctb==64 {x=(-width)&63;y=(-height)&15;}
    hevce_ue(w,width+x);hevce_ue(w,height+y);
    hevce_put(w,(x|y)!=0,1);
    if x || y {
        hevce_ue(w,0);hevce_ue(w,x>>1);hevce_ue(w,0);hevce_ue(w,y>>1);
    }
    hevce_ue(w,depth-8);hevce_ue(w,depth-8);hevce_ue(w,4); // 8-bit POC LSB
    hevce_ordering(w);
    hevce_ue(w,0);hevce_ue(w,2+(ctb==64)); // 8 to 32 (CPU) or 64 (VCN)
    hevce_ue(w,0);hevce_ue(w,3); // transforms from 4 to 32
    // VCN can split a 64x64 tree down to 4x4. The CPU encoder always
    // uses a full-size transform per prediction unit.
    let split=4*(ctb==64);hevce_ue(w,split);hevce_ue(w,split);
    hevce_put(w,(ctb==64)<<2,4); // AMP on VCN, no scaling list, SAO or PCM
    hevce_ue(w,1);hevce_ue(w,1);hevce_ue(w,0); // one negative short-term reference
    hevce_ue(w,0);hevce_put(w,1,1); // delta POC -1, used
    hevce_put(w,0,2);hevce_put(w,1,1); // no long-term or TMVP, strong smoothing
    hevce_put(w,1,1);hevce_vui(w,rate,scale,depth);
    return hevce_put(w,0,1);
}
fn hevce_pps(w,wpp) {
    hevce_ue(w,0);hevce_ue(w,0); // PPS 0, SPS 0
    hevce_put(w,0,7); // independent slice, no extra bits, explicit signs, default init
    hevce_ue(w,0);hevce_ue(w,0);hevce_se(w,0); // one active reference, QP 26
    hevce_put(w,0,3); // no constrained intra, transform skip or CU QP delta
    hevce_se(w,0);hevce_se(w,0); // Cb and Cr QP offsets
    hevce_put(w,wpp,6); // no slice offsets, weights, bypass or tiles, optional WPP
    hevce_put(w,0,4); // no cross-slice, default deblocking, no scaling or list mods
    hevce_ue(w,0); // 4x4 parallel merge region
    return hevce_put(w,0,2); // no header or PPS extensions
}

// 256 bytes of hvcC space, 128 bytes of temporary unescaped storage.
fn hevce_config(w,out,tmp,width,height,rate,scale,level) {
    return hevce_config_depth(w,out,tmp,width,height,rate,scale,level,8);
}
fn hevce_config_depth(w,out,tmp,width,height,rate,scale,level,depth) {
    return hevce_config_ctb(w,out,tmp,width,height,rate,scale,level,depth,32);
}
fn hevce_config_ctb(w,out,tmp,width,height,rate,scale,level,depth,ctb) {
    if (depth!=8 && depth!=10) || (ctb!=32 && ctb!=64) {return 0;}
    store8(out,1);hevce_start(w,out+1,12);hevce_profile(w,level,depth);
    vid_put16(out+13,0xf000);store8(out+15,252);store8(out+16,253);
    vid_put16(out+17,0xf8f8+257*(depth-8));
    let fps=(256*rate+scale/2)/scale;if fps>65535 {fps=0;}
    vid_put16(out+19,fps);store8(out+21,0x4f);store8(out+22,3);
    let p=out+23;let kind=32;
    // Keep the configuration independent of scheduling and CPU affinity.
    let cols=(width+31)>>5;let rows=(height+31)>>5;
    let wpp=ctb==32 && cols>=6 && rows>=2 && cols*rows>=80;
    while kind<=34 {
        hevce_start(w,tmp,128);
        if kind==32 {hevce_vps(w,level,depth);}
        if kind==33 {hevce_sps_ctb(w,level,width,height,rate,scale,depth,ctb);}
        if kind==34 {hevce_pps(w,wpp);}
        let n=hevce_nal(p+5,out+256-p-5,kind,tmp,hevce_align(w));
        if !n {return 0;}
        store8(p,128|kind);vid_put16(p+1,1);vid_put16(p+3,n);
        p=p+5+n;kind=kind+1;
    }
    return p-out;
}
// One prefix SEI with both static HDR10 messages. Mastering-display
// primaries are in G, B, R order in units of 1/50000, luminance in
// 1/10000 cd/m². Content light levels are in whole cd/m².
fn hevce_hdr10_sei(dst,limit,tmp) {
    vid_put16(tmp,0x8918); // mastering_display_colour_volume, 24 bytes
    vid_put16(tmp+2,13250);vid_put16(tmp+4,34500); // P3 green
    vid_put16(tmp+6,7500);vid_put16(tmp+8,3000); // blue
    vid_put16(tmp+10,34000);vid_put16(tmp+12,16000); // red
    vid_put16(tmp+14,15635);vid_put16(tmp+16,16450); // D65
    vid_put32(tmp+18,10000000);vid_put32(tmp+22,50); // 1000 and 0.005 nits
    vid_put16(tmp+26,0x9004); // content_light_level_info, 4 bytes
    vid_put16(tmp+28,1000);vid_put16(tmp+30,400); // MaxCLL and MaxFALL
    store8(tmp+32,128); // rbsp_trailing_bits
    return hevce_nal(dst,limit,39,tmp,33);
}
fn hevce_slice(w,p,cap,poc,qp,count,offsets) {
    hevce_start(w,p,cap);hevce_put(w,1,1);
    if !poc {hevce_put(w,0,1);} // keep previous output on IDR
    hevce_ue(w,0);hevce_ue(w,1+!poc);
    if poc {
        hevce_put(w,poc&255,8);hevce_put(w,1,1); // use SPS short-term set
        hevce_put(w,0,1);hevce_ue(w,0); // default L0 and five merge candidates
    }
    hevce_se(w,qp-26);
    if count {
        // The provisional header (offsets == 0) initializes slice state
        // before encoding. Replace it with actual escaped substream sizes.
        let bits=1;let i=0;
        if offsets {
            while i<count {
                let n=word_high_bit(load64(offsets+8*i)-1)+1;
                if n>bits {bits=n;}
                i=i+1;
            }
        }
        hevce_ue(w,count);hevce_ue(w,bits-1);i=0;
        while i<count {
            let v=0;if offsets {v=load64(offsets+8*i)-1;}
            hevce_put(w,v,bits);i=i+1;
        }
    }
    return hevce_align(w);
}
