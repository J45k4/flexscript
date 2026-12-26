import "core.flex";
import "jpeg-dct.flex";
import "jpeg-tables.flex";
import "jpeg-decode.flex";
import "jpeg-encode.flex";

// Each operation owns its tables, predictors, bit stream and transform scratch.
// The small common section holds the zigzag permutation at 256 and four
// quantizer slots at 4096. Quantizers stay in the order used on the wire.
fn jpeg_set8(p,a,b,c,d,e,f,g,h) {
    store8(p,a);store8(p+1,b);store8(p+2,c);store8(p+3,d);
    store8(p+4,e);store8(p+5,f);store8(p+6,g);store8(p+7,h);
    return p+8;
}
fn jpeg_zigzag(p) {
    jpeg_set8(p,    0, 1, 8,16, 9, 2, 3,10);
    jpeg_set8(p+8, 17,24,32,25,18,11, 4, 5);
    jpeg_set8(p+16,12,19,26,33,40,48,41,34);
    jpeg_set8(p+24,27,20,13, 6, 7,14,21,28);
    jpeg_set8(p+32,35,42,49,56,57,50,43,36);
    jpeg_set8(p+40,29,22,15,23,30,37,44,51);
    jpeg_set8(p+48,58,59,52,45,38,31,39,46);
    jpeg_set8(p+56,53,60,61,54,47,55,62,63);
    return 0;
}
fn jpeg_quant(s,id) {return s+4096+id*512;}
fn jpeg_clip(x) {
    if x<0 {return 0;}
    if x>255 {return 255;}
    return x;
}

fn im_decode_jpeg(c,p,n) {
    if c<=0 {return 0;}
    im_ok(c);
    if p<=0 || n<4 || n>67108864 || im_be16(p)!=0xffd8 {
        return im_fail(c,"Invalid JPEG input");
    }
    let d=alloc(26624);
    if d<=0 {return im_fail(c,"Cannot allocate JPEG decoder");}
    store64(d,p+2);store64(d+8,p+n);store64(d+120,c);
    jpeg_zigzag(d+256);
    let image=jpeg_parse(d);
    let i=0;
    while i<4 {
        let channel=jpeg_component(d,i);
        if load64(channel+64) {syscall(11,load64(channel+64),load64(channel+72),0,0,0,0);}
        i=i+1;
    }
    syscall(11,d,26624,0,0,0,0);
    if !image && !image_error(c) {return im_fail(c,"Invalid or truncated JPEG image");}
    return image;
}

fn image_encode_jpeg(c,image,quality) {
    if c<=0 {return 0;}
    im_ok(c);
    if quality<1 || quality>100 {return im_fail(c,"JPEG quality must be 1 to 100");}
    if image<=0 || !im_valid(image_width(image),image_height(image)) ||
       image_width(image)>65535 || image_height(image)>65535 {
        return im_fail(c,"Invalid JPEG dimensions");
    }
    let row=image_width(image)*4;let stride=image_stride(image);let n=load64(image+32);
    if image_pixels(image)<=0 || stride<row || n<row || image_height(image)-1>(n-row)/stride {
        return im_fail(c,"Invalid JPEG source plane");
    }
    let e=alloc(18432);
    if e<=0 {return im_fail(c,"Cannot allocate JPEG encoder");}
    jpeg_zigzag(e+256);
    let ok=jpeg_encode(c,e,image,quality);
    let blob=load64(e);
    syscall(11,e,18432,0,0,0,0);
    if !ok {image_blob_free(blob);return 0;}
    store64(blob+32,image_width(image));store64(blob+40,image_height(image));
    return blob;
}
