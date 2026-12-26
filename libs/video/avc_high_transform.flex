// High Profile 8x8 luma transform. Use the transpose of the decoder's
// integer basis, scaled by eight so that both passes are exact. Fold
// normalization and the flat scaling list into reciprocal quantizers.
import "avc_intra_encode.flex";

fn avch_line8(p,s,u0,u1,u2,u3,u4,u5,u6,u7) {
    let a=u0+u7;let b=u1+u6;let c=u2+u5;let d=u3+u4;
    let x=u0-u7;let y=u1-u6;let z=u2-u5;let w=u3-u4;
    store64(p,8*(a+b+c+d));store64(p+s,12*x+10*y+6*z+3*w);
    store64(p+2*s,8*(a-d)+4*(b-c));store64(p+3*s,10*x-3*y-12*z-6*w);
    store64(p+4*s,8*(a-b-c+d));store64(p+5*s,6*x-12*y+3*z+10*w);
    store64(p+6*s,4*(a-d)-8*(b-c));store64(p+7*s,3*x-6*y+10*z-12*w);
    return 0;
}
fn avch_transform8(block,src,dst,s) {
    let i=0;
    while i<8 {
        avch_line8(block+i*64,8,load8(src)-load8(dst),load8(src+1)-load8(dst+1),
                   load8(src+2)-load8(dst+2),load8(src+3)-load8(dst+3),
                   load8(src+4)-load8(dst+4),load8(src+5)-load8(dst+5),
                   load8(src+6)-load8(dst+6),load8(src+7)-load8(dst+7));
        src=src+s;dst=dst+s;i=i+1;
    }
    i=0;
    while i<8 {
        let p=block+i*8;
        avch_line8(p,64,load64(p),load64(p+64),load64(p+128),load64(p+192),
                   load64(p+256),load64(p+320),load64(p+384),load64(p+448));
        i=i+1;
    }
    return 0;
}
fn avch_norm8(i) {
    if i&1 {return 578;}
    if i&2 {return 320;}
    return 512;
}
fn avch_quant_table8(q,qp,weights) {
    let factors=av8_factors(qp);let i=0;
    while i<32 {
        // The inverse divides by 64 at both dequantization and output.
        // The two scaled basis vectors contribute a further factor 64.
        let d=avch_norm8(i)*avch_norm8(i>>3)*av8_scale(factors,0,weights,i);
        store64(q+8*i,((1<<48)+d/2)/d);i=i+1;
    }
    let shift=30+qp/6;let step=1<<shift;
    store64(q+256,shift);store64(q+264,step/4);store64(q+272,step/3);
    store64(q+280,qp);
    return 1;
}
fn avch_quant8(block,q,intra) {
    let shift=load64(q+256);let bias=load64(q+264+intra*8);
    let total=0;let i=0;
    while i<64 {
        let p=block+8*i;let v=load64(p);
        if v {
            let level=avce_quant_one(v,load64(q+8*(i&31)),bias,shift);
            store64(p,level);total=total+(level!=0);
        }
        i=i+1;
    }
    return total;
}

fn avch_pred8(src,dst,s,probable,left,top,right,lambda,work) {
    let best=2;let cost=999999;let mode=0;
    while mode<9 && cost {
        if av8_predict(dst,s,mode,left,top,left && top,right,work+13) {
            let trial=avce_me_sad(src,dst,s,s,8,8,cost)+3*lambda*(probable!=mode);
            if trial<cost {best=mode;cost=trial;}
        }
        mode=mode+1;
    }
    av8_predict(dst,s,best,left,top,left && top,right,work+13);
    return best;
}
fn avch_luma8(b,work,q,m,p,y,delta,col,row,cols,lambda,intra) {
    let s=cols*16;let cbp=0;let i=0;
    while i<4 {
        let dst=y+8*((i&1)+(i>>1)*s);let block=b+256+512*i;
        if intra {
            let probable=avce_predicted_mode(p,4*i,col,row,cols);
            let right=row && (!i || col+1<cols);
            if i>=2 {right=i==2;}
            let mode=avch_pred8(dst+delta,dst,s,probable,col || (i&1),row || (i>>1),
                                right,lambda,work);
            bytes_fill(p+4*i,mode,4);
        }
        avch_transform8(block,dst+delta,dst,s);
        let total=avch_quant8(block,q,intra);
        bytes_fill(m+4+4*i,total,4);
        if total {
            cbp=cbp|(1<<i);
            bytes_copy(work,block,512);
            av8_add(dst,s,work,load64(q+280),b+15968+64*!intra);
        }
        i=i+1;
    }
    return cbp;
}
