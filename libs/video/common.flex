import "../../lib/bytes.flex";

global VIDEO_QTRLE=1;
global VIDEO_RPZA=2;
global VIDEO_AVC=3;
global VIDEO_HEVC=4;
global VIDEO_HIGH=6; // AVC High Profile encoder, stored as VIDEO_AVC
global VIDEO_AV1=7;
global VIDEO_HEVC10=8; // HEVC Main 10 HDR10 encoder, stored as VIDEO_HEVC

// Streaming uses per-fragment indexes. The queue counters hold 28 bits.
// 43-bit absolute timestamps can still be multiplied by 768,000 Hz
// and rounded without overflowing a signed 64-bit word.
global VID_STREAM_FRAMES=0x0fffffff;
global VID_STREAM_TICKS=0x7ffffffffff;

fn vid_u16(p) {return (load8(p)<<8)|load8(p+1);}
fn vid_u32(p) {return (vid_u16(p)<<16)|vid_u16(p+2);}
fn vid_put16(p,v) {store8(p,v>>8);store8(p+1,v);return p+2;}
fn vid_put32(p,v) {vid_put16(p,v>>16);return vid_put16(p+2,v);}
fn vid_put64(p,v) {vid_put32(p,v>>32);return vid_put32(p+4,v);}
fn vid_min(a,b) {if a<b {return a;}return b;}

// Maximum packet produced by our encoders. RPZA has a 24-bit chunk length.
fn video_bound(codec,w,h) {
    if w<1 || h<1 || w>16384 || h>16384 || w*h>16777216 {return 0;}
    // One control byte per literal pixel, or two per skipped pixel,
    // plus the initial skip and end marker for each row.
    if codec==VIDEO_QTRLE {return 15+h*(5*w+2);}
    if codec==VIDEO_RPZA {
        let n=4+32*((w+3)/4)*((h+3)/4);
        if n<=16777215 {return n;}
    }
    return 0;
}

// An owned buffer is a pointer and a byte capacity. Grow geometrically
// and keep only the used prefix. A zero prefix discards previous contents.
fn vid_grow(slot,used,need,limit) {
    let size=load64(slot+8);if need>limit {return 0;}
    if need<=size {return 1;}
    let cap=vid_min(4096,limit);if size {cap=size;}
    while cap<need {cap=vid_min(limit,cap*2);}
    let p=alloc(cap);if p<=0 {return 0;}
    if size {bytes_copy(p,load64(slot),used);syscall(11,load64(slot),size,0,0,0,0);}
    store64(slot,p);store64(slot+8,cap);return 1;
}
