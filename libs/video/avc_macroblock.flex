// Macroblock syntax for one-reference progressive I/P slices. The encoder
// uses the P-slice type numbers internally (I_4x4 = 5, I_16x16 = 6..29).
import "avc_headers.flex";
import "avc_intra_encode.flex";

fn avce_nonzero(p,n) {
    let count=0;
    while n {count=count+(load64(p)!=0);p=p+8;n=n-1;}
    return count;
}
fn avce_coefficients(w,c,m,col,row,cols,cbp,i16) {
    if i16 {
        let block=c+24*128;
        if !avce_residual(w,avc_nc(m,0,col,row,cols),16,block,avce_nonzero(block,16)) {return 0;}
    }
    let i=0;
    while i<16 {
        if cbp&(1<<(i>>2)) {
            if !avce_residual(w,avc_nc(m,i,col,row,cols),16-i16,c+i*128,load8(m+4+i)) {return 0;}
        }
        i=i+1;
    }
    if cbp&48 {
        let block=c+25*128;
        if !avce_residual(w,-1,4,block,avce_nonzero(block,4)) {return 0;}
        block=block+128;
        if !avce_residual(w,-1,4,block,avce_nonzero(block,4)) {return 0;}
    }
    if cbp&32 {
        while i<24 {
            if !avce_residual(w,avc_nc(m,i,col,row,cols),15,c+i*128,load8(m+4+i)) {return 0;}
            i=i+1;
        }
    }
    return !load64(w+32);
}
fn avce_syntax(e,b,w,m,p,col,row,cols,t,cbp) {
    let intra=t>=5;let i16=t>=6;
    if i16 {t=t+4*(cbp>>4)+12*((cbp&15)!=0);}
    avce_ue(w,t-5*load64(e+48));
    let i=0;
    if !intra {
        if t==3 {avce_put(w,15,4);} // four P_L0_8x8 partitions
        let n=2<<((t&1)+(t>>1));
        while i<n {avce_se(w,load64(e+8064+8*i));i=i+1;}
    }else {
        if !i16 {
            while i<16 {
                let mode=load8(p+i);let pred=avce_predicted_mode(p,i,col,row,cols);
                if mode==pred {avce_put(w,1,1);}
                else {avce_put(w,mode-(mode>pred),4);}
                i=i+1;
            }
        }
        avce_ue(w,load8(m+31)&3);
    }
    if !i16 {avce_ue(w,load8(w+3136+48*intra+cbp));}
    if cbp || i16 {
        avce_se(w,0); // fixed slice QP
        return avce_coefficients(w,b+256,m,col,row,cols,cbp,i16);
    }
    return !load64(w+32);
}

// Resolve each partition in syntax order. Only already-coded vectors may
// be visible to the median predictor, even during a repeated mode trial.
fn avce_motion(e,b,col,row,cols,rows,cell,t,skip) {
    let bw=4-2*(t>=2);let bh=4-2*(t&1);
    let src=load64(b+184);let ref=load64(b+6144);
    let diffs=e+8064;let sad=0;let y=0;
    bytes_fill(cell,0,384);
    while y<4 {
        let x=0;
        while x<4 {
            let px=4*col+x;let py=4*row+y;
            let pred=avc_mv_predict(b,cols,px,py,bw,bh,0,1,0);
            let mv=avce_search(src,ref,16*cols,16*rows,4*px,4*py,4*bw,4*bh,
                               pred,skip,load64(e+16),e+8192);
            store64(diffs,avc_mv_dx(mv)-avc_mv_dx(pred));
            store64(diffs+8,avc_mv_dy(mv)-avc_mv_dy(pred));diffs=diffs+16;
            // All references in this slice have the same picture identity.
            avc_mv_fill(cell+96*y+24*x,0,bw,bh,mv|321);
            sad=sad+load64(e+8192);x=x+bw;
        }
        y=y+bh;
    }
    return sad;
}

// Save only the active 16x16 / 8x8 / 8x8 tile, not a whole reference.
fn avce_pack(dst,y,u,v,s) {
    dst=avc_crop(dst,y,s,16,16);
    dst=avc_crop(dst,u,s>>1,8,8);
    return avc_crop(dst,v,s>>1,8,8);
}
fn avce_unpack(src,y,u,v,s) {
    let c=src+256;let i=0;
    while i<8 {
        store64(y,load64(src));store64(y+8,load64(src+8));
        store64(y+s,load64(src+16));store64(y+s+8,load64(src+24));
        store64(u,load64(c));store64(v,load64(c+64));
        y=y+2*s;u=u+(s>>1);v=v+(s>>1);src=src+32;c=c+8;i=i+1;
    }
    return 1;
}
fn avce_pcm(b,record,m,p,col,row,cols,y,u,v,delta) {
    // PCM byte alignment is only known at final slice assembly.
    bytes_store32(record,65535);let dst=record+4;
    avce_pack(dst,y+delta,u+delta,v+delta,cols*16);
    avce_unpack(dst,y,u,v,cols*16);
    bytes_fill(m,0,32);store8(m+2,1);bytes_fill(m+4,16,24);store8(m+28,47);
    store8(m+29,7);store8(m+30,4);bytes_fill(p,2,16);
    return avc_mv_intra(load64(b+200),col,row,cols);
}
