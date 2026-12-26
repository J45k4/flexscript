// Separable 8-point DCT. Each line uses reflection symmetry and a Q13
// matrix. The coefficients include the rounding of the integer plane
// rotations used by the accurate integer JPEG transform. The inverse uses
// the transpose. Two fractional bits survive the first pass in either
// direction. Intermediate products, including dequantization, use 64 bits.
fn jpeg_fdct_line(p,s,shift) {
    let a=load64(p);let b=load64(p+s);let c=load64(p+2*s);let d=load64(p+3*s);
    let e=load64(p+4*s);let f=load64(p+5*s);let g=load64(p+6*s);let h=load64(p+7*s);
    let u=a+h+d+e;let v=b+g+c+f;
    let x=a+h-d-e;let y=b+g-c-f;
    let r=1<<(shift-1);
    store64(p,    (((u+v)<<13)+r)>>shift);
    store64(p+2*s,(10703*x+4433*y+r)>>shift);
    store64(p+4*s,(((u-v)<<13)+r)>>shift);
    store64(p+6*s,(4433*x-10704*y+r)>>shift);
    a=a-h;b=b-g;c=c-f;d=d-e;
    store64(p+s,  (11363*a+9633*b+6437*c+2260*d+r)>>shift);
    store64(p+3*s,(9633*a-2259*b-11362*c-6436*d+r)>>shift);
    store64(p+5*s,(6437*a-11362*b+2261*c+9633*d+r)>>shift);
    store64(p+7*s,(2260*a-6436*b+9633*c-11363*d+r)>>shift);
    return 0;
}
fn jpeg_fdct(block) {
    let i=0;
    while i<8 {jpeg_fdct_line(block+i*64,8,11);i=i+1;}
    i=0;
    while i<8 {jpeg_fdct_line(block+i*8,64,15);i=i+1;}
    // The remaining factor of eight is removed during quantization.
    return 0;
}

fn jpeg_idct_line(p,s,out) {
    let dc=load64(p);let a=load64(p+s);let b=load64(p+2*s);let c=load64(p+3*s);
    let d=load64(p+4*s);let e=load64(p+5*s);let f=load64(p+6*s);let g=load64(p+7*s);
    if !(a|b|c|d|e|f|g) {
        if out {
            let sample=jpeg_clip(128+((dc+16)>>5));
            store64(out,sample*0x0101010101010101);
        }else if dc {
            dc=dc<<2;
            store64(p,dc);store64(p+s,dc);store64(p+2*s,dc);store64(p+3*s,dc);
            store64(p+4*s,dc);store64(p+5*s,dc);store64(p+6*s,dc);store64(p+7*s,dc);
        }
        return 0;
    }
    let r=1024;
    if out {r=(128<<18)+(1<<17);}
    let u=((dc+d)<<13)+r;let v=((dc-d)<<13)+r;
    let x=10703*b+4433*f;let y=4433*b-10704*f;
    let t0=11363*a+9633*c+6437*e+2260*g;
    let t1=9633*a-2259*c-11362*e-6436*g;
    let t2=6437*a-11362*c+2261*e+9633*g;
    let t3=2260*a-6436*c+9633*e-11363*g;
    if out {
        let s0=(u+x+t0)>>18;let s7=(u+x-t0)>>18;
        let s1=(v+y+t1)>>18;let s6=(v+y-t1)>>18;
        let s2=(v-y+t2)>>18;let s5=(v-y-t2)>>18;
        let s3=(u-x+t3)>>18;let s4=(u-x-t3)>>18;
        // Most rows are entirely in gamut. Test the high bits together.
        if (s0|s1|s2|s3|s4|s5|s6|s7)& -256 {
            s0=jpeg_clip(s0);s1=jpeg_clip(s1);s2=jpeg_clip(s2);s3=jpeg_clip(s3);
            s4=jpeg_clip(s4);s5=jpeg_clip(s5);s6=jpeg_clip(s6);s7=jpeg_clip(s7);
        }
        store8(out,s0);store8(out+1,s1);store8(out+2,s2);store8(out+3,s3);
        store8(out+4,s4);store8(out+5,s5);store8(out+6,s6);store8(out+7,s7);
    }else {
        store64(p,    (u+x+t0)>>11);store64(p+7*s,(u+x-t0)>>11);
        store64(p+s,  (v+y+t1)>>11);store64(p+6*s,(v+y-t1)>>11);
        store64(p+2*s,(v-y+t2)>>11);store64(p+5*s,(v-y-t2)>>11);
        store64(p+3*s,(u-x+t3)>>11);store64(p+4*s,(u-x-t3)>>11);
    }
    return 0;
}
fn jpeg_idct(block,out,stride) {
    let i=0;
    while i<8 {jpeg_idct_line(block+i*8,64,0);i=i+1;}
    i=0;
    while i<8 {jpeg_idct_line(block+i*64,8,out+i*stride);i=i+1;}
    return 0;
}
fn jpeg_dc_block(dc,out,stride) {
    let row=jpeg_clip(128+((dc+4)>>3))*0x0101010101010101;
    let y=0;
    while y<8 {store64(out,row);out=out+stride;y=y+1;}
    return 0;
}
