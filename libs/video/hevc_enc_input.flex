// The unfiltered input occupies the decoder's idle output workspace.
// Use the same unsigned 16-bit lanes and strides as prediction so motion
// search and transform routines work directly on both pictures.
fn hevce_src(b,c,x,y) {return hevc_sample(b,load64(b+520),c,x,y);}
fn hevce_luma(rgb) {
    let v=11966*(rgb&255)+40254*((rgb>>8)&255)+4064*((rgb>>16)&255);
    return 16+((v+32768)>>16);
}
// ITU-R BT.709, limited range. Average four RGB triplets before rounding
// each chroma component. The high (alpha) byte never enters the sums.
fn hevce_convert(b,src,w,h) {
    let stride=hevc_width(b);let y=0;
    while y<h {
        let l=hevce_src(b,0,0,y);let cb=hevce_src(b,1,0,y>>1);let cr=hevce_src(b,2,0,y>>1);
        let x=0;
        while x<w {
            let p=src+4*x;let q=p+4*w;
            let a=bytes_load32(p);let d=bytes_load32(p+4);
            let f=bytes_load32(q);let g=bytes_load32(q+4);
            bytes_store32(l+2*x,hevce_luma(a)|(hevce_luma(d)<<16));
            bytes_store32(l+2*(stride+x),hevce_luma(f)|(hevce_luma(g)<<16));
            let rb=(a&0xff00ff)+(d&0xff00ff)+(f&0xff00ff)+(g&0xff00ff);
            let red=rb&65535;let blue=rb>>16;
            let green=((a&0xff00)+(d&0xff00)+(f&0xff00)+(g&0xff00))>>8;
            hevc_put16(cb+x,128+((28784*blue-6596*red-22188*green+131072)>>18));
            hevc_put16(cr+x,128+((28784*red-26145*green-2639*blue+131072)>>18));
            x=x+2;
        }
        src=src+8*w;y=y+2;
    }
    return 1;
}
// Reject mispacked words instead of letting the high bits leak across
// lanes in the parallel SAD and distortion calculations. Allow footroom
// and headroom outside the nominal limited-range codes.
fn hevce_input10(dst,src,w) {
    let x=0;
    while x+4<=w {
        let v=load64(src+2*x);
        if v&0xfc00fc00fc00fc00 {return 0;}
        store64(dst+2*x,v);x=x+4;
    }
    while x<w {
        let v=hevc_get16(src+2*x);if v>1023 {return 0;}
        hevc_put16(dst+2*x,v);x=x+1;
    }
    return 1;
}
// Main retains its RGBA8 (0) and YUV8 (1) selectors. Require the
// explicit 10-bit entry point before reading a buffer as LE16 words.
fn hevce_input(b,src,format) {
    let width=load64(b+32);let height=load64(b+40);
    if hevc_depth(b)==10 {
        if format!=10 {return 0;}
    }else if format!=0 && format!=1 {return 0;}
    if !format {hevce_convert(b,src,width,height);}
    let c=0;
    while c<3 {
        let dst=hevce_src(b,c,0,0);let stride=hevc_stride(b,c);
        let w=width>>(c!=0);let h=height>>(c!=0);
        let y=0;
        while y<h {
            let x=0;
            if format==10 {
                if !hevce_input10(dst,src,w) {return 0;}
                src=src+2*w;
            }else if format {
                while x+4<=w {
                    let v=bytes_load32(src+x);
                    let pairs=(v|(v<<16))&0x0000ffff0000ffff;
                    store64(dst+2*x,(pairs|(pairs<<8))&0x00ff00ff00ff00ff);
                    x=x+4;
                }
                while x<w {hevc_put16(dst+2*x,load8(src+x));x=x+1;}
                src=src+w;
            }
            // Extend only the edges beyond the conformance window.
            x=w;
            while x<stride {hevc_put16(dst+2*x,hevc_get16(dst+2*x-2));x=x+1;}
            dst=dst+2*stride;y=y+1;
        }
        while y<(hevc_height(b)>>(c!=0)) {
            bytes_copy(dst,dst-2*stride,2*stride);dst=dst+2*stride;y=y+1;
        }
        c=c+1;
    }
    return 1;
}

// Four independent 16-bit lanes. Bias each difference by 1024 so it
// cannot borrow. Each result fits in 11 bits, including the bias.
fn hevce_diff4(a,b) {return (load64(a)|0x0400040004000400)-load64(b);}
// Accumulate at most 8 rows of a 32x32 block per batch, which bounds
// each lane by 64*1023 before widening to 32 bits.
fn hevce_sad(a,b,stride,n) {
    let sum=0;let pairs=0;let y=0;
    while y<n {
        let i=0;
        while i<2*n {
            let d=hevce_diff4(a+i,b+i);
            let negative=((d>>10)&0x0001000100010001)^0x0001000100010001;
            sum=sum+(((d&0x03ff03ff03ff03ff)^(negative*1023))+negative);
            i=i+8;
        }
        a=a+stride;b=b+stride;y=y+1;
        if !(y&7) || y==n {
            pairs=pairs+(sum&0x0000ffff0000ffff)+((sum>>16)&0x0000ffff0000ffff);
            sum=0;
        }
    }
    return (pairs&0xffffffff)+(pairs>>32);
}
