import "core.flex";
import "edges-components.flex";
import "edges-contours.flex";
import "edges-hull.flex";
import "edges-hough.flex";

// Scalar vision routines on owned, tightly packed RGBA8 images. Alpha is
// metadata for these operations and never weights a sample or a vote.
fn im_edge_source(c,i) {
    if c<=0 {return 0;}
    im_ok(c);
    if i<=0 {return im_fail(c,"Missing image");}
    if !im_image_valid(i) {return im_fail(c,"Invalid RGBA8 image layout");}
    return 1;
}
fn im_edge_alloc(c,size) {
    if size<1 || size>268435456 {return im_fail(c,"Image analysis exceeds 256 MiB allocation limit");}
    let p=alloc(size);
    if p<=0 {return im_fail(c,"Cannot allocate image analysis buffer");}
    return p;
}
fn im_edge_drop(p,size) {if p {syscall(11,p,size,0,0,0,0);}return 0;}
fn im_edge_gray(c,i) {
    let n=image_width(i)*image_height(i);let p=image_pixels(i);
    let gray=im_edge_alloc(c,n);if !gray {return 0;}
    let k=0;
    while k<n {store8(gray+k,im_luma(p+k*4));k=k+1;}
    return gray;
}

// Separable 5x5 binomial Gaussian. Keep the unrounded horizontal sum in
// the future output image so the whole filter has only one rounding step.
fn im_edge_smooth(gray,tmp,w,h) {
    let y=0;
    while y<h {
        let row=gray+y*w;let dst=tmp+4*y*w;let x=0;
        while x<w {
            let l=x-(x>0);let r=x+(x+1<w);
            let sum=load8(row+l-(l>0))+load8(row+r+(r+1<w));
            sum=sum+4*(load8(row+l)+load8(row+r))+6*load8(row+x);
            bytes_store32(dst+x*4,sum);x=x+1;
        }
        y=y+1;
    }
    y=0;
    while y<h {
        let a=y-(y>0);let b=y+(y+1<h);
        let t=tmp+4*w*(a-(a>0));let u=tmp+4*w*a;let mid=tmp+4*w*y;
        let d=tmp+4*w*b;let bot=tmp+4*w*(b+(b+1<h));let row=gray+y*w;
        let x=0;
        while x<w {
            let k=4*x;
            let sum=bytes_load32(t+k)+bytes_load32(bot+k)+6*bytes_load32(mid+k);
            sum=sum+4*(bytes_load32(u+k)+bytes_load32(d+k));
            store8(row+x,(sum+128)>>8);x=x+1;
        }
        y=y+1;
    }
    return 0;
}

// With an RGBA source, write the L1 response directly. Otherwise pack the
// squared L2 magnitude above a two-bit normal direction for Canny.
fn im_edge_gradients(gray,dst,w,h,rgba) {
    let y=0;
    while y<h {
        let mid=gray+y*w;let top=mid-(y>0)*w;let bot=mid+(y+1<h)*w;
        let x=0;
        while x<w {
            let l=x-(x>0);let r=x+(x+1<w);
            let a=load8(bot+r)-load8(top+l);let b=load8(top+r)-load8(bot+l);
            let gx=a+b+2*(load8(mid+r)-load8(mid+l));
            let gy=a-b+2*(load8(bot+x)-load8(top+x));
            let ax=gx;if ax<0 {ax=-ax;}
            let ay=gy;if ay<0 {ay=-ay;}
            if rgba {
                let v=ax+ay;if v>255 {v=255;}
                bytes_store32(dst,v*65793|(load8(rgba+3)<<24));rgba=rgba+4;
            }else {
                // Compare against tan(22.5 degrees) exactly, without atan.
                let xx=ax*ax;let yy=ay*ay;let xy=2*ax*ay;let dir=0;
                if yy>xx+xy {dir=2;}
                else if xx<=yy+xy {dir=1+2*((gx<0)!=(gy<0));}
                bytes_store32(dst,((xx+yy)<<2)|dir);
            }
            dst=dst+4;x=x+1;
        }
        y=y+1;
    }
    return 0;
}
fn image_sobel(c,i) {
    if !im_edge_source(c,i) {return 0;}
    let w=image_width(i);let h=image_height(i);
    let gray=im_edge_gray(c,i);if !gray {return 0;}
    let out=image_create(c,w,h,image_has_alpha(i));
    if out {im_edge_gradients(gray,image_pixels(out),w,h,image_pixels(i));}
    im_edge_drop(gray,w*h);return out;
}

// Compare the two neighbors along the gradient normal. Break a flat ridge
// toward the earlier raster position. Missing neighbors have zero response.
fn im_edge_thin(grad,state,w,h,low,high) {
    let y=0;let k=0;
    while y<h {
        let x=0;
        while x<w {
            let g=bytes_load32(grad+k*4);let m=g>>2;let v=0;
            if m && m>=low {
                let dir=g&3;let dx=1;let dy=dir!=0;
                if dir==2 {dx=0;}else if dir==3 {dx=-1;}
                let offset=dy*w+dx;let before=0;let after=0;
                if y>=dy && x>=dx && x-dx<w {before=bytes_load32(grad+(k-offset)*4)>>2;}
                if y+dy<h && x+dx>=0 && x+dx<w {after=bytes_load32(grad+(k+offset)*4)>>2;}
                if m>before && m>=after {
                    v=1;if m>=high {v=255;}
                }
            }
            store8(state+k,v);k=k+1;x=x+1;
        }
        y=y+1;
    }
    return 0;
}

// Once thinning has finished, reuse the gradient buffer as a FIFO of
// 32-bit pixel indices. A weak pixel is promoted before enqueueing, so at
// most w*h indices are ever written, even with multiple strong neighbors.
fn im_edge_hysteresis(state,queue,w,h) {
    let n=w*h;let k=0;let head=0;let tail=0;
    while k<n {
        if load8(state+k)==255 {bytes_store32(queue+tail*4,k);tail=tail+1;}
        k=k+1;
    }
    while head<tail {
        k=bytes_load32(queue+head*4);head=head+1;
        let x=k%w;let left=x>0;let right=x+1<w;
        let row=k-(k>=w)*w;let last=k+(k+w<n)*w;
        while row<=last {
            let j=row-left;
            while j<=row+right {
                if load8(state+j)==1 {
                    store8(state+j,255);bytes_store32(queue+tail*4,j);tail=tail+1;
                }
                j=j+1;
            }
            row=row+w;
        }
    }
    return 0;
}
fn image_canny(c,i,low,high) {
    if !im_edge_source(c,i) {return 0;}
    if low<0 || low>high || high>255 {return im_fail(c,"Expected 0 <= low <= high <= 255");}
    let w=image_width(i);let h=image_height(i);let n=w*h;
    let gray=im_edge_gray(c,i);if !gray {return 0;}
    let out=image_create(c,w,h,image_has_alpha(i));
    if out {
        let dst=image_pixels(out);let src=image_pixels(i);
        im_edge_smooth(gray,dst,w,h);
        im_edge_gradients(gray,dst,w,h,0);
        im_edge_thin(dst,gray,w,h,low*low,high*high);
        im_edge_hysteresis(gray,dst,w,h);
        let k=0;
        while k<n {
            let v=0;if load8(gray+k)==255 {v=0x00ffffff;}
            bytes_store32(dst+k*4,v|(load8(src+k*4+3)<<24));k=k+1;
        }
    }
    im_edge_drop(gray,n);return out;
}
