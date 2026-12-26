// Colour management for 1000-nit HDR10 masters. Output is tightly packed
// Y, Cb, Cr, with ten significant bits in each little-endian 16-bit word.
import "common.flex";
import "hdr10_color.flex";
import "hdr10_transfer.flex";
import "../compositor/color.flex";

global VIDEO_HDR_SCENE=0;    // three linear Rec.709 Q12 lanes in one word
global VIDEO_HDR_LINEAR=1;   // linear Rec.709 RGBA64LE, 65535 = peak nits
global VIDEO_HDR_SRGB=2;     // sRGB RGBA8, 255 = 203 nits
global VIDEO_HDR_SRGB16=3;   // sRGB RGBA64LE, 65535 = 203 nits
global VH_FORWARD_BYTES=163880;

// Interpolate adjacent sRGB code points in Q30 when building a 16-bit
// lookup table. The film titles use the same transform as the exporter.
fn vh_srgb16_linear(i) {
    let j=i/257;let a=comp__srgb_code(j*2);let b=comp__srgb_code(vid_min(255,j+1)*2);
    return a+((b-a)*(i-j*257)+128)/257;
}
fn video_hdr10_close(v) {if v>0 {syscall(11,v,load64(v),0,0,0,0);}return 0;}
fn video_hdr10_open(w,h,mode,peak) {
    if !video_bound(VIDEO_QTRLE,w,h) || ((w|h)&1) || mode<0 || mode>3 ||
       (mode==VIDEO_HDR_LINEAR && (peak<1 || peak>1000)) || (mode!=VIDEO_HDR_LINEAR && peak) {return 0;}
    let bytes=64+VH_FORWARD_BYTES;
    if mode==VIDEO_HDR_SRGB {bytes=bytes+2048;}
    if mode==VIDEO_HDR_SRGB16 {bytes=bytes+524288;}
    let total=bytes+w*h*3;let v=alloc(total);if v<=0 {return 0;}
    store64(v,total);store64(v+8,w);store64(v+16,h);store64(v+24,mode);
    store64(v+32,peak);store64(v+40,v+bytes);vh_forward_table(v+64);
    if mode>=VIDEO_HDR_SRGB {
        let table=v+64+VH_FORWARD_BYTES;let i=0;
        while table+i*8<v+bytes {
            let f=0;
            if mode==VIDEO_HDR_SRGB16 {f=vh_srgb16_linear(i);}
            else {f=comp__srgb_code(2*i);}
            store64(table+i*8,(203*f+8192)>>14);i=i+1;
        }
    }
    return v;
}
fn vh_convert(v,p,mode) {
    let table=v+64;let linear=table+VH_FORWARD_BYTES;
    if mode==VIDEO_HDR_SRGB {
        return vh_bt2020(table,load64(linear+8*load8(p)),load64(linear+8*load8(p+1)),load64(linear+8*load8(p+2)));
    }
    let c=load64(p);if mode==VIDEO_HDR_SCENE {return vh_scene(table,c);}
    let r=c&65535;let g=(c>>16)&65535;let b=(c>>32)&65535;
    if mode==VIDEO_HDR_LINEAR {
        let peak=load64(v+32)<<16;
        return vh_bt2020(table,(r*peak+32767)/65535,(g*peak+32767)/65535,(b*peak+32767)/65535);
    }
    return vh_bt2020(table,load64(linear+8*r),load64(linear+8*g),load64(linear+8*b));
}
// The result is borrowed until the next conversion or close.
fn video_hdr10_convert(v,src) {
    if v<=0 || src<=0 {return 0;}
    let w=load64(v+8);let h=load64(v+16);let n=w*h;let mode=load64(v+24);
    let stride=8;if mode==VIDEO_HDR_SRGB {stride=4;}
    let dst=load64(v+40);let u=dst+2*n;let y=0;
    while y<h {
        let i=y*w;let end=i+w;
        while i<end {
            let p=src+i*stride;let q=p+w*stride;
            vh_quad(vh_convert(v,p,mode),vh_convert(v,p+stride,mode),
                    vh_convert(v,q,mode),vh_convert(v,q+stride,mode),
                    dst+2*i,w*2,u,u+n/2);
            u=u+2;i=i+2;
        }
        y=y+2;
    }
    return dst;
}
