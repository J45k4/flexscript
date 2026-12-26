// Encoder fields at 0..48 are the owned blob, entropy cursor, pending bits,
// bit count, and three DC predictors. Six 8x8 blocks start at 512, with
// four canonical symbol maps at 6144 and a 4096-byte MCU buffer at 14336.
fn jpeg_append(c,e,src,n) {
    let b=load64(e);let used=load64(b+8);let capacity=load64(b+16);
    if used+n>67108864 {return im_fail(c,"Encoded image exceeds 64 MiB");}
    if used+n>capacity {
        while capacity<used+n {capacity=capacity*2;}
        if capacity>67108864 {capacity=67108864;}
        let next=im_blob(c,capacity,load64(b+24));
        if !next {return 0;}
        bytes_copy(load64(next),load64(b),used);
        image_blob_free(b);store64(e,next);b=next;
    }
    bytes_copy(load64(b)+used,src,n);store64(b+8,used+n);
    return 1;
}
fn jpeg_emit(e,code,width) {
    let bits=(load64(e+16)<<width)|code;let n=load64(e+24)+width;
    let p=load64(e+8);
    while n>=8 {
        n=n-8;let b=(bits>>n)&255;
        store8(p,b);p=p+1;
        if b==255 {store8(p,0);p=p+1;}
    }
    store64(e+8,p);store64(e+16,bits);store64(e+24,n);
    return 0;
}
fn jpeg_emit_value(e,table,run,value) {
    let size=0;
    if value<0 {
        size=word_high_bit(-value)+1;
        value=value+(1<<size)-1;
    }else if value {size=word_high_bit(value)+1;}
    let code=load64(table+((run<<4)|size)*8);
    return jpeg_emit(e,((code>>8)<<size)|value,(code&255)+size);
}
fn jpeg_quantize(v,q) {
    // The biased magnitude is below 2^16 for this 8-bit FDCT. Rounding
    // the reciprocal up adds < 1/65536, smaller than 1/divisor (d <= 2040).
    // The integer quotient is therefore exact, including ties.
    let sign=v>>63;
    let magnitude=((v^sign)-sign)+(q&65535);
    return (((magnitude*(q>>16))>>32)^sign)-sign;
}
fn jpeg_encode_block(e,block,channel,dummy) {
    let chroma=channel!=0;
    let dc=jpeg_codes(e,chroma,0);let ac=jpeg_codes(e,chroma,1);
    if dummy {
        // A whole block beyond the frame can repeat the last DC level.
        jpeg_emit_value(e,dc,0,0);jpeg_emit_value(e,ac,0,0);
        return 0;
    }
    jpeg_fdct(block);
    let q=jpeg_quant(e,chroma);let predictor=e+32+channel*8;
    let level=jpeg_quantize(load64(block),load64(q));
    jpeg_emit_value(e,dc,0,level-load64(predictor));store64(predictor,level);
    let k=1;let run=0;
    while k<64 {
        let value=jpeg_quantize(load64(block+load8(e+256+k)*8),load64(q+k*8));
        if value {
            while run>=16 {jpeg_emit_value(e,ac,15,0);run=run-16;}
            jpeg_emit_value(e,ac,run,value);run=0;
        }else {run=run+1;}
        k=k+1;
    }
    if run {jpeg_emit_value(e,ac,0,0);}
    return 0;
}

// One 4:2:0 MCU. Convert RGB before downsampling, including pixels with
// zero alpha. Extend the edges, average each 2x2 chroma square with
// alternating tie bias and center all three channels at zero.
fn jpeg_load_mcu(e,image,mx,my) {
    let w=image_width(image);let h=image_height(image);let y=0;
    while y<16 {
        let sy=my+y;
        if sy>=h {sy=h-1;}
        let row=image_pixels(image)+sy*image_stride(image);
        let luma=e+512+(y>>3)*1024+(y&7)*64;
        let color=e+2560+(y>>1)*64;
        let x=0;
        while x<16 {
            let sx=mx+x;
            if sx>=w {sx=w-1;}
            let p=row+sx*4;
            let r=load8(p);let g=load8(p+1);let b=load8(p+2);
            let yy=((19595*r+38470*g+7471*b+32768)>>16)-128;
            let cb=(32768*b-11059*r-21709*g+32767)>>16;
            let cr=(32768*r-27439*g-5329*b+32767)>>16;
            store64(luma+(x>>3)*512+(x&7)*8,yy);
            let dest=color+(x>>1)*8;
            if (x|y)&1 {cb=cb+load64(dest);cr=cr+load64(dest+512);}
            if (x&y)&1 {
                let bias=1+((x>>1)&1);
                cb=(cb+bias)>>2;cr=(cr+bias)>>2;
            }
            store64(dest,cb);store64(dest+512,cr);
            x=x+1;
        }
        y=y+1;
    }
    // At the bottom edge extend the last *downsampled* chroma row. For an
    // even image height it averages two real, potentially different rows.
    let rows=(h-my+1)>>1;
    while rows<8 {
        let next=e+2560+rows*64;
        bytes_copy(next,next-64,64);bytes_copy(next+512,next+448,64);
        rows=rows+1;
    }
    return 0;
}
fn jpeg_encode(c,e,image,quality) {
    let w=image_width(image);let h=image_height(image);
    let capacity=4096+w*h/2;
    let b=im_blob(c,capacity,2|(quality<<8));
    if !b {return 0;}
    store64(e,b);
    let data=image_blob_data(b);
    store64(b+8,jpeg_header(e,data,w,h,quality)-data);
    // At most six blocks of 64 symbols, each up to 16 Huffman bits and
    // 11 amplitude bits. Even with byte stuffing one MCU fits in 4096.
    let scratch=e+14336;let y=0;
    while y<h {
        let x=0;
        while x<w {
            store64(e+8,scratch);
            jpeg_load_mcu(e,image,x,y);
            jpeg_encode_block(e,e+512,0,0);
            jpeg_encode_block(e,e+1024,0,x+8>=w);
            jpeg_encode_block(e,e+1536,0,y+8>=h);
            jpeg_encode_block(e,e+2048,0,x+8>=w || y+8>=h);
            jpeg_encode_block(e,e+2560,1,0);
            jpeg_encode_block(e,e+3072,2,0);
            if !jpeg_append(c,e,scratch,load64(e+8)-scratch) {return 0;}
            x=x+16;
        }
        y=y+16;
    }
    store64(e+8,scratch);
    let pad=(-load64(e+24))&7;
    jpeg_emit(e,(1<<pad)-1,pad);
    let end=jpeg_word(load64(e+8),0xffd9);
    return jpeg_append(c,e,scratch,end-scratch);
}
