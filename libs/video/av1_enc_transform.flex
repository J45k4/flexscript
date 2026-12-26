// Separable integer DCT analysis and bit-exact local reconstruction.
// A block record holds its EOB at 0, combined level and DC context at 8,
// and raster-order quantized coefficients at 64. Transform temporaries
// live outside these records, so prediction and skip decisions precede
// entropy coding without retaining the source picture's coefficients.
import "av1_enc_bits.flex";

fn av1e_abs(x) {if x<0 {return 0-x;}return x;}
fn av1e_clip(x) {
    if x<0 {return 0;}
    if x>255 {return 255;}
    return x;
}
fn av1e_round12(v) {return (v+2048)>>12;}
fn av1e_s16(v) {
    if v< -32768 {return -32768;}
    if v>32767 {return 32767;}
    return v;
}

// The two passes keep all twelve fractional bits of each cosine. The
// scaled forward transform has gain 16/n relative to the product of the
// two cosine matrices. Quantization removes the resulting 22 or 23 bits.
fn av1e_fdct4(a,b) {
    let a0=load64(a);let a1=load64(a+8);let a2=load64(a+16);let a3=load64(a+24);
    let s0=a0+a3;let s1=a1+a2;let d0=a0-a3;let d1=a1-a2;
    store64(b,2896*(s0+s1));store64(b+32,3784*d0+1567*d1);
    store64(b+64,2896*(s0-s1));store64(b+96,1567*d0-3784*d1);
    return 1;
}
fn av1e_fdct8(a,b) {
    let s0=load64(a)+load64(a+56);let s1=load64(a+8)+load64(a+48);
    let s2=load64(a+16)+load64(a+40);let s3=load64(a+24)+load64(a+32);
    let d0=load64(a)-load64(a+56);let d1=load64(a+8)-load64(a+48);
    let d2=load64(a+16)-load64(a+40);let d3=load64(a+24)-load64(a+32);
    store64(b,2896*(s0+s1+s2+s3));
    store64(b+128,3784*(s0-s3)+1567*(s1-s2));
    store64(b+256,2896*(s0-s1-s2+s3));
    store64(b+384,1567*(s0-s3)-3784*(s1-s2));
    store64(b+64,4017*d0+3406*d1+2276*d2+799*d3);
    store64(b+192,3406*d0-799*d1-4017*d2-2276*d3);
    store64(b+320,2276*d0-4017*d1+799*d2+3406*d3);
    store64(b+448,799*d0-2276*d1+3406*d2-4017*d3);
    return 1;
}
// Reverse each lifting step from section 7.13.2.10. Apply columns first
// and rows second because the integer lifting steps do not commute.
// At lossless qindex zero, dequantization by four cancels the inverse
// row pre-shift, so these integers are the coded levels directly.
fn av1e_wht(a,b) {
    let x=load64(a)+load64(a+32);let y=load64(a+96)-load64(a+64);
    let half=(x-y)>>1;
    let u=half-load64(a+32);let v=half-load64(a+64);
    store64(b,x-v);store64(b+8,v);store64(b+16,y+u);store64(b+24,u);
    return 1;
}
fn av1e_forward(a,b,n,lossless) {
    let pass=0;
    while pass<2 {
        let i=0;
        while i<n {
            if lossless {av1e_wht(a+8*i,b+32*i);}
            else if n==4 {av1e_fdct4(a+32*i,b+8*i);}
            else {av1e_fdct8(a+64*i,b+8*i);}
            i=i+1;
        }
        let tmp=a;a=b;b=tmp;pass=pass+1;
    }
    return 1;
}

// Exact inverse rotations from AV1 section 7.13. Every stage rounds
// independently. Store transposed so each second-pass input is contiguous.
fn av1e_idct4(a,b,shift) {
    let s0=av1e_round12(2896*(load64(a)+load64(a+16)));
    let s1=av1e_round12(2896*(load64(a)-load64(a+16)));
    let s2=av1e_round12(1567*load64(a+8)-3784*load64(a+24));
    let s3=av1e_round12(3784*load64(a+8)+1567*load64(a+24));
    let bias=(1<<shift)>>1;
    store64(b,(av1e_s16(s0+s3)+bias)>>shift);store64(b+32,(av1e_s16(s1+s2)+bias)>>shift);
    store64(b+64,(av1e_s16(s1-s2)+bias)>>shift);store64(b+96,(av1e_s16(s0-s3)+bias)>>shift);
    return 1;
}
fn av1e_idct8(a,b,shift) {
    let s0=av1e_round12(2896*(load64(a)+load64(a+32)));
    let s1=av1e_round12(2896*(load64(a)-load64(a+32)));
    let s2=av1e_round12(1567*load64(a+16)-3784*load64(a+48));
    let s3=av1e_round12(3784*load64(a+16)+1567*load64(a+48));
    let s4=av1e_round12(799*load64(a+8)-4017*load64(a+56));
    let s5=av1e_round12(3406*load64(a+40)-2276*load64(a+24));
    let s6=av1e_round12(2276*load64(a+40)+3406*load64(a+24));
    let s7=av1e_round12(4017*load64(a+8)+799*load64(a+56));
    let v0=av1e_s16(s0+s3);let v1=av1e_s16(s1+s2);
    let v2=av1e_s16(s1-s2);let v3=av1e_s16(s0-s3);
    let v4=av1e_s16(s4+s5);let v7=av1e_s16(s7+s6);
    let t5=av1e_s16(s4-s5);let t6=av1e_s16(s7-s6);
    let v5=av1e_round12(2896*(t6-t5));
    let v6=av1e_round12(2896*(t6+t5));
    let bias=(1<<shift)>>1;
    store64(b,(av1e_s16(v0+v7)+bias)>>shift);store64(b+64,(av1e_s16(v1+v6)+bias)>>shift);
    store64(b+128,(av1e_s16(v2+v5)+bias)>>shift);store64(b+192,(av1e_s16(v3+v4)+bias)>>shift);
    store64(b+256,(av1e_s16(v3-v4)+bias)>>shift);store64(b+320,(av1e_s16(v2-v5)+bias)>>shift);
    store64(b+384,(av1e_s16(v1-v6)+bias)>>shift);store64(b+448,(av1e_s16(v0-v7)+bias)>>shift);
    return 1;
}
fn av1e_inverse(a,b,n) {
    let pass=0;
    while pass<2 {
        let shift=n==8;if pass {shift=4;}
        let i=0;
        while i<n {
            if n==4 {av1e_idct4(a+32*i,b+8*i,shift);}
            else {av1e_idct8(a+64*i,b+8*i,shift);}
            i=i+1;
        }
        let tmp=a;a=b;b=tmp;pass=pass+1;
    }
    return 1;
}
fn av1e_level_context(total,dc) {
    return vid_min(63,total)|((dc<0)<<6)|((dc>0)<<7);
}
fn av1e_quant(e,t,a,n,lossless) {
    let scan=av1t_scan(e+AV1E_CDF,2+(n==8));
    let step=load64(e+88);let ac=load64(e+96);
    let shift=22+(n==8);
    let total=0;let eob=0;let i=0;
    while i<n*n {
        let offset=load8(scan+i)<<3;
        let v=load64(a+offset);let q=v;
        if !lossless {
            let mag=(av1e_abs(v)+(1<<(shift-1)))>>shift;
            let bias=step>>1;
            if i {bias=(step*3)>>3;}
            q=(mag+bias)/step;
            if v<0 {q=0-q;}
            store64(a+offset,q*step);step=ac;
        }
        store64(t+64+offset,q);
        if q {eob=i+1;total=total+av1e_abs(q);}
        i=i+1;
    }
    store64(t,eob);store64(t+8,av1e_level_context(total,load64(t+64)));
    return eob;
}
// dst contains the prediction on entry. Reconstruct in place so the
// next intra block and the next inter frame see the decoder's samples.
fn av1e_transform(e,t,src,dst,stride,n) {
    let a=e+8192;let b=a+512;let k=0;
    let lossless=!load64(e+80);let nonzero=0;let y=0;
    while y<n {
        let x=0;
        while x<n {
            let pos=y*stride+x;let v=load8(src+pos)-load8(dst+pos);
            store64(a+8*k,v);k=k+1;nonzero=nonzero|v;x=x+1;
        }
        y=y+1;
    }
    if !nonzero {store64(t,0);store64(t+8,0);return 0;}
    av1e_forward(a,b,n,lossless);
    let eob=av1e_quant(e,t,a,n,lossless);
    if !eob {return 0;}
    if lossless {
        y=0;
        while y<n {bytes_copy(dst+y*stride,src+y*stride,n);y=y+1;}
        return eob;
    }
    av1e_inverse(a,b,n);
    y=0;k=0;
    while y<n {
        let x=0;
        while x<n {
            let p=dst+y*stride+x;
            store8(p,av1e_clip(load8(p)+load64(a+8*k)));k=k+1;x=x+1;
        }
        y=y+1;
    }
    return eob;
}
