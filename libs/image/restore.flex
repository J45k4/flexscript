// Native learned 2x reconstruction and noise removal. See restore.md for
// the training recipe, data sources and independent evaluation.
import "core.flex";
import "restore-features.flex";
import "restore-weights.flex";

// Read the generated signed Q12 constants once per operation. The tables
// are private to the caller. No mutable global cache or model file is needed.
fn imr_row(dst,s,n,num,den) {
    let j=0;
    while j<n {
        let negative=load8(s)==45;if negative {s=s+1;}
        let v=0;
        while load8(s)>=48 && load8(s)<=57 {v=10*v+load8(s)-48;s=s+1;}
        if negative {v=-v;}
        if num<den {
            v=load64(dst)*(den-num)+v*num;
            if v<0 {v=(v-den/2)/den;}else {v=(v+den/2)/den;}
        }
        store64(dst,v);dst=dst+8;s=s+1;j=j+1;
    }
    return 0;
}

// 27 buckets x four row-major output phases x 25 signed words = 21600 B.
fn imr_super_weights(dst) {
    let row=0;
    while row<108 {imr_row(dst+row*200,imr_super_row(row),25,1,1);row=row+1;}
    return dst;
}

// Seven buckets x 24 signed words = 1344 B. Interpolate between models
// fitted at strengths 10, 25, 50, 75 and 100. At 0 all residuals vanish.
fn imr_denoise_weights(dst,strength) {
    let lo=0;let hi=10;let knot=0;
    if strength>10 {lo=10;hi=25;knot=1;}
    if strength>25 {knot=(strength-1)/25+1;hi=knot*25;lo=hi-25;}
    let row=0;
    while row<7 {
        let q=dst+row*192;
        if !knot {bytes_fill(q,0,192);}
        else if strength<hi {imr_row(q,imr_denoise_row((knot-1)*7+row),24,1,1);}
        imr_row(q,imr_denoise_row(knot*7+row),24,strength-lo,hi-lo);
        row=row+1;
    }
    return dst;
}

fn imr_restore(c,i,scale,strength) {
    if c<=0 {return 0;}
    if !im_image_valid(i) {return im_fail(c,"Invalid restoration source image");}
    let w=image_width(i);let h=image_height(i);let alpha=image_has_alpha(i);
    if !im_valid(w*scale,h*scale) {return im_fail(c,"Restored image exceeds 40 megapixels");}
    if strength<0 || strength>100 {return im_fail(c,"Denoise strength must be 0 to 100");}
    if scale==1 && !strength {return image_clone(c,i);}
    let out=image_create(c,w*scale,h*scale,alpha);if !out {return 0;}
    let bytes=1344+256;if scale==2 {bytes=21600+256;}
    let p=alloc(bytes);
    if p<=0 {image_free(out);return im_fail(c,"Cannot allocate restoration workspace");}
    let weights=p+256;let variance=imr_variance(strength);
    if scale==2 {imr_super_weights(weights);}else {imr_denoise_weights(weights,strength);}
    let src=image_pixels(i);let stride=image_stride(out);let y=0;
    while y<h {
        let dst=image_pixels(out)+y*scale*stride;let x=0;
        while x<w {
            let mixed=imr_patch(p,src,w,h,x,y,alpha);
            let opacity=255;if alpha {opacity=load8(p+51);}
            if scale==2 {imr_super_pixel(p,weights,mixed,opacity,dst,stride);}
            else {bytes_store32(dst,imr_denoise_pixel(p,weights,variance,opacity));}
            dst=dst+scale*4;x=x+1;
        }
        y=y+1;
    }
    syscall(11,p,bytes,0,0,0,0);return out;
}

fn image_super_resolution(c,i) {return imr_restore(c,i,2,0);}
fn image_denoise(c,i,strength) {return imr_restore(c,i,1,strength);}
