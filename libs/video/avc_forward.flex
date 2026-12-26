// Forward integer transform and quantization for an 8-bit flat scaling
// matrix. The reconstruction loop uses the same inverse as the decoder.
import "avc.flex";

fn avce_butterfly(p,s,a,b,c,d) {
    let x=a+d;let y=b+c;let u=a-d;let v=b-c;
    store64(p,x+y);store64(p+s,2*u+v);store64(p+2*s,x-y);store64(p+3*s,u-2*v);
    return 0;
}
fn avce_transform(block,src,dst,s) {
    let i=0;
    while i<4 {
        avce_butterfly(block+i*32,8,load8(src)-load8(dst),load8(src+1)-load8(dst+1),
                       load8(src+2)-load8(dst+2),load8(src+3)-load8(dst+3));
        src=src+s;dst=dst+s;i=i+1;
    }
    i=0;
    while i<4 {
        let p=block+i*8;
        avce_butterfly(p,32,load64(p),load64(p+32),load64(p+64),load64(p+96));
        i=i+1;
    }
    return 1;
}

// Reciprocals of the inverse scales. Each odd transform axis adds a
// 4/5 normalization. Keep the QP quotient in the shift for precision.
fn avce_quant_table(q,qp) {
    let i=0;let num=131072;let den=1;
    while i<3 {
        let d=avc_res_scale(qp%6,i)*den;
        store64(q+8*i,(num+d/2)/d);
        num=num*4;den=den*5;i=i+1;
    }
    let shift=15+qp/6;let step=1<<shift;
    store64(q+24,shift);store64(q+32,step*7/32);store64(q+40,step/3);
    store64(q+48,qp);return 1;
}
fn avce_quant_one(v,f,bias,shift) {
    if v<0 {return 0-(((0-v)*f+bias)>>shift);}
    return (v*f+bias)>>shift;
}
fn avce_quant(block,q,intra,ac) {
    let count=0;let i=ac;
    let shift=load64(q+24);let bias=load64(q+32+intra*8);
    while i<16 {
        let v=load64(block+8*i);
        if v {
            let kind=(i&1)+((i>>2)&1);
            let level=avce_quant_one(v,load64(q+8*kind),bias,shift);
            store64(block+8*i,level);count=count+(level!=0);
        }
        i=i+1;
    }
    return count;
}
// The unnormalized 4x4 and 2x2 Hadamards need two and one extra
// quantization bits respectively. Round DC closer to the nearest level.
fn avce_dc(p,n,q) {
    let f=load64(q);let shift=load64(q+24)+1+(n==16);
    let bias=7<<(shift-4);let count=0;let i=0;
    while i<n {
        let level=avce_quant_one(load64(p+8*i),f,bias,shift);
        store64(p+8*i,level);count=count+(level!=0);i=i+1;
    }
    return count;
}
fn avce_chroma_dc(p) {
    let a=load64(p);let b=load64(p+8);let c=load64(p+16);let d=load64(p+24);
    store64(p,a+b+c+d);store64(p+8,a-b+c-d);
    store64(p+16,a+b-c-d);store64(p+24,a-b-c+d);return 1;
}

// Intra16 and inter luma use one prediction for the whole region.
// Keep the transmitted levels intact while deriving reconstructed samples.
fn avce_luma(b,work,q,m,src,dst,s,i16) {
    let coeff=b+256;let dc=coeff+24*128;let pattern=0;let i=0;
    while i<16 {
        let x=avc_bx(i);let y=avc_by(i);let off=4*(y*s+x);
        let block=coeff+128*i;
        avce_transform(block,src+off,dst+off,s);
        if i16 {store64(dc+8*(4*y+x),load64(block));}
        let n=avce_quant(block,q,i16,i16);
        store8(m+4+i,n);
        if n {pattern=pattern|(1<<(i>>2));}
        i=i+1;
    }
    if i16 {
        avc_inverse_square(dc,1);avce_dc(dc,16,q);
        if pattern {pattern=15;}
        bytes_copy(work+24*128,dc,128);
    }
    if pattern || i16 {
        bytes_copy(work,coeff,16*128);
        avc_add_luma(dst,s,work,load64(q+48),i16,b+15872,m+4);
    }
    return pattern;
}
fn avce_chroma(b,work,q,m,src,u,v,s,intra) {
    let coeff=b+256;let pattern=0;let c=0;
    while c<2 {
        let dc=coeff+(25+c)*128;let i=0;
        while i<4 {
            let index=16+4*c+i;let off=4*((i>>1)*(s>>1)+(i&1));
            let block=coeff+index*128;
            avce_transform(block,src+off,u+(v-u)*c+off,s>>1);
            store64(dc+8*i,load64(block));
            let n=avce_quant(block,q,intra,1);
            store8(m+4+index,n);if n {pattern=32;}
            i=i+1;
        }
        avce_chroma_dc(dc);
        if avce_dc(dc,4,q) && !pattern {pattern=16;}
        src=src+v-u;c=c+1;
    }
    if pattern {
        let qp=load64(q+48);
        bytes_copy(work+16*128,coeff+16*128,11*128);
        avc_add_chroma(u,v,s,work,qp,qp,b+15872);
    }
    return pattern;
}
