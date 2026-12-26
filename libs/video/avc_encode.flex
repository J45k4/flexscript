// Native AVC access units for an avc1 track. The encoder owns the output
// packet until the next frame and the configuration until close. Pictures
// are progressive Constrained Baseline, 8-bit 4:2:0, no display reordering.
import "avc_input.flex";
import "avc_rows.flex";

// Encoder, byte offsets
// 0 allocation size, 8 reconstruction state, 16 QP, 24 IDR interval,
// 32 frame index, 40 packet length, 48 IDR, 56 avcC length,
// 64 RBSP, 72 capacity, 80 packet, 88 workers, 96/104 lambdas, 112 error,
// 120 optional muxer, 128 avcC, 384/448 quantizers, 512 writer, 4608 inverse scratch,
// 8064 motion differences, 8192 search scratch, 16384 best mode, 18432 data.
fn video_h264_close(e) {
    if e>0 {
        avce_workers_close(load64(e+88));avc_close(load64(e+8));
        syscall(11,e,load64(e),0,0,0,0);
    }
    return 0;
}
// Set a ceiling, including the caller. Zero restores automatic selection.
// The same setting works on a video_mp4_open handle between frame calls.
fn video_h264_set_threads(e,limit) {
    if e<=0 || limit<0 || limit>12 {return 0;}
    let b=load64(e+8);avce_workers_close(load64(e+88));
    store64(e+88,avce_workers_open(load64(b+48),load64(b+56),limit));return 1;
}
// Between pictures, update every QP-dependent encoder decision together.
// The slice header carries the new QP. Parameter sets remain unchanged.
fn video_h264_qp(e,qp) {
    if e<=0 || load64(e+112) || qp<0 || qp>51 {return 0;}
    store64(e+16,qp);store64(e+96,avce_me_lambda(qp));
    let step=avc_res_scale(qp,0);store64(e+104,(step*step+4)>>3);
    avce_quant_table(e+384,qp);avce_quant_table(e+448,avc_chroma_qp(qp));
    return 1;
}
fn video_h264_open(width,height,rate,scale,interval,qp) {
    if width<2 || height<2 || width>16384 || height>16384 || ((width|height)&1) ||
       rate<1 || rate>2147483647 || scale<1 || scale>4294967295 ||
       interval<1 || interval>1000000 || qp<0 || qp>51 {return 0;}
    let cols=(width+15)>>4;let rows=(height+15)>>4;
    if cols*rows>65536 {return 0;}
    let level=avce_level_idc(cols,rows,rate,scale);if !level {return 0;}
    // PCM bounds a committed macroblock to 384 bytes plus alignment and
    // syntax. Leave space for a dense trial and emulation prevention.
    let cap=400*cols*rows+4096;let total=18432+cap+8+3*cap/2;
    let e=alloc(total);if e<=0 {return 0;}
    store64(e,total);store64(e+24,interval);
    let rbsp=e+18432;store64(e+64,rbsp);store64(e+72,cap);store64(e+80,rbsp+cap);
    let w=e+512;avce_codes(w);
    let n=avce_config(w,e+128,rbsp,width,height,rate,scale,level);
    let b=avc_open(e+128,n,width,height);if !b {return video_h264_close(e);}
    store64(e+8,b);store64(e+56,n);
    video_h264_qp(e,qp);
    video_h264_set_threads(e,0);
    return e;
}
fn video_h264_config(e) {if e<=0 {return 0;}return e+128;}
fn video_h264_config_size(e) {if e<=0 {return 0;}return load64(e+56);}
fn video_h264_size(e) {if e<=0 {return 0;}return load64(e+40);}
fn video_h264_is_key(e) {if !video_h264_size(e) {return 0;}return load64(e+48);}

fn avce_frame(e,src,planar) {
    if e<=0 || load64(e+112) {return 0;}
    store64(e+40,0);store64(e+112,1);if src<=0 {return 0;}
    let b=load64(e+8);let cols=load64(b+48);let rows=load64(b+56);let count=cols*rows;
    let index=load64(e+32);let interval=load64(e+24);let num=index%interval;
    let nal=101;
    if num {
        bytes_copy(b+6144,load64(b+3736),32);store64(b+3728,1);nal=65;
    }
    store64(e+48,!num);
    avce_input(b,src,planar);
    bytes_fill(load64(b+192),0,32*count);bytes_fill(load64(b+200),0,384*count);
    bytes_fill(load64(b+208),2,16*count);
    if !avce_rows(e,b,cols,rows) {return 0;}
    let w=avce_start(e+512,load64(e+64),load64(e+72));
    if !avce_slice_header(w,num,index/interval,load64(e+16)) {return 0;}
    let bytes=avce_assemble(w,load64(e+64)+4096,count,!num);if !bytes {return 0;}
    let packet=load64(e+80);let n=avce_nal(packet+4,nal,load64(e+64),bytes);
    vid_put32(packet,n);
    // Future motion must see the decoder's filtered reference, including
    // the padded edges, not the unquantized source.
    avc_filter_slice(b,0,count);avc_finish_picture(b,nal);
    store64(e+32,index+1);store64(e+40,n+4);store64(e+112,0);
    return packet;
}
// Tightly packed, top-down buffers. Alpha is ignored. YUV input is
// limited-range BT.709 with centred chroma, planes Y, Cb, Cr.
fn video_h264_frame(e,rgba) {return avce_frame(e,rgba,0);}
fn video_h264_yuv(e,yuv) {return avce_frame(e,yuv,1);}
