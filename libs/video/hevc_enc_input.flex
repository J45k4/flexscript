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
fn hevce_input(b,src,planar) {
    let width=load64(b+32);let height=load64(b+40);
    if !planar {hevce_convert(b,src,width,height);}
    let c=0;
    while c<3 {
        let dst=hevce_src(b,c,0,0);let stride=hevc_stride(b,c);
        let w=width>>(c!=0);let h=height>>(c!=0);
        let y=0;
        while y<h {
            let x=0;
            if planar {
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
            while x<stride {hevc_put16(dst+2*x,load8(dst+2*x-2));x=x+1;}
            dst=dst+2*stride;y=y+1;
        }
        while y<(hevc_height(b)>>(c!=0)) {
            bytes_copy(dst,dst-2*stride,2*stride);dst=dst+2*stride;y=y+1;
        }
        c=c+1;
    }
    return 1;
}

// Eight-bit samples in four independent 16-bit lanes. The extra 256 in
// each lane prevents borrowing. At most 256*255 accumulates in a lane.
fn hevce_sad(a,b,stride,n) {
    let sum=0;let y=0;
    while y<n {
        let i=0;
        while i<2*n {
            let d=(load64(a+i)|0x0100010001000100)-load64(b+i);
            let negative=((d>>8)&0x0001000100010001)^0x0001000100010001;
            sum=sum+(((d&0x00ff00ff00ff00ff)^(negative*255))+negative);
            i=i+8;
        }
        a=a+stride;b=b+stride;y=y+1;
    }
    let pairs=(sum&0x0000ffff0000ffff)+((sum>>16)&0x0000ffff0000ffff);
    return (pairs&0xffffffff)+(pairs>>32);
}
