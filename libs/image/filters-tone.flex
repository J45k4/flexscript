import "filters-histogram.flex";

global IMAGE_RED=0;
global IMAGE_GREEN=1;
global IMAGE_BLUE=2;
global IMAGE_ALPHA=3;
global IMAGE_LUMA=4;

fn im_filter_gray(c,i,level) {
    let out=im_filter_output(c,i);if !out {return 0;}
    let src=image_pixels(i);let end=src+load64(i+32);let dst=image_pixels(out);
    while src<end {
        let value=im_luma(src);
        if level>=0 {value=255*(value>=level);}
        bytes_store32(dst,value*0x010101|(load8(src+3)<<24));
        src=src+4;dst=dst+4;
    }
    return out;
}
fn image_grayscale(c,i) {
    if !im_filter_begin(c,i) {return 0;}
    return im_filter_gray(c,i,-1);
}
fn image_threshold(c,i,level) {
    if !im_filter_begin(c,i) {return 0;}
    if level<0 || level>255 {return im_fail(c,"Threshold must be 0 to 255");}
    return im_filter_gray(c,i,level);
}

// The caller owns 256 writable i64 bins. Reject overlap with either part
// of the source image before clearing a single byte of the destination.
fn image_histogram(i,channel,out) {
    if !im_image_valid(i) || channel<0 || channel>4 || out<=0 {return 0;}
    let src=image_pixels(i);let end=src+load64(i+32);
    if (out>i-2048 && out<i+48) || (out>src-2048 && out<end) {return 0;}
    bytes_fill(out,0,2048);
    if channel==4 {
        while src<end {
            let bin=out+8*im_luma(src);
            store64(bin,load64(bin)+1);src=src+4;
        }
    }else {
        while src<end {
            let bin=out+8*load8(src+channel);
            store64(bin,load64(bin)+1);src=src+4;
        }
    }
    return 1;
}
fn im_filter_luma_bins(c,i,extra) {
    let bins=im_filter_alloc(c,2048+extra);if !bins {return 0;}
    if !image_histogram(i,4,bins) {
        im_filter_release(bins,2048+extra);
        return im_fail(c,"Cannot compute luma histogram");
    }
    return bins;
}

fn image_equalize(c,i) {
    if !im_filter_begin(c,i) {return 0;}
    let bins=im_filter_luma_bins(c,i,0);if !bins {return 0;}
    if !im_filter_equal_lut(bins,image_width(i)*image_height(i)) {
        im_filter_release(bins,2048);
        return image_clone(c,i);
    }
    let out=im_filter_output(c,i);
    if out {
        let src=image_pixels(i);let dst=image_pixels(out);let end=src+load64(i+32);
        while src<end {
            let value=im_luma(src);
            im_filter_set_luma(dst,src,value,load64(bins+value*8));
            src=src+4;dst=dst+4;
        }
    }
    im_filter_release(bins,2048);
    return out;
}

fn image_otsu_level(c,i) {
    if !im_filter_begin(c,i) {return -1;}
    let bins=im_filter_luma_bins(c,i,96);if !bins {return -1;}
    let level=im_filter_otsu(bins,image_width(i)*image_height(i),bins+2048);
    im_filter_release(bins,2048+96);
    return level;
}
fn image_otsu(c,i) {
    let level=image_otsu_level(c,i);if level<0 {return 0;}
    return im_filter_gray(c,i,level);
}
