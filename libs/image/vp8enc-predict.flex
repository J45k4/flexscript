// BT.601 video range. A source macroblock is stored as Y[16][16],
// U[8][8], V[8][8]. Subsample in RGB before rounding to chroma bytes.
fn ivp8e_y(p) {
    return 16+((16839*(p&255)+33059*((p>>8)&255)+6420*((p>>16)&255)+32768)>>16);
}
fn ivp8e_load(image,x,y,dst) {
    let w=image_width(image)-x;let h=image_height(image)-y;
    if w>16 {w=16;}if h>16 {h=16;}
    let stride=image_stride(image);
    let pixels=image_pixels(image)+stride*y+x*4;
    let alpha=image_has_alpha(image);
    let row=0;
    while row<h {
        let src=pixels+row*stride;let next=src+stride;
        if row+1==h {next=src;}
        let luma=dst+row*16;let uv=dst+256+row*4;
        let col=0;
        while col<w {
            let step=4;if col+1==w {step=0;}
            let a=bytes_load32(src);let b=bytes_load32(src+step);
            let c=bytes_load32(next);let d=bytes_load32(next+step);
            store8(luma+col,ivp8e_y(a));store8(luma+col+1,ivp8e_y(b));
            store8(luma+col+16,ivp8e_y(c));store8(luma+col+17,ivp8e_y(d));
            let r=(a&255)+(b&255)+(c&255)+(d&255);
            let g=((a>>8)&255)+((b>>8)&255)+((c>>8)&255)+((d>>8)&255);
            let blue=((a>>16)&255)+((b>>16)&255)+((c>>16)&255)+((d>>16)&255);
            // Transparent RGB should not bleed into an opaque neighbour.
            // For a completely transparent group keep the ordinary mean.
            if alpha && ((a^b)|(a^c)|(a^d))>>24 {
                let wa=a>>24;let wb=b>>24;let wc=c>>24;let wd=d>>24;
                let sum=wa+wb+wc+wd;
                r=(4*((a&255)*wa+(b&255)*wb+(c&255)*wc+(d&255)*wd)+sum/2)/sum;
                g=(4*(((a>>8)&255)*wa+((b>>8)&255)*wb+((c>>8)&255)*wc+((d>>8)&255)*wd)+sum/2)/sum;
                blue=(4*(((a>>16)&255)*wa+((b>>16)&255)*wb+((c>>16)&255)*wc+((d>>16)&255)*wd)+sum/2)/sum;
            }
            store8(uv+col/2,128+((28800*blue-9719*r-19081*g+131072)>>18));
            store8(uv+64+col/2,128+((28800*r-24116*g-4684*blue+131072)>>18));
            col=col+2;src=src+8;next=next+8;
        }
        if col<16 {
            bytes_fill(luma+col,load8(luma+col-1),16-col);
            bytes_fill(luma+16+col,load8(luma+15+col),16-col);
            bytes_fill(uv+col/2,load8(uv+col/2-1),8-col/2);
            bytes_fill(uv+64+col/2,load8(uv+63+col/2),8-col/2);
        }
        row=row+2;
    }
    // Pad the converted planes independently, including an odd last pair.
    while row<16 {
        let p=dst+row*16;let uv=dst+256+row*4;
        bytes_copy(p,p-16,16);bytes_copy(p+16,p-16,16);
        store64(uv,load64(uv-8));store64(uv+64,load64(uv+56));row=row+2;
    }
    return 0;
}

// Shared 16x16 Y and 8x8 UV predictors (section 12). DC averages only
// available neighbours. The other modes use the fixed border samples.
fn ivp8e_predict(pred,n,above,left,corner,mode,available) {
    let i=0;
    if !mode {
        let sum=0;let count=0;
        if available&1 {
            while i<n {sum=sum+load8(above+i);i=i+1;}
            count=n;
        }
        if available&2 {
            i=0;while i<n {sum=sum+load8(left+i);i=i+1;}
            count=count+n;
        }
        let dc=128;if count {dc=(sum+count/2)/count;}
        bytes_fill(pred,dc,n*n);
    }else if mode==1 {
        while i<n {bytes_copy(pred,above,n);pred=pred+n;i=i+1;}
    }else if mode==2 {
        while i<n {bytes_fill(pred,load8(left+i),n);pred=pred+n;i=i+1;}
    }else {
        while i<n {
            let diff=load8(left+i)-corner;let j=0;
            while j<n {
                store8(pred+j,ivp8e_clip(load8(above+j)+diff));j=j+1;
            }
            pred=pred+n;i=i+1;
        }
    }
    return 0;
}
// Compute eight absolute differences in two groups of four 16-bit
// lanes. A bias of 256 prevents borrow between lanes. A clear ninth bit
// means a negative difference and selects the two's-complement magnitude.
// The caller supplies 16, 128 or 256 pixels, so each lane sums to <=16320.
fn ivp8e_sad(src,pred,n) {
    let end=src+n;let sum=0;
    let mask=0x00ff00ff00ff00ff;let bias=0x0100010001000100;
    while src<end {
        let a=load64(src);let b=load64(pred);
        let x=bias+(a&mask)-(b&mask);let y=bias+((a>>8)&mask)-((b>>8)&mask);
        let negx=((~x)&bias)>>8;let negy=((~y)&bias)>>8;
        sum=sum+(((x^(negx*255))+negx)&mask)+(((y^(negy*255))+negy)&mask);
        src=src+8;pred=pred+8;
    }
    return ((sum*0x0001000100010001)>>48)&65535;
}
fn ivp8e_choose(src,pred,tmp,n,above,left,corner,available,ac) {
    let mode=0;let best=0;let cost=1000000;let size=256;
    if n==8 {size=128;}
    while mode<4 && cost {
        if (mode&available)==mode {
            ivp8e_predict(tmp,n,above,left,load8(corner),mode,available);
            if n==8 {
                ivp8e_predict(tmp+64,n,above+8,left+8,load8(corner+1),mode,available);
            }
            let score=ivp8e_sad(src,tmp,size);
            if mode {score=score+ac/2;}
            if score<cost {best=mode;cost=score;bytes_copy(pred,tmp,size);}
        }
        mode=mode+1;
    }
    return best;
}
