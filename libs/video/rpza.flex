// Apple Video (RPZA). Blocks are 4x4 RGB555, with two-bit selectors
// ordered from the high bits down. Clip padded borders on output.
import "common.flex";

fn vid_555(p) {
    return ((load8(p)>>3)<<10)|((load8(p+1)>>3)<<5)|(load8(p+2)>>3);
}
fn vid_expand(c) {
    let v=((c>>10)&31)|((c&992)<<3)|((c&31)<<16);
    return 0xff000000|(v<<3)|((v>>2)&0x070707);
}
fn vid_mix(a,b) {return (11*a+21*b)>>5;}
fn vid_between(a,b) {
    return (vid_mix(a>>10,b>>10)<<10)|(vid_mix((a>>5)&31,(b>>5)&31)<<5)|vid_mix(a&31,b&31);
}
fn vid_palette(p,a,b) {
    store64(p,b);store64(p+8,vid_between(a,b));
    store64(p+16,vid_between(b,a));store64(p+24,a);return p;
}
fn vid_distance(a,b) {
    let x=(a>>10)-(b>>10);let y=((a>>5)&31)-((b>>5)&31);let z=(a&31)-(b&31);
    return x*x+y*y+z*z;
}
fn vid_farthest(block,c) {
    let best=0;let color=c;let i=0;
    while i<128 {
        let v=load64(block+i);let d=vid_distance(v,c);
        if d>best {best=d;color=v;}
        i=i+8;
    }
    return color;
}
// Return -1 when any pixel is too far from the palette. Raw blocks
// then retain all five bits per channel, including fine coloured detail.
fn vid_select(block,palette) {
    let mask=0;let i=0;
    while i<128 {
        let c=load64(block+i);let best=7;let index=0;let j=0;
        while j<4 {
            let d=vid_distance(c,load64(palette+8*j));
            if d<best {best=d;index=j;}
            j=j+1;
        }
        if best==7 {return -1;}
        mask=(mask<<2)|index;i=i+8;
    }
    return mask;
}
fn vid_rpza_encode(w,h,src,prev,out) {
    let block=alloc(160);if block<=0 {return 0;}
    let p=out+4;let token=0;let by=0;
    while by<h {
        let bx=0;
        while bx<w {
            let same=prev!=0;let solid=1;let i=0;
            while i<16 {
                let x=vid_min(w-1,bx+(i&3));let y=vid_min(h-1,by+(i>>2));
                let at=(y*w+x)*4;let v=vid_555(src+at);
                store64(block+8*i,v);
                if v!=load64(block) {solid=0;}
                if same && v!=vid_555(prev+at) {same=0;}
                i=i+1;
            }
            if same || solid {
                let op=160;if same {op=128;}
                if token && (load8(token)&224)==op && (load8(token)&31)<31 &&
                   (same || vid_u16(token+1)==load64(block)) {
                    store8(token,load8(token)+1);
                }else {
                    token=p;store8(p,op);p=p+1;
                    if !same {p=vid_put16(p,load64(block));}
                }
            }else {
                token=0;
                let a=vid_farthest(block,load64(block));let b=vid_farthest(block,a);
                let mask=vid_select(block,vid_palette(block+128,a,b));
                if mask>=0 {
                    // A set high bit on the second colour signals a single palette block.
                    p=vid_put16(p,a);p=vid_put16(p,b|32768);p=vid_put32(p,mask);
                }else {
                    i=0;while i<128 {p=vid_put16(p,load64(block+i));i=i+8;}
                }
            }
            bx=bx+4;
        }
        by=by+4;
    }
    syscall(11,block,160,0,0,0,0);
    let n=p-out;vid_put32(out,0xe1000000|n);return n;
}
fn vid_rpza_blocks(w,h,p,stop,prev,out,palette) {
    let cols=(w+3)/4;let blocks=cols*((h+3)/4);let k=0;
    while k<blocks {
        if p>=stop {return 0;}
        let op=load8(p)&224;let count=(load8(p)&31)+1;
        if op<128 {
            if stop-p<4 {return 0;}
            count=1;op=0;if load8(p+2)&128 {op=192;}
        }else {p=p+1;}
        if count>blocks-k {return 0;}
        if op==128 {
            if !prev {return 0;}
            k=k+count;
        }else {
            let color=0;
            if op==160 {
                if stop-p<2 {return 0;}
                color=vid_u16(p);p=p+2;
            }else if op==192 {
                if stop-p<4+count*4 {return 0;}
                vid_palette(palette,vid_u16(p)&32767,vid_u16(p+2)&32767);p=p+4;
            }else if op || stop-p<32 {return 0;}
            while count {
                let bx=(k%cols)*4;let by=(k/cols)*4;let mask=0;
                if op==192 {mask=vid_u32(p);p=p+4;}
                let i=0;
                while i<16 {
                    if !op {color=vid_u16(p);p=p+2;}
                    else if op==192 {color=load64(palette+8*((mask>>(30-2*i))&3));}
                    let x=bx+(i&3);let y=by+(i>>2);
                    if x<w && y<h {bytes_store32(out+4*(y*w+x),vid_expand(color));}
                    i=i+1;
                }
                k=k+1;count=count-1;
            }
        }
    }
    return p==stop;
}
fn vid_rpza_decode(w,h,src,n,prev,out) {
    if n<5 || n>16777215 || vid_u32(src)!=(0xe1000000|n) {return 0;}
    let palette=alloc(32);if palette<=0 {return 0;}
    if prev {bytes_copy(out,prev,w*h*4);}
    let ok=vid_rpza_blocks(w,h,src+4,src+n,prev,out,palette);
    syscall(11,palette,32,0,0,0,0);return ok;
}
