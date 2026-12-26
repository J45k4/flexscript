// Choose directional predictors using the reconstructed top and left
// edges. Four-by-four intra must reconstruct in block order, before
// predicting the next block. Neither the source nor a filtered edge is
// a valid substitute for those neighbours.
import "avc_forward.flex";
import "avc_search.flex";

fn avce_sad(src,p,s,n,limit) {
    if n!=4 {return avce_me_sad(src,p,s,s,n,n,limit);}
    let first=avce_me_sad8(bytes_load32(src)|(bytes_load32(src+s)<<32),
                           bytes_load32(p)|(bytes_load32(p+s)<<32));
    if first>=limit {return first;}
    return first+avce_me_sad8(bytes_load32(src+2*s)|(bytes_load32(src+3*s)<<32),
                              bytes_load32(p+2*s)|(bytes_load32(p+3*s)<<32));
}
fn avce_predicted_mode(p,i,col,row,cols) {
    let x=avc_bx(i);let y=avc_by(i);
    if (!x && !col) || (!y && !row) {return 2;}
    let a=0;let d=0;
    if x {a=load8(p+avc_bi(x-1,y));}
    else {a=load8(p-16+avc_bi(3,y));}
    if y {d=load8(p+avc_bi(x,y-1));}
    else {d=load8(p-16*cols+avc_bi(x,3));}
    return vid_min(a,d);
}
fn avce_pred4(src,p,s,probable,left,top,tr,lambda) {
    let best=0;let cost=999999;let mode=0;
    while mode<9 && cost {
        if avc_pred4(p,s,mode,left,top,left && top,tr) {
            let trial=avce_sad(src,p,s,4,cost)+3*lambda*(probable!=mode);
            if trial<cost {best=mode;cost=trial;}
        }
        mode=mode+1;
    }
    avc_pred4(p,s,best,left,top,left && top,tr);return best;
}
fn avce_intra4(b,work,q,m,p,src,dst,col,row,cols,lambda) {
    let pattern=0;let i=0;let s=cols*16;
    while i<16 {
        let x=avc_bx(i);let y=avc_by(i);let off=4*(y*s+x);
        let right=row && (x<3 || col+1<cols);
        if y {right=x<3 && avc_bi(x+1,y-1)<i;}
        let probable=avce_predicted_mode(p,i,col,row,cols);
        let mode=avce_pred4(src+off,dst+off,s,probable,x || col,y || row,right,lambda);
        store8(p+i,mode);
        let block=b+256+128*i;
        avce_transform(block,src+off,dst+off,s);
        let n=avce_quant(block,q,1,0);store8(m+4+i,n);
        if n {
            pattern=pattern|(1<<(i>>2));
            bytes_copy(work,block,128);
            avc_res_add(dst+off,s,work,load64(q+48),0,b+15872);
        }
        i=i+1;
    }
    return pattern;
}
fn avce_pred16(src,y,s,left,top) {
    let cost=999999;let best=2;let mode=0;
    while mode<4 && cost {
        if avc_pred16(y,s,mode,left,top,left && top) {
            let trial=avce_sad(src,y,s,16,cost);
            if trial<cost {best=mode;cost=trial;}
        }
        mode=mode+1;
    }
    avc_pred16(y,s,best,left,top,left && top);
    return best;
}
fn avce_pred8(src,u,v,s,left,top) {
    let cost=999999;let best=0;let mode=0;
    while mode<4 && cost {
        if avc_pred8(u,s,mode,left,top,left && top) {
            let trial=avce_sad(src,u,s,8,cost);
            if trial<cost {
                avc_pred8(v,s,mode,left,top,left && top);
                trial=trial+avce_sad(src+v-u,v,s,8,cost-trial);
                if trial<cost {best=mode;cost=trial;}
            }
        }
        mode=mode+1;
    }
    avc_pred8(u,s,best,left,top,left && top);avc_pred8(v,s,best,left,top,left && top);
    return best;
}
