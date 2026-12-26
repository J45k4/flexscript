import "webp-match.flex";

// VP8L encoder workspace, in bytes. Nothing is retained in the context.
//     0  bit writer, plane maps, canonical-code scratch
//  1024  five histograms, reused for the corresponding codes
// 12288  code-length histogram and RLE tokens, Huffman heap and parents
// 26624  palette, then color-to-index dictionary at 28672
// 36864  sampled channel histograms for transform selection
// 81920  optional 256-entry color cache
// 98304  temporary bitstream header (including compressed palette)
// 131072 LZ77 dictionary, up to 131072 entries
// 655360 packed ARGB image, transformed in place

fn wple_sub(a,b) {
    let lo=((a&0xff00ff)+0x1000100-(b&0xff00ff))&0xff00ff;
    let hi=(((a>>8)&0xff00ff)+0x1000100-((b>>8)&0xff00ff))&0xff00ff;
    return lo|(hi<<8);
}
fn wple_sub_green(v) {
    return (v&0xff00ff00)|(((v&0xff00ff)+0x1000100-((v>>8)&255)*0x10001)&0xff00ff);
}
fn wple_sample(hist,pixel) {
    let k=0;
    while k<4 {
        let p=hist+k*1024+(pixel&255)*4;
        bytes_store32(p,bytes_load32(p)+1);pixel=pixel>>8;k=k+1;
    }
    return 0;
}

// Approximate sum(count * log2(count)) in Q8, interpolating between powers
// of two. All candidates use exactly the same samples. Higher is better.
fn wple_score(hist,n) {
    let score=0;let i=0;
    while i<n {
        let count=bytes_load32(hist+i*4);
        if count>1 {
            let k=word_high_bit(count);
            score=score+count*((k<<8)+(((count-(1<<k))<<8)>>k));
        }
        i=i+1;
    }
    return score;
}

fn wple_alpha(s,i,pixels,w,h) {
    let src=image_pixels(i)+3;let stride=image_stride(i);
    let hist=s+36864;let step=w*h/4096+1;let at=0;
    while at<w*h {
        let y=at/w;let x=at-y*w;let p=src+y*stride+x*4;
        let k=0;
        while k<4 {
            let v=load8(p);if k {v=v-wp_alpha_predict(p,stride,x,y,k);}
            let bucket=hist+k*1024+(v&255)*4;
            bytes_store32(bucket,bytes_load32(bucket)+1);k=k+1;
        }
        at=at+step;
    }
    let best=-1;let filter=0;let k=0;
    while k<4 {
        let cost=wple_score(hist+k*1024,256);
        if cost>best {best=cost;filter=k;}
        k=k+1;
    }
    let y=0;
    while y<h {
        let x=0;let p=src+y*stride;
        while x<w {
            let v=load8(p);
            if filter {v=v-wp_alpha_predict(p,stride,x,y,filter);}
            bytes_store32(pixels,0xff000000|((v&255)<<8));
            pixels=pixels+4;p=p+4;x=x+1;
        }
        y=y+1;
    }
    return filter;
}
fn wple_raw_alpha(c,i,w,h) {
    let out=im_blob(c,1+w*h,3);if !out {return 0;}
    let p=image_blob_data(out);store8(p,0);p=p+1;
    let y=0;
    while y<h {
        let src=image_pixels(i)+image_stride(i)*y+3;let x=0;
        while x<w {store8(p,load8(src));p=p+1;src=src+4;x=x+1;}
        y=y+1;
    }
    return out;
}

// Each occupied slot stores a complete ARGB value and a one-based index.
// At most 256 of 1024 slots are used, so probing always reaches a free slot.
fn wple_color_slot(s,pixel) {
    let key=((pixel*0x1e35a7bd)>>22)&1023;let map=s+28672;
    let v=load64(map+key*8);
    while v && (v>>16)!=pixel {
        key=(key+1)&1023;v=load64(map+key*8);
    }
    return map+key*8;
}
fn wple_palette(s,pixels,n) {
    let palette=s+26624;let count=0;let end=pixels+n*4;
    while pixels<end {
        let v=bytes_load32(pixels);let slot=wple_color_slot(s,v);
        if !load64(slot) {
            if count==256 {return 0;}
            bytes_store32(palette+count*4,v);count=count+1;
            store64(slot,(v<<16)|count);
        }
        pixels=pixels+4;
    }
    return count;
}
fn wple_indexed(s,pixels,w,h,count) {
    let palette=s+26624;let i=count-1;
    while i {
        let p=palette+i*4;
        bytes_store32(p,wple_sub(bytes_load32(p),bytes_load32(p-4)));
        i=i-1;
    }
    wple_put(s,7,3);wple_put(s,count-1,8);
    wple_header(s,palette,count,1,0,0);wple_tokens(s,palette,count,1,0,1);
    let bits=0;
    if count<=2 {bits=3;}else if count<=4 {bits=2;}else if count<=16 {bits=1;}
    let step=8>>bits;let y=0;let dst=pixels;
    while y<h {
        let x=0;
        while x<w {
            let packed=0;let shift=0;
            while shift<8 && x<w {
                let slot=wple_color_slot(s,bytes_load32(pixels));
                let index=(load64(slot)&65535)-1;
                packed=packed|(index<<shift);
                shift=shift+step;pixels=pixels+4;x=x+1;
            }
            bytes_store32(dst,0xff000000|(packed<<8));dst=dst+4;
        }
        y=y+1;
    }
    return wpl_subsample(w,bits);
}

fn wple_residual(p,stride,x,y,mode) {
    let v=bytes_load32(p);
    if !mode {return v;}
    let pred=0xff000000;
    if !y {if x {pred=bytes_load32(p-4);}}
    else if !x {pred=bytes_load32(p-stride);}
    else {
        pred=wpl_predict(mode,bytes_load32(p-4),bytes_load32(p-stride),bytes_load32(p-stride-4),0);
    }
    return wple_sub(v,pred);
}
fn wple_mode(index) {
    if index==3 {return 7;}if index==4 {return 12;}return index;
}
fn wple_transform(s,pixels,w,h) {
    if w*h<8 {return 0;}
    let hist=s+36864;let step=w*h/4096+1;let at=0;
    while at<w*h {
        let y=at/w;let x=at-y*w;let k=0;
        while k<5 {
            let value=wple_residual(pixels+at*4,w*4,x,y,wple_mode(k));
            wple_sample(hist+k*8192,value);
            wple_sample(hist+k*8192+4096,wple_sub_green(value));
            k=k+1;
        }
        at=at+step;
    }
    let best=-1;let chosen=0;let k=0;
    while k<10 {
        let score=wple_score(hist+k*4096,1024);
        if k>=2 {score=score-36*256/step;}
        if k&1 {score=score-3*256/step;}
        if score>best {best=score;chosen=k;}
        k=k+1;
    }
    if !chosen {return 0;}
    let mode=wple_mode(chosen>>1);
    if mode {
        // A single predictor for all blocks. The transform map is an
        // entropy-coded image with five singletons and no pixel bits.
        wple_put(s,1,3);wple_put(s,7,3);wple_put(s,0,1);
        wple_constant(s,0xff000000|(mode<<8));
    }
    if chosen&1 {wple_put(s,5,3);}
    // Work backwards: every predictor still sees the original neighbors.
    let y=h;
    while y {
        y=y-1;let x=w;
        while x {
            x=x-1;let p=pixels+(y*w+x)*4;
            let value=wple_residual(p,w*4,x,y,mode);
            if chosen&1 {value=wple_sub_green(value);}
            bytes_store32(p,value);
        }
    }
    return 0;
}

fn wple_encode(c,s,i,alpha,transparent) {
    let w=image_width(i);let h=image_height(i);let pixels=s+655360;
    let header=s+98304;store64(s,header);store64(s+8,s+131072);
    wpl_plane(s+64);let k=0;
    while k<120 {store8(s+192+load8(s+64+k),k+1);k=k+1;}
    let filter=0;
    if alpha {filter=wple_alpha(s,i,pixels,w,h);}
    else {
        let dst=pixels;let y=0;
        while y<h {
            let src=image_pixels(i)+y*image_stride(i);let end=src+w*4;
            while src<end {
                bytes_store32(dst,wpl_swap(bytes_load32(src)));src=src+4;dst=dst+4;
            }
            y=y+1;
        }
    }
    let count=wple_palette(s,pixels,w*h);let width=w;let cache=0;let cost=0;
    if count==1 {
        wple_put(s,0,3);wple_constant(s,bytes_load32(pixels));
    }else {
        if count && count*2<=w*h && (!alpha || count<=16) {
            width=wple_indexed(s,pixels,w,h,count);
        }else if !alpha {
            wple_transform(s,pixels,w,h);cache=wple_use_cache(s,pixels,w,h);
        }
        wple_put(s,0,1); // end of transforms
        cost=wple_header(s,pixels,width,h,cache,1);
    }
    let complete=load64(s)-header;
    if complete>32768 {return im_fail(c,"WebP lossless header limit");}
    let length=complete+((load64(s+24)+cost+7)>>3);
    if alpha && length>=w*h {return wple_raw_alpha(c,i,w,h);}
    let prefix=5;if alpha {prefix=1;}
    let out=im_blob(c,prefix+length,3);if !out {return 0;}
    let p=image_blob_data(out);
    if alpha {store8(p,1|(filter<<2));}
    else {
        store8(p,47);bytes_store32(p+1,(w-1)|((h-1)<<14)|(transparent<<28));
    }
    p=p+prefix;
    bytes_copy(p,header,complete);
    store64(s,p+complete);store64(s+8,p+length);
    if count!=1 {wple_tokens(s,pixels,width,h,cache,1);}
    if wple_finish(s)!=p+length {
        image_blob_free(out);return im_fail(c,"Inconsistent WebP lossless output size");
    }
    return out;
}
fn wple_payload(c,i,alpha,transparent) {
    let size=655360+image_width(i)*image_height(i)*4;
    let s=alloc(size);
    if s<=0 {return im_fail(c,"Cannot allocate WebP lossless workspace");}
    let out=wple_encode(c,s,i,alpha,transparent);
    syscall(11,s,size,0,0,0,0);return out;
}
