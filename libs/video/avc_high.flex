// Opt-in native High Profile H.264 packet encoder. Submit display-order
// frames, draining video_high_next to zero after each call and finish.
// Access units have four-byte NAL lengths and arrive in decode order.
import "avc_input.flex";
import "avc_high_headers.flex";
import "avc_high_rows.flex";
import "../io/atomic.flex";

// 0 allocation size, 8 reconstruction state, 16 picture QP, 24 IDR
// interval, 32 inputs accepted, 40 pending pictures, 48 picture kind,
// 56 avcC length, 64 records, 72 RBSP capacity, 80 RBSP, 88 workers,
// 96/104 lambdas, 112 status (-1 failure, 1 finished), 120 B-frame cap,
// 128 avcC, 384/448/512 quantizers, 800 CABAC tables, 1152..17199
// private mode scratch (avc_high_modes.flex), 17408 next input QP,
// 17416 ready count, 17424 drain position, 17432 current descriptor,
// 17440 next DTS, 17536..18111 descriptors, 18432 variable storage.
// Each 64-byte descriptor has independent input and output fields:
// source, QP, PTS, then packet, packet size, packet PTS, DTS and a
// flag indicating a separate allocation for an unusually dense packet.
fn avch_release(e) {
    let p=e+17536;let end=p+64*load64(e+17416);
    while p<end {
        if load64(p+56) {syscall(11,load64(p+24),load64(p+32),0,0,0,0);}
        p=p+64;
    }
    store64(e+17416,0);store64(e+17424,0);store64(e+17432,0);
    return 0;
}
fn video_high_close(e) {
    if e>0 {
        avch_release(e);avce_workers_close(load64(e+88));avc_close(load64(e+8));
        syscall(11,e,load64(e),0,0,0,0);
    }
    return 0;
}
fn video_high_set_threads(e,limit) {
    if e<=0 || limit<0 || limit>12 || load64(e+112) {return 0;}
    let b=load64(e+8);avce_workers_close(load64(e+88));
    store64(e+88,avch_workers_open(load64(b+48),load64(b+56),limit));
    return 1;
}
fn video_high_open(width,height,rate,scale,keyint,qp,bframes) {
    if width<2 || height<2 || width>16384 || height>16384 || ((width|height)&1) ||
       rate<1 || rate>2147483647 || scale<1 || scale>4294967295 ||
       keyint<1 || keyint>1000000 || qp<0 || qp>51 || bframes<0 || bframes>8 {return 0;}
    let cols=(width+15)>>4;let rows=(height+15)>>4;let count=cols*rows;
    if count>65536 {return 0;}
    let level=avce_level_idc(cols,rows,rate,scale);if !level {return 0;}
    if keyint<=2 {bframes=0;}else {bframes=vid_min(bframes,keyint-2);}
    // Keep room for context differences between the row estimates and
    // final slice. The record array doubles as the escaped NAL workspace.
    let cap=640*count+4096;let records=1024*count+8192;
    let total=18432+records+cap+384*count*bframes;
    let e=alloc(total);if e<=0 {return 0;}
    store64(e,total);store64(e+24,keyint);store64(e+120,bframes);store64(e+17408,qp);
    let rbsp=e+18432+records;
    store64(e+64,e+18432);store64(e+72,cap);store64(e+80,rbsp);
    avc_cab_tables(e+800);
    let n=avch_config(e+4096,e+128,rbsp,width,height,rate,scale,level,bframes!=0);
    let b=avc_open(e+128,n,width,height);if !b {return video_high_close(e);}
    store64(e+8,b);store64(e+56,n);
    // Reuse the decoder's output surface for one pending input. The
    // others must survive until both filtered references are available.
    let d=e+17536;store64(d,load64(b+184));let i=0;
    while i<bframes {
        d=d+64;store64(d,rbsp+cap+i*384*count);i=i+1;
    }
    video_high_set_threads(e,0);
    return e;
}
fn video_high_config(e) {if e<=0 {return 0;}return e+128;}
fn video_high_config_size(e) {if e<=0 {return 0;}return load64(e+56);}
fn video_high_qp(e,qp) {
    if e<=0 || qp<0 || qp>51 || load64(e+112) {return 0;}
    store64(e+17408,qp);return 1;
}

fn avch_picture(e,src,dst,kind) {
    let b=load64(e+8);let cols=load64(b+48);let rows=load64(b+56);let count=cols*rows;
    let qp=load64(src+8);let pts=load64(src+16);
    store64(b+184,load64(src));store64(e+16,qp);store64(e+48,kind);
    store64(e+96,avce_me_lambda(qp));
    let step=avc_res_scale(qp,0);store64(e+104,(step*step+4)>>3);
    avce_quant_table(e+384,qp);avce_quant_table(e+448,avc_chroma_qp(qp));
    // Inter trials also compete against the uncoded predictor. Use
    // a matching quarter-step bias for the two transform sizes.
    store64(e+384+32,1<<(load64(e+384+24)-2));
    store64(e+448+32,1<<(load64(e+448+24)-2));
    avch_quant_table8(e+512,qp,b+15968);
    let nal=101;if kind==2 {nal=65;}else if kind==3 {nal=1;}
    let w=avce_start(e+4096,load64(e+80),load64(e+72));
    let header=avch_header(w,b,kind,nal,pts,load64(e+24),qp);if !header {return 0;}
    bytes_fill(load64(b+192),0,32*count);bytes_fill(load64(b+200),0,384*count);
    bytes_fill(load64(b+208),2,16*count);
    if !avch_rows(e,b,cols,rows) {return 0;}
    let bytes=avch_assemble(e,b,cols,count,header);if !bytes {return 0;}
    let packet=load64(e+64);let n=avce_nal(packet+4,nal,load64(e+80),bytes);
    let limit=vid_min(67108860,load64(e+80)-packet-4);
    n=avch_pad(packet+4,n,limit,load64(e+2112+520),count);if !n {return 0;}
    vid_put32(packet,n);n=n+4;
    // This input is no longer needed. Its filtered reconstruction lives
    // in the DPB, so the input surface can hold the borrowed packet.
    let copy=load64(src);store64(dst+56,n>384*count);
    if n>384*count {copy=alloc(n);if copy<=0 {return 0;}}
    bytes_copy(copy,packet,n);
    store64(dst+24,copy);store64(dst+32,n);store64(dst+40,pts);
    store64(dst+48,load64(e+17440));store64(e+17440,load64(e+17440)+1);
    // Disposable pictures are never predictors. Their display-time
    // deblocking is handled by the decoder.
    if kind!=3 {avc_filter_slice(b,0,count);avc_finish_picture(b,nal);}
    return 1;
}
// A closed group ends with an anchor. Send that picture first, then
// the intervening disposable Bs from earliest to latest. A short tail
// uses its last actual input as the P anchor, with no synthetic pictures.
fn avch_group(e) {
    let n=load64(e+40);let first=e+17536;let i=0;
    while i<n {
        let src=first+64*(i-1);let kind=3;
        if !i {
            src=first+64*(n-1);kind=2;
            if !(load64(src+16)%load64(e+24)) {kind=1;}
        }
        if !avch_picture(e,src,first+64*i,kind) {
            store64(e+112,-1);return avch_release(e);
        }
        i=i+1;store64(e+17416,i);
    }
    store64(e+40,0);return 1;
}
fn avch_submit(e,src,planar) {
    if e<=0 || load64(e+112) || load64(e+17424)<load64(e+17416) {return 0;}
    avch_release(e);
    if src<=0 {store64(e+112,-1);return 0;}
    let i=load64(e+32);let pending=load64(e+40);let d=e+17536+64*pending;
    let b=load64(e+8);store64(b+184,load64(d));avce_input(b,src,planar);
    store64(d+8,load64(e+17408));store64(d+16,i);
    store64(e+32,i+1);store64(e+40,pending+1);
    let interval=load64(e+24);let rel=i%interval;
    if !rel || rel+1==interval || pending==load64(e+120) {return avch_group(e);}
    return 1;
}
fn video_high_frame(e,rgba) {return avch_submit(e,rgba,0);}
fn video_high_yuv(e,yuv) {return avch_submit(e,yuv,1);}
fn video_high_finish(e) {
    if e<=0 || load64(e+112)<0 {return 0;}
    if load64(e+112) {return 1;}
    if load64(e+40) && !avch_group(e) {return 0;}
    store64(e+112,1);return 1;
}
fn video_high_next(e) {
    if e<=0 {return 0;}
    let next=load64(e+17424);
    if next>=load64(e+17416) {store64(e+17432,0);return 0;}
    let d=e+17536+64*next;
    store64(e+17432,d);store64(e+17424,next+1);
    return load64(d+24);
}
fn video_high_size(e) {
    if e<=0 || !load64(e+17432) {return 0;}
    return load64(load64(e+17432)+32);
}
fn video_high_pts(e) {
    if !video_high_size(e) {return 0;}return load64(load64(e+17432)+40);
}
fn video_high_dts(e) {
    if !video_high_size(e) {return 0;}return load64(load64(e+17432)+48);
}
fn video_high_is_key(e) {
    if !video_high_size(e) {return 0;}return !(video_high_pts(e)%load64(e+24));
}
fn video_high_write_annexb(e,fd) {
    let n=video_high_size(e);if !n || fd<0 {return 0;}
    let packet=load64(load64(e+17432)+24);
    let prefix=e+4096;let p=prefix;
    if video_high_is_key(e) {
        let cfg=video_high_config(e);
        let sps=vid_u16(cfg+6);let pps=vid_u16(cfg+9+sps);
        bytes_copy(vid_put32(p,1),cfg+8,sps);p=p+4+sps;
        bytes_copy(vid_put32(p,1),cfg+11+sps,pps);p=p+4+pps;
    }
    p=vid_put32(p,1);
    return file_atomic_write(fd,prefix,p-prefix) && file_atomic_write(fd,packet+4,n-4);
}
