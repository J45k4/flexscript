// Separable HEVC integer forward transforms. Each pass reads rows,
// overwrites its input with partial butterflies and writes columns.
// For a 2N transform, the even rows are an N-point transform of sums.
// Its odd rows are dot products of differences with the same integer
// cosine weights the decoder uses for inverse transformation.
fn hevce_dct(src,dst,n,shift,weights) {
    let step=8*n;let round=1<<(shift-1);
    while n>4 {
        let half=n>>1;let width=8*half;let end=src+2*width-8;
        let j=0;
        while j<width {
            let a=load64(src+j);let b=load64(end-j);
            store64(src+j,a+b);store64(end-j,a-b);j=j+8;
        }
        let row=weights+width*half;let k=1;
        while k<n {
            let v=round;j=0;
            while j<width {
                v=v+load64(row+j)*load64(end-j)+load64(row+j+8)*load64(end-j-8);
                j=j+16;
            }
            store64(dst+k*step,v>>shift);
            k=k+2;row=row+width;
        }
        n=half;step=step*2;
    }
    let a=load64(src);let b=load64(src+8);let c=load64(src+16);let d=load64(src+24);
    let u=a+d;let v=b+c;let s=a-d;let t=b-c;
    store64(dst,(64*(u+v)+round)>>shift);
    store64(dst+step,(83*s+36*t+round)>>shift);
    store64(dst+2*step,(64*(u-v)+round)>>shift);
    store64(dst+3*step,(36*s-83*t+round)>>shift);
    return 1;
}
fn hevce_pass(src,dst,n,shift,weights) {
    let y=0;
    while y<n {
        hevce_dct(src,dst,n,shift,weights);
        src=src+8*n;dst=dst+8;y=y+1;
    }
    return 1;
}
fn hevce_scale(qp) {return (load8("X]cipx"+qp%6)-48)<<(qp/6);}
// The inverse maps a level to round(level * scale / 2^(lg-1)). The
// bit-depth offset adds 6*(depth-8) to the component QP and depth-8 to
// the inverse shift, cancelling exactly. Use the unoffset QP here.
// Use a fixed-point reciprocal in the forward direction. A narrower
// dead zone on DC preserves low-frequency brightness and colour changes.
fn hevce_quant(p,q,lg,qp,intra,uniform) {
    let n=1<<lg;let scale=hevce_scale(qp);let shift=lg-1;
    let mul=((1<<(24+shift))+(scale>>1))/scale;let round=1<<(shift-1);
    let bias=4194304+intra*1398101;
    let flags=q+8*n*n;bytes_fill(flags,0,n*n/8);
    let i=0;let count=0;let stop=n*n;if uniform {stop=1;}
    while i<stop {
        let v=load64(p+8*i);
        let add=bias;if !i {add=8388608;}
        let level=(hevc_abs(v)*mul+add)>>24;
        if level {
            if v<0 {level=0-level;}
            store64(q+8*i,level);
            let x=i&(n-1);let y=i>>lg;
            let f=flags+2*(((y>>2)<<(lg-2))+(x>>2));
            hevc_put16(f,hevc_get16(f)|(1<<(4*(y&3)+(x&3))));
            v=hevc_clip((level*scale+round)>>shift,-32768,32767);
            count=count+1;
        }else {v=0;}
        store64(p+8*i,v);i=i+1;
    }
    return count;
}
fn hevce_add_dc(dst,stride,n,dc,depth) {
    let shift=14-depth;let max=(1<<depth)-1;
    dc=(((dc+1)>>1)+(1<<(shift-1)))>>shift;
    let y=0;
    while y<n {
        let x=0;
        while x<n {
            hevc_put16(dst+2*x,hevc_clip(hevc_get16(dst+2*x)+dc,0,max));x=x+1;
        }
        dst=dst+stride;y=y+1;
    }
    return 1;
}
// Transform the difference against the predictor in the current picture.
// Reconstruct immediately, before any subsequent intra prediction. A
// constant difference has one exact DCT coefficient, 128*delta for Main
// and 32*delta for Main 10. Only the first forward pass changes scale.
fn hevce_transform(b,q,c,x,y,lg,intra) {
    let p=hevc_res_scratch(b);let weights=p+18432;
    let src=hevce_src(b,c,x,y);let dst=hevc_dst(b,c,x,y);
    let stride=2*hevc_stride(b,c);let n=1<<lg;
    let depth=hevc_depth(b);let max=(1<<depth)-1;
    let delta=hevc_get16(src)-hevc_get16(dst);let same=(delta+1024)*0x0001000100010001;
    let diff=0;let z=p;let row=0;
    while row<n {
        let col=0;let off=row*stride;
        while col<2*n {
            let v=hevce_diff4(src+off+col,dst+off+col);
            diff=diff|(v^same);
            store64(z,(v&2047)-1024);store64(z+8,((v>>16)&2047)-1024);
            store64(z+16,((v>>32)&2047)-1024);store64(z+24,(v>>48)-1024);
            z=z+32;col=col+8;
        }
        row=row+1;
    }
    if !diff {
        if !delta {return 0;}
        store64(p,delta<<(15-depth));
    }else {
        hevce_pass(p,p+8192,n,lg+depth-9,weights);
        hevce_pass(p+8192,p,n,lg+6,weights);
    }
    let qp=load64(b+584);if c {qp=hevc_chroma_qp(qp);}
    let count=hevce_quant(p,q,lg,qp,intra,!diff);
    if !count {return 0;}
    if count==1 && load64(p) {return hevce_add_dc(dst,stride,n,load64(p),depth);}
    hevc_res_pass(p,p+8192,n,0,7,weights);
    hevc_res_pass(p+8192,p,n,0,20-depth,weights);
    row=0;
    while row<n {
        let col=0;
        while col<2*n {
            let v=hevc_get16(dst+col)+load64(p);
            hevc_put16(dst+col,hevc_clip(v,0,max));
            p=p+8;col=col+2;
        }
        dst=dst+stride;row=row+1;
    }
    return 1;
}
