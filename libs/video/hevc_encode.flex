// Native progressive HEVC Main (BT.709) and Main 10 (HDR10) encoders.
// Each borrowed MP4 sample has a four-byte big-endian length per NAL.
// The hvcC is stable until close. The packet lasts until the next frame.
import "hevc_enc_headers.flex";
import "hevc_enc_tree.flex";
import "hevc_enc_rows.flex";
import "../io/atomic.flex";

// Handle layout in bytes
//   0 allocation size, 8 reconstruction state, 16 QP, 24 IDR interval,
//  32 next POC, 40 packet length, 48 key, 56 hvcC length,
//  64 RBSP, 72 capacity, 80 packet, 88 capacity, 96 SAD lambda, 104 SSE lambda x16,
// 112 sticky error, 120 reserved for the muxer, 128..383 hvcC,
// 384 header writer, 512..767 Annex B prefix, 768 workers, 776 prefix length,
// 1024..13503 quantized blocks and masks, 13504 motion search, 16384/40960
// 32x32/16x16 branch scratch, then per-picture output buffers.
fn video_hevc_close(e) {
    if e>0 {
        hevce_group_close(load64(e+768));
        hevc_close(load64(e+8));syscall(11,e,load64(e),0,0,0,0);
    }
    return 0;
}
// Zero selects automatically. A positive ceiling includes the caller.
// The syntax and resulting packets are independent of this setting.
fn video_hevc_set_threads(e,limit) {
    if e<=0 || load64(e+112) || limit<0 || limit>12 {return 0;}
    let b=load64(e+8);if !load64(b+400) {return 1;}
    let group=hevce_group_open(b,limit);if !group {return 0;}
    hevce_group_close(load64(e+768));store64(e+768,group);return 1;
}
// A slice carries its own QP delta. Changing it between frames preserves
// the reference chain, the configuration and the last borrowed packet.
fn video_hevc_qp(e,qp) {
    if e<=0 || load64(e+112) || qp<0 || qp>51 {return 0;}
    // SAD and squared error are measured in the original sample units.
    let scale=hevce_scale(qp)<<(hevc_depth(load64(e+8))-8);
    store64(e+16,qp);store64(e+96,1+scale/192);
    store64(e+104,1+scale*scale/2816);
    return 1;
}
// Cache the complete random access prefix once. Each hvcC array header
// and NAL length take five bytes, leaving room for the next start code.
fn hevce_annex_prefix(e,b) {
    let p=e+512;let i=0;
    while i<3 {
        let slot=b+768+16*i;let n=load64(slot+8);
        if p+n+8>e+768 {return 0;}
        bytes_copy(vid_put32(p,1),load64(slot),n);
        p=p+4+n;i=i+1;
    }
    store64(e+776,vid_put32(p,1)-e-512);return 1;
}
fn video_hevc_open(width,height,rate,scale,interval,qp) {
    return hevce_open(width,height,rate,scale,interval,qp,8);
}
fn video_hevc10_open(width,height,rate,scale,interval,qp) {
    return hevce_open(width,height,rate,scale,interval,qp,10);
}
fn hevce_open(width,height,rate,scale,interval,qp,depth) {
    if width<2 || height<2 || width>16384 || height>16384 || ((width|height)&1) ||
       rate<1 || rate>2147483647 || scale<1 || scale>4294967295 ||
       interval<1 || interval>1000000 || qp<0 || qp>51 {return 0;}
    let w=(width+7)&-8;let h=(height+7)&-8;
    if w*h>16777216 {return 0;}
    let level=hevce_level(w,h,rate,scale);if !level {return 0;}
    // Bound every write, including carry propagation, escaping and RBSP
    // padding. Never return a sample larger than the native decoder limit.
    let cap=vid_min(67108864,4*w*h+4096);
    let packet=vid_min(67108864,8+cap+cap/2);
    let total=HEVCE_LOCAL_BYTES+cap+packet+4096;let e=alloc(total);if e<=0 {return 0;}
    let p=e+HEVCE_LOCAL_BYTES;
    store64(e,total);store64(e+24,interval);
    store64(e+64,p);store64(e+72,cap);store64(e+80,p+cap);store64(e+88,packet);
    let len=hevce_config_depth(e+384,e+128,p,width,height,rate,scale,level,depth);
    let b=hevc_open(e+128,len,width,height);if !b {return video_hevc_close(e);}
    store64(e+8,b);store64(e+56,len);video_hevc_qp(e,qp);
    let scratch=hevc_res_scratch(b);
    hevc_res_init(scratch+16896,scratch+18432);
    if !hevce_annex_prefix(e,b) || !video_hevc_set_threads(e,0) {return video_hevc_close(e);}
    return e;
}
fn video_hevc_config(e) {if e<=0 {return 0;}return e+128;}
fn video_hevc_config_size(e) {if e<=0 {return 0;}return load64(e+56);}
fn video_hevc_size(e) {if e<=0 {return 0;}return load64(e+40);}
fn video_hevc_is_key(e) {if !video_hevc_size(e) {return 0;}return load64(e+48);}
fn hevce_frame(e,src,format) {
    if e<=0 || load64(e+112) {return 0;}
    store64(e+40,0);store64(e+112,1);if src<=0 {return 0;}
    let b=load64(e+8);let poc=load64(e+32);let kind=1;
    if !poc {kind=20;} // IDR_N_LP or TRAIL_R
    let p=load64(e+64);let cap=load64(e+72);
    let packet=load64(e+80);let limit=load64(e+88)-4;
    // Keep the prefix SEI in the sample for both MP4 and Annex B.
    // Reserve its bytes before writing the slice or any WPP substream.
    if !poc && hevc_depth(b)==10 {
        let sei=hevce_hdr10_sei(packet+4,limit,p);if !sei || sei+4>=limit {return 0;}
        vid_put32(packet,sei);packet=packet+4+sei;limit=limit-4-sei;
    }
    let entries=load64(b+400)*(load64(b+544)-1);
    let header=hevce_slice(e+384,p,cap,poc,load64(e+16),entries,0);
    // Install reference lists and slice parameters before coding. WPP
    // entry offsets are finalized once all row lengths are known.
    if !hevc_reader(b,p,header) || !hevc_header(b,kind) || !hevc_current(b) {return 0;}
    if !hevce_input(b,src,format) {return 0;}
    let n=0;store64(b+752,load64(b+584));
    if entries {n=hevce_wpp(e,b,poc,kind,packet,limit);}
    else {
        let c=hevce_cabac(b,p+header,cap-header);if !c {return 0;}
        n=hevce_picture(e,b,c);if !n {return 0;}
        n=hevce_nal(packet+4,limit,kind,p,n+header);
    }
    if !n {return 0;}
    n=hevce_pad_depth(packet+4,n,limit,load64(hevc_cabac_mem(b)+48),load64(b+528),hevc_depth(b));
    if !n || !hevc_filter(b) {return 0;}
    hevc_commit(b,kind,0);vid_put32(packet,n);
    store64(e+32,(poc+1)%load64(e+24));store64(e+40,packet+4+n-load64(e+80));
    store64(e+48,!poc);store64(e+112,0);
    return load64(e+80);
}
// Tightly packed, top-down input. RGBA alpha is ignored. Planar input
// contains limited-range Y, Cb and Cr with centred chroma samples.
fn video_hevc_frame(e,rgba) {return hevce_frame(e,rgba,0);}
fn video_hevc_yuv(e,yuv) {return hevce_frame(e,yuv,1);}
// Main 10 only. BT.2020 non-constant luminance, ST 2084, yuv420p10le.
fn video_hevc10_yuv(e,yuv420p10le) {return hevce_frame(e,yuv420p10le,10);}

// Each random access point repeats the static VPS, SPS and PPS. The
// borrowed length-prefixed sample stays intact.
fn video_hevc_write_annexb(e,fd) {
    let count=video_hevc_size(e);if !count || fd<0 {return 0;}
    let p=load64(e+80);let n=4;
    if video_hevc_is_key(e) {n=load64(e+776);}
    while count>=4 {
        let len=vid_u32(p);
        if len<2 || len>count-4 || !file_atomic_write(fd,e+512,n) ||
           !file_atomic_write(fd,p+4,len) {return 0;}
        p=p+4+len;count=count-4-len;n=4;
    }
    return !count;
}
