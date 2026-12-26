import "filters.flex";

// Multiply straight alpha by both the mask luminance and its coverage.
// A binary segmentation mask is the special case with all coverages 255.
// Fully hidden pixels are black so discarded colors cannot leak on export.
fn image_apply_mask(c,i,mask) {
    if !im_filter_begin(c,i) {return 0;}
    let w=image_width(i);let h=image_height(i);
    if !im_image_valid(mask) || image_width(mask)!=w || image_height(mask)!=h {
        return im_fail(c,"Mask dimensions must match the source image");
    }
    let out=image_create(c,w,h,1);if !out {return 0;}
    let dst=image_pixels(out);let src=image_pixels(i);let p=image_pixels(mask);
    let end=src+w*h*4;
    while src<end {
        let a=(load8(src+3)*im_luma(p)*load8(p+3)+32512)/65025;
        if a {bytes_store32(dst,(bytes_load32(src)&0xffffff)|(a<<24));}
        dst=dst+4;src=src+4;p=p+4;
    }
    return out;
}
