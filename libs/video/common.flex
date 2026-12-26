import "../../lib/bytes.flex";

global VIDEO_QTRLE=1;
global VIDEO_RPZA=2;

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
