// Scaled four-point cosine transform. The rows retain 12 fractional
// bits, the columns retain two to delay rounding until quantization.
// VP8 DC is 8*r for a constant residual r (RFC 6386 section 14.4), so
// the value stored here before quantization is 32*r.
fn ivp8e_dct(src,pred,stride,block) {
    let p=block;
    while p<block+128 {
        let x=load8(src)-load8(pred);let y=load8(src+1)-load8(pred+1);
        let z=load8(src+2)-load8(pred+2);let t=load8(src+3)-load8(pred+3);
        let a=x+t;let b=y+z;let c=y-z;let d=x-t;
        store64(p,(a+b)<<12);store64(p+8,5352*d+2217*c);
        store64(p+16,(a-b)<<12);store64(p+24,2217*d-5352*c);
        p=p+32;src=src+stride;pred=pred+stride;
    }
    p=block;
    while p<block+32 {
        let x=load64(p);let y=load64(p+32);let z=load64(p+64);let t=load64(p+96);
        let a=x+t;let b=y+z;let c=y-z;let d=x-t;
        store64(p,(a+b+1024)>>11);store64(p+32,(5352*d+2217*c+4194304)>>23);
        store64(p+64,(a-b+1024)>>11);store64(p+96,(2217*d-5352*c+4194304)>>23);
        p=p+8;
    }
    return 0;
}

// For 16x16 prediction the sixteen luma DC values form a separate Y2
// block. The Walsh basis is symmetric. Forward and inverse differ only
// in normalization and the decoder's specified rounding (section 14.3).
fn ivp8e_walsh(block,shift,bias) {
    let p=block;
    while p<block+32 {
        let a=load64(p)+load64(p+96);let b=load64(p+32)+load64(p+64);
        let c=load64(p+32)-load64(p+64);let d=load64(p)-load64(p+96);
        store64(p,a+b);store64(p+32,d+c);store64(p+64,a-b);store64(p+96,d-c);
        p=p+8;
    }
    p=block;
    while p<block+128 {
        let a=load64(p)+load64(p+24)+bias;let b=load64(p+8)+load64(p+16);
        let c=load64(p+8)-load64(p+16);let d=load64(p)-load64(p+24)+bias;
        store64(p,(a+b)>>shift);store64(p+8,(d+c)>>shift);
        store64(p+16,(a-b)>>shift);store64(p+24,(d-c)>>shift);
        p=p+32;
    }
    return 0;
}
fn ivp8e_clip(x) {
    if x<0 {return 0;}if x>255 {return 255;}return x;
}

// Prediction uses unfiltered reconstructed pixels, even with deblocking
// enabled. Only the bottom row and right column can affect later blocks.
// Match the two integer rounding steps of the normative inverse DCT.
fn ivp8e_edges(block,pred,stride,top,left,has_ac) {
    if !has_ac {
        let dc=(load64(block)+4)>>3;
        let i=0;
        while i<4 {
            store8(top+i,ivp8e_clip(load8(pred+stride*3+i)+dc));
            store8(left+i,ivp8e_clip(load8(pred+stride*i+3)+dc));i=i+1;
        }
        return 0;
    }
    let p=block;
    while p<block+32 {
        let a=load64(p)+load64(p+64);let b=load64(p)-load64(p+64);
        let x=load64(p+32);let y=load64(p+96);
        let c=((x*35468)>>16)-((y*85627)>>16);
        let d=((x*85627)>>16)+((y*35468)>>16);
        store64(p,a+d);store64(p+32,b+c);store64(p+64,b-c);store64(p+96,a-d);
        p=p+8;
    }
    p=block;
    while p<block+128 {
        let a=load64(p)+load64(p+16)+4;
        let x=load64(p+8);let y=load64(p+24);
        let d=((x*85627)>>16)+((y*35468)>>16);
        let last=ivp8e_clip(load8(pred+3)+((a-d)>>3));
        store8(left,last);
        if p==block+96 {
            let b=load64(p)-load64(p+16)+4;
            let c=((x*35468)>>16)-((y*85627)>>16);
            store8(top,ivp8e_clip(load8(pred)+((a+d)>>3)));
            store8(top+1,ivp8e_clip(load8(pred+1)+((b+c)>>3)));
            store8(top+2,ivp8e_clip(load8(pred+2)+((b-c)>>3)));
            store8(top+3,last);
        }
        p=p+32;left=left+1;pred=pred+stride;
    }
    return 0;
}

// Sparse record with one byte for plane, initial entropy context and count,
// then two bytes (4-bit zigzag index and signed 12-bit level) per nonzero.
// The same pass dequantizes for local reconstruction. In type 0 blocks
// coefficient zero was supplied by the inverse Walsh transform.
fn ivp8e_quantize(block,kind,dc,ac,above,left,out,stats) {
    let key=17*(kind*3+load8(above)+load8(left));
    let i=kind==0;let count=0;let error=0;let bits=0;let next=i;
    // Increase the zero threshold for isolated AC values. Their tokens
    // also have to pay for every intervening zero. Steps below use Q2.
    let threshold=(ac*9+3)>>2;
    while i<16 {
        // Raster index of the i-th zigzag position, low nibble first.
        let p=block+(((0xfeb7adc963258410>>(i*4))&15)*8);
        let v=load64(p);let x=v;if x<0 {x=-x;}
        let q=ac;let limit=threshold;
        if !i {q=dc;limit=2*q;}
        else if i>next {
            let run=i-next;if run>6 {run=6;}
            limit=limit+((run*ac)>>3);
        }
        if x<limit {store64(p,0);error=error+x*x;}
        else {
            let level=(x+2*q)/(q*4);
            if level>2047 {level=2047;}
            if stats {
                let diff=x-level*q*4;
                error=error+diff*diff;
                // Approximate run, magnitude and sign cost for mode choice.
                bits=bits+3+2*word_high_bit(level)+i-next;
            }
            next=i+1;
            if v<0 {level=-level;}
            store64(p,level*q);
            let pair=out+1+2*count;
            store8(pair,level);store8(pair+1,(i<<4)|((level>>8)&15));
            count=count+1;
        }
        i=i+1;
    }
    if stats {
        if kind!=1 {error=4*error;}
        store64(stats,load64(stats)+error);store64(stats+8,load64(stats+8)+bits);
    }
    store8(out,key+count);
    store8(above,count!=0);store8(left,count!=0);
    return out+1+2*count;
}
