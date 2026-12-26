import "../../lib/bytes.flex";

// H.264 section 8.7, progressive 8-bit 4:2:0 with short-term references.
fn avc_db_abs(x) {if x<0 {return 0-x;}return x;}
fn avc_db_clip(x,lo,hi) {if x<lo {return lo;}if x>hi {return hi;}return x;}

// Raster to luma4x4BlkIdx swaps the high bit of x with the low bit of y.
fn avc_db_scan(k) {return (k&9)|((k&2)<<1)|((k&4)>>1);}
fn avc_db_nonzero(m,k) {
    let i=avc_db_scan(k);
    if load8(m+3) {return bytes_load32(m+4+(i&12))!=0;}
    return load8(m+4+i);
}
// Each cell is present here. Compare the picture ID and the two signed
// 16-bit components in each 12-byte list record (see avc_motion.flex).
// A B boundary can pair references in either order. The same DPB
// picture can appear with multiple list indices and different weights.
fn avc_db_match(s,t,a,d) {
    let x=load64(s+12*a);let y=load64(t+12*d);
    let diff=x^y;
    if diff&0xff00 {return 0;}
    if !(diff&0xffffffff0000) {return 1;}
    let dx=((x<<32)>>48)-((y<<32)>>48);let dy=((x<<16)>>48)-((y<<16)>>48);
    return avc_db_abs(dx)<4 && avc_db_abs(dy)<4;
}
fn avc_db_strength(meta,mvs,p,q,i,j) {
    let a=meta+p*32;let b=meta+q*32;
    if load8(a+2) || load8(b+2) {if p!=q {return 4;}return 3;}
    if avc_db_nonzero(a,i) || avc_db_nonzero(b,j) {return 2;}
    let s=mvs+24*(16*p+i);let t=mvs+24*(16*q+j);
    if avc_db_match(s,t,0,0) && avc_db_match(s,t,1,1) {return 0;}
    if avc_db_match(s,t,0,1) && avc_db_match(s,t,1,0) {return 0;}
    return 1;
}

// Filter one side of a bS=4 boundary, with d pointing away from the edge.
// Both calls receive the original four central samples.
fn avc_db_side(ptr,d,p0,p1,q0,q1,wide,beta) {
    if wide {
        let p2=load8(ptr+2*d);
        if avc_db_abs(p2-p0)<beta {
            let p3=load8(ptr+3*d);
            store8(ptr,(p2+2*p1+2*p0+2*q0+q1+4)>>3);
            store8(ptr+d,(p2+p1+p0+q0+2)>>2);
            store8(ptr+2*d,(2*p3+3*p2+p1+p0+q0+4)>>3);
            return 0;
        }
    }
    store8(ptr,(2*p1+p0+q1+2)>>2);
    return 0;
}
// p and q point to the nearest sample on each side. The RDNA pass may
// keep an already-filtered neighbour in a separate image.
fn avc_db_line(p,q,d,a,b,bs,tc,chroma) {
    let p0=load8(p);let q0=load8(q);
    let gap=avc_db_abs(p0-q0);
    if gap>=a {return 0;}
    let p1=load8(p-d);let q1=load8(q+d);
    if avc_db_abs(p1-p0)>=b || avc_db_abs(q1-q0)>=b {return 0;}
    if bs==4 {
        let wide=!chroma && gap<((a>>2)+2);
        avc_db_side(p,0-d,p0,p1,q0,q1,wide,b);
        avc_db_side(q,d,q0,q1,p0,p1,wide,b);
        return 0;
    }
    let limit=tc+chroma;
    if !chroma {
        let mid=(p0+q0+1)>>1;
        let p2=load8(p-2*d);let q2=load8(q+2*d);
        if avc_db_abs(p2-p0)<b {
            limit=limit+1;
            store8(p-d,p1+avc_db_clip(((p2+mid)>>1)-p1,0-tc,tc));
        }
        if avc_db_abs(q2-q0)<b {
            limit=limit+1;
            store8(q+d,q1+avc_db_clip(((q2+mid)>>1)-q1,0-tc,tc));
        }
    }
    let delta=avc_db_clip((4*(q0-p0)+p1-q1+4)>>3,0-limit,limit);
    store8(p,avc_db_clip(p0+delta,0,255));
    store8(q,avc_db_clip(q0-delta,0,255));
    return 0;
}
