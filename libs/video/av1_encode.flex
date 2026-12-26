// Low-delay AV1 Main, 8-bit 4:2:0 BT.709. One input picture produces
// one borrowed low-overhead AV1 sample. See av1-encoding.md.
import "av1_enc_headers.flex";
import "av1_enc_tree.flex";
import "avc_input.flex";

// 0 mapped bytes, 8/16 visible dimensions, 24/32 padded dimensions,
// 40 interval, 48 index in GOP, 56 sample length, 64 key, 72 error,
// 80 qindex, 88/96 DC/AC scales, 104 av1C length, 112 sample pointer,
// 128 input, 136 reconstruction, 144 previous reconstruction, 152 flags,
// 160 frame payload start, 168 packet end, 176/184 uniform tile spacing,
// 192..216 tile bounds, 224 motion map, 232 coefficient contexts,
// 240 cached CDF group, 248 pan vector, 256 av1C, 384 header writer,
// 448 arithmetic coder, 512..767 MV prediction and search, 984 LAST
// global translation, 992 prior Q,
// 1024 block scratch, 8192 transform scratch, 9216 pan samples,
// 16384 active CDFs, 81920 initial CDFs.
fn video_av1_close(e) {
    if e>0 {syscall(11,e,load64(e),0,0,0,0);}
    return 0;
}
fn video_av1_config(e) {if e<=0 {return 0;}return e+256;}
fn video_av1_config_size(e) {if e<=0 {return 0;}return load64(e+104);}
fn video_av1_size(e) {if e<=0 {return 0;}return load64(e+56);}
fn video_av1_is_key(e) {if !video_av1_size(e) {return 0;}return load64(e+64);}
fn video_av1_qp(e,qp) {
    if e<=0 || load64(e+72) || qp<0 || qp>51 {return 0;}
    let q=0;
    if qp {let k=qp-1;q=1+3*k+k*k/25;}
    let group=1+(q>20)+(q>60)+(q>120);
    if group!=load64(e+240) {
        av1t_cdfs(e+AV1E_DEFAULTS,q);store64(e+240,group);
    }
    store64(e+80,q);store64(e+88,av1t_dc(q));store64(e+96,av1t_ac(q));
    return 1;
}
fn video_av1_open(width,height,rate,scale,interval,qp) {
    if width<2 || height<2 || width>16384 || height>16384 || ((width|height)&1) ||
       rate<1 || rate>2147483647 || scale<1 || scale>4294967295 ||
       interval<1 || interval>1000000 || qp<0 || qp>51 {return 0;}
    let w=(width+7)&-8;let h=(height+7)&-8;
    let area=w*h;if area>16777216 {return 0;}
    let picture=area+area/2;let side=11*(area>>6);
    let limit=vid_min(67108864,4*area+4096);
    let total=AV1E_LOCAL_BYTES+3*picture+side+limit;
    let e=alloc(total);if e<=0 {return 0;}
    store64(e,total);store64(e+8,width);store64(e+16,height);
    store64(e+24,w);store64(e+32,h);store64(e+40,interval);
    let p=e+AV1E_LOCAL_BYTES;
    store64(e+128,p);store64(e+136,p+picture);store64(e+144,p+2*picture);
    p=p+3*picture;
    store64(e+152,p);store64(e+232,p+(area>>6));
    store64(e+224,p+7*(area>>6));
    store64(e+160,p+side+64);store64(e+168,e+total);
    if !video_av1_qp(e,qp) || !av1e_config(e) {return video_av1_close(e);}
    return e;
}
// Share the existing BT.709 conversion and replicated edge padding.
fn av1e_input(e,src,planar) {
    let w=load64(e+8);let h=load64(e+16);
    let stride=load64(e+24);let rows=load64(e+32);
    let area=stride*rows;let dst=load64(e+128);
    if !planar {avce_rgba(src,w,h,dst,stride,area);src=0;}
    avce_plane(dst,src,w,h,stride,rows);
    if src {src=src+w*h;}
    avce_plane(dst+area,src,w/2,h/2,stride/2,rows/2);
    if src {src=src+w*h/4;}
    return avce_plane(dst+area+area/4,src,w/2,h/2,stride/2,rows/2);
}
// Intra prediction uses the coded grid through the last transform.
// Inter prediction clamps the reference to its visible width/height.
fn av1e_extend(e) {
    let w=load64(e+8);let h=load64(e+16);
    if !((w|h)&7) {return 1;}
    let stride=load64(e+24);let rows=load64(e+32);
    let area=stride*rows;let dst=load64(e+136);
    avce_plane(dst,0,w,h,stride,rows);
    avce_plane(dst+area,0,w/2,h/2,stride/2,rows/2);
    return avce_plane(dst+area+area/4,0,w/2,h/2,stride/2,rows/2);
}
fn av1e_frame(e,src,planar) {
    if e<=0 || load64(e+72) {return 0;}
    store64(e+56,0);store64(e+72,1);if src<=0 {return 0;}
    let index=load64(e+48);store64(e+64,!index);
    // Rotate the old source into the active reconstruction slot. The
    // skip decision reads each unchanged region before overwriting it.
    let old=load64(e+128);store64(e+128,load64(e+136));store64(e+136,old);
    av1e_input(e,src,planar);store64(e+248,av1e_pan(e));
    store64(e+984,av1e_global(e));
    let p=load64(e+160);let size=av1e_frame_header(e,p);
    let end=av1e_group(e,p+size);if !end {return 0;}
    av1e_extend(e);store64(e+992,load64(e+80));
    let previous=load64(e+144);
    store64(e+144,load64(e+136));store64(e+136,previous);
    store64(e+48,(index+1)%load64(e+40));store64(e+72,0);
    return av1e_packet(e,end);
}
fn video_av1_frame(e,rgba) {return av1e_frame(e,rgba,0);}
fn video_av1_yuv(e,yuv) {return av1e_frame(e,yuv,1);}
