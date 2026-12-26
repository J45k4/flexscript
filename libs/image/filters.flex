// Native CPU filters for owned, contiguous, straight RGBA8 images.
import "core.flex";
import "filters-tone.flex";
import "filters-blur.flex";
import "filters-rank.flex";

fn im_filter_begin(c,i) {
    if c<=0 {return 0;}
    if !im_image_valid(i) {return im_fail(c,"Invalid filter source image");}
    im_ok(c);
    return 1;
}
fn im_filter_output(c,i) {
    return image_create(c,image_width(i),image_height(i),image_has_alpha(i));
}
fn im_filter_alloc(c,n) {
    let p=alloc(n);
    if p<=0 {return im_fail(c,"Cannot allocate image filter workspace");}
    return p;
}
fn im_filter_release(p,n) {return syscall(11,p,n,0,0,0,0);}
fn im_filter_clamp(v,n) {
    if v<0 {return 0;}
    if v>=n {return n-1;}
    return v;
}
fn im_filter_round(sum,divisor) {
    if sum<0 {return (sum-divisor/2)/divisor;}
    return (sum+divisor/2)/divisor;
}
fn im_filter_rgb16(p) {
    return load8(p)|(load8(p+1)<<16)|(load8(p+2)<<32);
}

// For each axis only the first and last r samples have distinct edge
// behaviour. All interior pixels share a row of relative byte offsets.
// For short axes each position gets its own row, including both edges.
fn im_filter_axis(table,length,step,r) {
    let side=2*r+1;let row=0;
    while row<side && row<length {
        let pos=row;
        if length>side && row>r {pos=length-side+row;}
        let tap=0;
        while tap<side {
            let sample=im_filter_clamp(pos+tap-r,length);
            store64(table,(sample-pos)*step);
            table=table+8;tap=tap+1;
        }
        row=row+1;
    }
    return 0;
}
fn im_filter_offsets(table,length,pos,r) {
    let side=2*r+1;
    if length>side && pos>r {
        pos=pos+side-length;
        if pos<r {pos=r;}
    }
    return table+pos*side*8;
}
fn im_filter_plan(c,i,r,extra) {
    let axis=(2*r+1)*(2*r+1)*8;
    let plan=im_filter_alloc(c,2*axis+extra);
    if plan {
        im_filter_axis(plan,image_width(i),4,r);
        im_filter_axis(plan+axis,image_height(i),image_stride(i),r);
    }
    return plan;
}

// These bounds also keep the worst-case sum, rounding and bias within
// signed 32-bit arithmetic for backends implementing the same contract.
fn im_filter_kernel(kernel,side,divisor,bias) {
    if kernel<=0 || side<1 || side>15 || !(side&1) ||
       divisor<1 || divisor>16777216 || bias< -65535 || bias>65535 {return 0;}
    let j=0;
    while j<side*side {
        let v=load64(kernel+j*8);
        if v< -32768 || v>32768 {return 0;}
        j=j+1;
    }
    return 1;
}
fn image_convolve(c,i,kernel,side,divisor,bias) {
    if !im_filter_begin(c,i) {return 0;}
    if !im_filter_kernel(kernel,side,divisor,bias) {
        return im_fail(c,"Invalid image convolution kernel, divisor or bias");
    }
    let w=image_width(i);let h=image_height(i);let radius=side/2;
    let plan=im_filter_plan(c,i,radius,0);if !plan {return 0;}
    let out=im_filter_output(c,i);
    if !out {im_filter_release(plan,side*side*16);return 0;}
    let src=image_pixels(i);let dst=image_pixels(out);
    let y=0;
    while y<h {
        let ys=im_filter_offsets(plan+side*side*8,h,y,radius);
        let x=0;
        while x<w {
            let xs=im_filter_offsets(plan,w,x,radius);
            let red=0;let green=0;let blue=0;
            let k=kernel;let dy=0;
            while dy<side {
                let row=src+load64(ys+8*dy);let dx=0;
                while dx<side {
                    let p=row+load64(xs+8*dx);let weight=load64(k);
                    red=red+weight*load8(p);
                    green=green+weight*load8(p+1);
                    blue=blue+weight*load8(p+2);
                    dx=dx+1;k=k+8;
                }
                dy=dy+1;
            }
            store8(dst,im_filter_clamp(im_filter_round(red,divisor)+bias,256));
            store8(dst+1,im_filter_clamp(im_filter_round(green,divisor)+bias,256));
            store8(dst+2,im_filter_clamp(im_filter_round(blue,divisor)+bias,256));
            store8(dst+3,load8(src+3));
            src=src+4;dst=dst+4;x=x+1;
        }
        y=y+1;
    }
    im_filter_release(plan,side*side*16);
    return out;
}

// Q8 four-neighbour Laplacian. Round the entire response once, including
// the centre term, so a half-step below a positive sample rounds upwards.
fn image_sharpen(c,i,amount) {
    if !im_filter_begin(c,i) {return 0;}
    if amount<0 || amount>256 {return im_fail(c,"Sharpen amount must be 0 to 256");}
    if !amount {return image_clone(c,i);}
    let out=im_filter_output(c,i);if !out {return 0;}
    let w=image_width(i);let h=image_height(i);let stride=image_stride(i);
    let src=image_pixels(i);let dst=image_pixels(out);
    let y=0;
    while y<h {
        let north=stride;let south=stride;
        if !y {north=0;}
        if y==h-1 {south=0;}
        let x=0;
        while x<w {
            let west=4;let east=4;
            if !x {west=0;}
            if x==w-1 {east=0;}
            let channel=0;
            while channel<3 {
                let p=src+channel;let v=load8(p);
                let lap=4*v-load8(p-north)-load8(p+south)-load8(p-west)-load8(p+east);
                // Negative results saturate to black regardless of tie sign.
                store8(dst+channel,im_filter_clamp((256*v+amount*lap+128)>>8,256));
                channel=channel+1;
            }
            store8(dst+3,load8(src+3));
            src=src+4;dst=dst+4;x=x+1;
        }
        y=y+1;
    }
    return out;
}
