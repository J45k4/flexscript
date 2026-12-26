import "avc_filter_math.flex";

// Tables 8-16 and 8-17. Entries below index 16 disable filtering.
// Fixed-width decimal fields keep the tables readable in string literals.
fn avc_db_pair(p) {return 10*(load8(p)-48)+load8(p+1)-48;}
fn avc_db_alpha(i) {
    let a="004 004 005 006 007 008 009 010 012 013 015 017 020 022 025 028 032 036 040 045 050 056 063 071 080 090 101 113 127 144 162 182 203 226 255 255";
    let p=a+4*(i-16);
    return 100*(load8(p)-48)+avc_db_pair(p+1);
}
fn avc_db_beta(i) {
    let b="02 02 02 03 03 03 03 04 04 04 06 06 07 07 08 08 09 09 10 10 11 11 12 12 13 13 14 14 15 15 16 16 17 17 18 18";
    return avc_db_pair(b+3*(i-16));
}
fn avc_db_tc(i,bs) {
    let t="00 00 00 00 00 00 00 01 01 01 01 01 01 01 01 01 01 02 02 02 02 03 03 03 04 04 04 05 06 06 07 08 09 10 11 13";
    if bs==2 {t="00 00 00 00 00 01 01 01 01 01 01 01 01 01 01 02 02 02 02 03 03 03 04 04 05 05 06 07 08 08 10 11 12 13 15 17";}
    if bs==3 {t="00 01 01 01 01 01 01 01 01 01 01 02 02 02 02 03 03 03 04 04 04 05 06 06 07 08 09 10 11 13 14 16 18 20 23 25";}
    return avc_db_pair(t+3*(i-16));
}

// d crosses the edge, step advances along it. Each luma segment maps
// to two chroma samples on even-numbered edges.
fn avc_db_segment(q,d,step,qp,alpha,beta,bs,chroma) {
    let ia=qp+alpha;let ib=qp+beta;
    if ia<16 || ib<16 {return 0;}
    if ia>51 {ia=51;}if ib>51 {ib=51;}
    let a=avc_db_alpha(ia);let b=avc_db_beta(ib);
    let tc=0;if bs<4 {tc=avc_db_tc(ia,bs);}
    let n=4>>chroma;
    while n {
        avc_db_line(q-d,q,d,a,b,bs,tc,chroma);
        q=q+step;n=n-1;
    }
    return 0;
}
fn avc_db_edges(y,u,v,cols,mb,meta,mvs,alpha,beta,horizontal,first) {
    let d=1;let step=cols*16;let cd=1;let cs=cols*8;
    let across=1;let along=4;let prev=1;let border=mb%cols==0;
    if horizontal {
        d=cols*16;step=1;cd=cols*8;cs=1;
        across=4;along=1;prev=cols;border=mb<cols;
    }
    if mb-prev<first {border=1;}
    // The internal 4x4 edges of an 8x8 transform are never filtered.
    let inc=1+load8(meta+32*mb+3);let edge=border*inc;
    while edge<4 {
        let p=mb;if !edge {p=mb-prev;}
        let pm=meta+32*p;let qm=meta+32*mb;
        let qp=(load8(pm)+load8(qm)+1)>>1;
        let qpc=(load8(pm+1)+load8(qm+1)+1)>>1;
        let qpr=((load8(pm+31)>>2)+(load8(qm+31)>>2)+1)>>1;
        let k=0;
        // Low-QP edges cannot pass either threshold, regardless of bS.
        let min=alpha;if beta<min {min=beta;}
        if qp+min<16 && qpc+min<16 && qpr+min<16 {k=4;}
        while k<4 {
            let j=edge*across+k*along;
            let i=j-across;if !edge {i=j+3*across;}
            let bs=avc_db_strength(meta,mvs,p,mb,i,j);
            if bs {
                avc_db_segment(y+4*(edge*d+k*step),d,step,qp,alpha,beta,bs,0);
                if !(edge&1) {
                    let off=2*(edge*cd+k*cs);
                    avc_db_segment(u+off,cd,cs,qpc,alpha,beta,bs,1);
                    avc_db_segment(v+off,cd,cs,qpr,alpha,beta,bs,1);
                }
            }
            k=k+1;
        }
        edge=edge+inc;
    }
    return 0;
}
// A later slice never reads an earlier slice's samples for intra
// prediction. Finish each slice in raster order with its own offsets.
fn avc_filter_slice(b,first,end) {
    let cols=load64(b+48);let size=cols*load64(b+56)*256;
    let y=load64(b+176);let u=y+size;let v=u+size/4;
    let meta=load64(b+192);let mvs=load64(b+200);
    let alpha=load64(b+240);let beta=load64(b+248);
    let mb=first;
    if load64(b+232)==0 {first=0;} // also filter across slice boundaries
    while mb<end {
        let row=(mb/cols)*cols;let x=mb%cols;
        let l=y+256*row+16*x;let c=64*row+8*x;
        avc_db_edges(l,u+c,v+c,cols,mb,meta,mvs,alpha,beta,0,first);
        avc_db_edges(l,u+c,v+c,cols,mb,meta,mvs,alpha,beta,1,first);
        mb=mb+1;
    }
    return 1;
}
