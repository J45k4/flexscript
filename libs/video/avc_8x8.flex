// H.264 High Profile, frame-coded 8x8 luma blocks with per-list inverse scaling.
import "avc_residual.flex";

fn av8_pair(p) {return 10*(load8(p)-48)+load8(p+1)-48;}
fn avc_scan8(i) {
    let order="00 01 08 16 09 02 03 10 17 24 32 25 18 11 04 05 12 19 26 33 40 48 41 34 27 20 13 06 07 14 21 28 35 42 49 56 57 50 43 36 29 22 15 23 30 37 44 51 58 59 52 45 38 31 39 46 53 60 61 54 47 55 62 63";
    return av8_pair(order+3*i);
}

// 8.3.2. The top and left edges share index zero at the corner.
// Filter each edge from the original samples, repeating missing endpoints.
fn av8_edge(q,dir,p,step,n,prev) {
    let mid=load8(p);if prev<0 {prev=mid;}
    while n {
        let next=mid;if n>1 {next=load8(p+step);}
        q=q+dir;store8(q,(prev+2*mid+next+2)>>2);
        prev=mid;mid=next;p=p+step;n=n-1;
    }
    return mid;
}
fn av8_predict(dst,s,mode,left,top,tl,tr,q) {
    if mode<0 || mode>8 {return 0;}
    // Only fetch the edges used by this direction. DC accepts any subset.
    if mode==0 || mode==3 || mode==7 {if !top {return 0;}left=0;}
    else if mode==1 || mode==8 {if !left {return 0;}top=0;}
    else if mode!=2 && !(top && left && tl) {return 0;}
    let corner=-1;if tl {corner=load8(dst-s-1);}
    if top {
        let n=8;if tr {n=16;}
        let last=av8_edge(q,1,dst-s,1,n,corner);
        // Missing upper-right samples repeat the unfiltered endpoint.
        if !tr {store64(q+9,last*0x0101010101010101);}
        store8(q+17,load8(q+16));
    }
    if left {
        av8_edge(q,-1,dst-1,s,8,corner);
        if mode==8 {
            let i=9;while i<=13 {store8(q-i,load8(q-8));i=i+1;}
        }
    }
    if mode<=2 {
        let row=0;
        if mode==0 {row=load64(q+1);}
        if mode==2 {
            let sum=0;let count=0;let i=1;
            while i<=8 {
                if top {sum=sum+load8(q+i);count=count+1;}
                if left {sum=sum+load8(q-i);count=count+1;}
                i=i+1;
            }
            let dc=128;if count {dc=(sum+count/2)/count;}
            row=dc*0x0101010101010101;
        }
        let r=0;
        while r<8 {
            if mode==1 {row=load8(q-r-1)*0x0101010101010101;}
            store64(dst+r*s,row);r=r+1;
        }
        return 1;
    }
    if mode>=4 && mode<=6 {store8(q,(load8(dst-1)+2*corner+load8(dst-s)+2)>>2);}
    // Transpose both the reference indices and the output for horizontal
    // down/up, which are the mirrors of vertical right/left.
    let dx=1;let dy=s;let dir=1;
    if mode==6 || mode==8 {dx=s;dy=1;dir=-1;mode=mode-1;}
    let y=0;
    while y<8 {
        let x=0;
        while x<8 {
            let k=0;let half=0;
            if mode==3 {k=x+y+2;}
            else if mode==4 {k=x-y;}
            else if mode==5 {
                let z=2*x-y;
                if z<0 {k=z+1;}
                else {k=(z+1)>>1;half=!(z&1);}
            }else {k=x+((y+1)>>1)+1;half=!(y&1);}
            let p=q+k*dir;let v=0;
            if half {v=(load8(p)+load8(p+dir)+1)>>1;}
            else {v=(load8(p-dir)+2*load8(p)+load8(p+dir)+2)>>2;}
            store8(dst+y*dy+x*dx,v);x=x+1;
        }
        y=y+1;
    }
    return 1;
}

// Inverse integer transform of a single row or column. The signed shifts
// in the odd and even parts round toward negative infinity.
fn av8_inverse_line(p,step) {
    return avc_tx8(p,step,load64(p),load64(p+step),load64(p+2*step),load64(p+3*step),
                   load64(p+4*step),load64(p+5*step),load64(p+6*step),load64(p+7*step));
}
// Six normalization factors per QP remainder, biased by '0' as for 4x4.
// Four eight-sample rows give one period of the position classes.
fn av8_factors(qp) {
    return "DBPCIHFCSELJJGZHQOLI]JSQPLcNXVTPjR^["+6*(qp%6);
}
fn av8_scale(factors,shift,weights,i) {
    let kind=load8("03430343315131514525452531513151"+(i&31))-48;
    return ((load8(factors+kind)-48)*load8(weights+i))<<shift;
}
fn av8_add(dst,s,block,qp,weights) {
    let factors=av8_factors(qp);
    let shift=qp/6;let i=0;let ac=0;
    while i<64 {
        let v=load64(block+8*i);
        if v {
            store64(block+8*i,avc_tx_q8(v,av8_scale(factors,shift,weights,i)));
            ac=i;
        }
        i=i+1;
    }
    // A DC-only block produces the same residual at every pixel.
    if ac {
        i=0;while i<8 {av8_inverse_line(block+i*64,8);i=i+1;}
        i=0;while i<8 {av8_inverse_line(block+i*8,64);i=i+1;}
    }else if !load64(block) {return 0;}
    let step=8*(ac!=0);i=0;
    while i<8 {
        avc_tx_add(dst,load64(block));avc_tx_add(dst+1,load64(block+step));
        avc_tx_add(dst+2,load64(block+2*step));avc_tx_add(dst+3,load64(block+3*step));
        avc_tx_add(dst+4,load64(block+4*step));avc_tx_add(dst+5,load64(block+5*step));
        avc_tx_add(dst+6,load64(block+6*step));avc_tx_add(dst+7,load64(block+7*step));
        block=block+8*step;dst=dst+s;i=i+1;
    }
    return 0;
}

// Consume four 64-word coefficient blocks in TL, TR, BL, BR order.
// Each block must be reconstructed before its neighbors use its pixels.
fn avc_reconstruct8(y,s,p,c,qp,left,top,tl,tr,intra,weights,cbp) {
    if qp<0 || qp>51 {return 0;}
    let i=0;
    while i<4 {
        let dst=y+8*((i&1)+(i>>1)*s);let block=c+512*i;
        if intra {
            let l=(i&1) || left;let t=(i>>1) || top;
            let corner=tl;if i {corner=l && t;}
            let right=tr;if !i {right=top;}else if i>=2 {right=i==2;}
            // Borrow four coefficient words for the filtered references
            // at indices -13..17. Restore them before consuming the block.
            let a=load64(block);let b=load64(block+8);
            let d=load64(block+16);let e=load64(block+24);
            let ok=av8_predict(dst,s,load8(p+4*i),l,t,corner,right,block+13);
            store64(block,a);store64(block+8,b);
            store64(block+16,d);store64(block+24,e);
            if !ok {return 0;}
        }
        if cbp&(1<<i) {av8_add(dst,s,block,qp,weights);}
        i=i+1;
    }
    return 1;
}
