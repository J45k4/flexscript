// Test-only wire format: four little-endian uint32 words followed by data.
// Input is length, width, height, quality. Zero dimensions select decode.
// Output is length, width, height, quality (or declared alpha on decode).
import "../../libs/image/webp.flex";

fn wp_test_io(fd,p,n) {
    while n {
        let r=syscall(fd,fd,p,n,0,0,0);
        if r>0 {p=p+r;n=n-r;}else if r!=-4 {return 0;}
    }
    return 1;
}
fn main() {
    let c=image_context_scalar();let header=alloc(16);
    if !c || header<=0 || !wp_test_io(0,header,16) {return 2;}
    let n=bytes_load32(header);let w=bytes_load32(header+4);
    let h=bytes_load32(header+8);let quality=bytes_load32(header+12);
    if quality==0xffffffff {quality=-1;}
    if n>160000000 {return 3;}
    let pages=(n+4095)&-4096;let region=alloc(pages+4096);
    if region<=0 || syscall(10,region+pages,4096,0,0,0,0)!=0 {return 4;}
    let input=region+pages-n;
    if !wp_test_io(0,input,n) {return 5;}
    if pages && syscall(10,region,pages,1,0,0,0)!=0 {return 6;}
    let image=0;let blob=0;
    im_fail(c,"stale error");
    if w || h {
        if !im_valid(w,h) || n!=w*h*4 {return 7;}
        let source=image_from_rgba(c,w,h,1,input,4*w,n);if !source {return 8;}
        im_fail(c,"stale error");
        blob=image_encode_webp(c,source,quality);
        if bytes_common_prefix(image_pixels(source),input,n)!=n {return 9;}
        image_free(source);
    }else {image=im_decode_webp(c,input,n);}
    // Both results must outlive the input allocation and the context.
    syscall(11,region,pages+4096,0,0,0,0);
    if !image && !blob {
        let error=image_error(c);if !error || !load8(error) {return 10;}
        let len=0;while load8(error+len) {len=len+1;}
        syscall(1,2,error,len,0,0,0);image_context_free(c);return 1;
    }
    if image_error(c) {return 11;}
    image_context_free(c);
    let data=0;let size=0;
    if image {
        w=image_width(image);h=image_height(image);quality=image_has_alpha(image);
        if image_stride(image)!=4*w {return 12;}
        size=w*h*4;data=image_pixels(image);
    }else {
        if image_blob_width(blob)!=w || image_blob_height(blob)!=h ||
           image_blob_quality(blob)!=quality || (load64(blob+24)&255)!=3 {return 13;}
        size=image_blob_size(blob);data=image_blob_data(blob);
    }
    bytes_store32(header,size);bytes_store32(header+4,w);
    bytes_store32(header+8,h);bytes_store32(header+12,quality);
    let ok=wp_test_io(1,header,16) && wp_test_io(1,data,size);
    image_free(image);image_blob_free(blob);syscall(11,header,16,0,0,0,0);
    if !ok {return 14;}return 0;
}
