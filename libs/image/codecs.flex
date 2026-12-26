// Native Flexscript codec dispatch by signature. File names never choose
// the decoder. Callers using a specific format may import its module alone.
import "png.flex";
import "jpeg.flex";
import "webp.flex";

fn image_decode(c,p,n) {
    if c<=0 {return 0;}
    im_ok(c);if p<=0 || n<8 || n>67108864 {return im_fail(c,"Invalid image input size");}
    if bytes_load32(p)==0x474e5089 && bytes_load32(p+4)==0x0a1a0a0d {return im_decode_png(c,p,n);}
    if load8(p)==255 && load8(p+1)==216 {return im_decode_jpeg(c,p,n);}
    if n>=12 && bytes_load32(p)==0x46464952 && bytes_load32(p+8)==0x50424557 {return im_decode_webp(c,p,n);}
    return im_fail(c,"Use a PNG, JPEG or WebP image");
}

fn image_decode_oriented(c,p,n) {
    let image=image_decode(c,p,n);if !image {return 0;}
    let orientation=image_orientation(p,n);
    if orientation==1 {return image;}
    let result=image_orient(c,image,orientation);
    image_free(image);return result;
}
