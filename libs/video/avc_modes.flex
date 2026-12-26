// Mode decisions use reconstructed distortion and the actual CAVLC bit
// count. Each trial starts with the same neighbours and QP.
// Only the winning tile, modes and vectors enter the next prediction.
import "avc_macroblock.flex";

fn avce_sse(a,b,s,n) {
    let v=0;let r=0;
    while r<n {
        let i=0;
        while i<n {
            let d=load8(a+i)-load8(b+i);let x=load8(a+i+1)-load8(b+i+1);
            let f=load8(a+i+2)-load8(b+i+2);let g=load8(a+i+3)-load8(b+i+3);
            v=v+d*d+x*x+f*f+g*g;i=i+4;
        }
        a=a+s;b=b+s;r=r+1;
    }
    return v;
}
fn avce_distortion(y,u,v,s,delta) {
    return avce_sse(y,y+delta,s,16)+avce_sse(u,u+delta,s>>1,8)+avce_sse(v,v+delta,s>>1,8);
}
// Keep the trial's pixels and predictors private. Only the encoded bits
// go into its 400-byte picture record, with a left-aligned final byte.
fn avce_save(best,w,record,m,p,cell,y,u,v,s) {
    bytes_copy(best,m,32);bytes_copy(best+32,p,16);bytes_copy(best+48,cell,384);
    avce_pack(best+432,y,u,v,s);
    let bits=load64(w+8);bytes_store32(record,bits);
    bytes_copy(record+4,load64(w),bits>>3);
    if bits&7 {store8(record+4+(bits>>3),load64(w+24)<<(8-(bits&7)));}
    return 1;
}
fn avce_restore(best,m,p,cell,y,u,v,s) {
    bytes_copy(m,best,32);bytes_copy(p,best+32,16);bytes_copy(cell,best+48,384);
    return avce_unpack(best+432,y,u,v,s);
}
fn avce_mb(e,b,w,index,cols,rows,record) {
    let col=index%cols;let row=index/cols;let s=16*cols;let area=s*16*rows;
    let frame=load64(b+176);let delta=load64(b+184)-frame;
    let y=frame+16*(row*s+col);let u=frame+area+8*(row*(s>>1)+col);let v=u+area/4;
    let m=load64(b+192)+32*index;let p=load64(b+208)+16*index;
    let cell=load64(b+200)+384*index;
    let key=load64(e+48);let skip=0;let mode=6;
    if !key {
        skip=avc_mv_predict(b,cols,col*4,row*4,4,4,0,1,1);
        mode=0;
    }
    let lambda=load64(e+96);let lambda2=load64(e+104);
    let best=e+16384;let cost=3090*lambda2;let saved=0;
    let qpc=load64(e+496);let work=e+4608;
    let split=0;let refresh=key;
    while mode>=0 {
        let t=mode;let intra=t>=5;let cbp=0;let chroma=0;
        store8(m,load64(e+16));store8(m+1,qpc);store8(m+2,intra);store8(m+30,4*(t==6));
        if intra {
            if t==5 {
                // Intra4 follows Intra16 and changes only luma. Keep the
                // same chroma samples, levels, mode and nonzero counts.
                cbp=avce_intra4(b,work,e+384,m,p,y+delta,y,col,row,cols,lambda);
                cbp=cbp|(load8(m+28)&48);
            }else {
                avc_mv_intra(load64(b+200),col,row,cols);
                chroma=avce_pred8(u+delta,u,v,s>>1,col,row);
                t=t+avce_pred16(y+delta,y,s,col,row);
                cbp=avce_luma(b,work,e+384,m,y+delta,y,s,1);
            }
        }else {
            let sad=avce_motion(e,b,col,row,cols,rows,cell,t,skip);
            if !t {
                // Refine motion at object boundaries. Also consider fresh
                // intra prediction when even a whole-block search is poor.
                split=sad>256+96*lambda;
                refresh=sad>640+128*lambda;
            }
            if !avc_inter(b,col,row,cols,rows,y,u,v) {return 0;}
            if sad {cbp=avce_luma(b,work,e+384,m,y+delta,y,s,0);}
            else {bytes_fill(m+4,0,16);}
        }
        if t!=5 {
            if !intra && !avce_me_sad(u,u+delta,s>>1,s>>1,8,8,1) &&
               !avce_me_sad(v,v+delta,s>>1,s>>1,8,8,1) {
                bytes_fill(m+20,0,8);
            }else {cbp=cbp|avce_chroma(b,work,e+448,m,u+delta,u,v,s,intra);}
            store8(m+31,(qpc<<2)|chroma);
        }
        store8(m+28,cbp);
        if !mode && !cbp && (load64(cell)&0xffffffff0000)==(skip&0xffffffff0000) {
            store8(m+30,1);bytes_store32(record,0);return 1;
        }
        if avce_syntax(e,b,w,m,p,col,row,cols,t,cbp) {
            let rate=load64(w+8)*lambda2;
            if rate<cost {
                let score=rate+(avce_distortion(y,u,v,s,delta)<<8);
                if score<cost {
                    saved=avce_save(best,w,record,m,p,cell,y,u,v,s);cost=score;
                }
            }
        }
        store64(w+8,0);store64(w+24,0);store64(w+32,0);
        if mode<3 && split {mode=mode+1;}
        else if mode<5 && refresh {mode=6;}
        else if mode==6 && cost>16*lambda2 {mode=5;}
        else {mode= -1;}
    }
    if !saved {return avce_pcm(b,record,m,p,col,row,cols,y,u,v,delta);}
    return avce_restore(best,m,p,cell,y,u,v,s);
}
