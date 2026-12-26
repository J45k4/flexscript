// Raw VP8 test driver. Put the last byte against an inaccessible page so a
// speculative refill beyond the supplied payload fails even in short tests.
import "../../libs/image/vp8.flex";
import "../../scripts/lib/host.flex";

fn main(argc,argv) {
    h_assert(argc==2,"expected raw VP8 payload path");
    let source=h_read(load64(argv+8));let n=h_file_size;
    let pages=(n+4095)&-4096;let input=alloc(pages+4096);
    h_assert(input>0 && syscall(10,input+pages,4096,0,0,0,0)==0,"VP8 guard page");
    let p=input+pages-n;bytes_copy(p,source,n);
    if pages {h_assert(syscall(10,input,pages,1,0,0,0)==0,"VP8 read-only input");}
    let c=image_context_scalar();h_assert(c>0,"VP8 image context");
    h_assert(!im_decode_vp8(c,p,67108865) && image_error(c),"VP8 input size cap");
    let image=im_decode_vp8(c,p,n);
    syscall(11,input,pages+4096,0,0,0,0);
    if !image {
        h_assert(image_error(c),"missing VP8 diagnostic");
        h_print(2,image_error(c));h_print(2,"\n");image_context_free(c);return 1;
    }
    h_assert(!image_has_alpha(image) && !image_error(c),"VP8 must return an opaque image");
    h_assert(image_width(image)==(im_le16(source+6)&16383) &&
             image_height(image)==(im_le16(source+8)&16383),"VP8 dimensions");
    image_context_free(c);
    h_assert(image_stride(image)==4*image_width(image),"VP8 stride");
    let size=image_stride(image)*image_height(image);
    h_assert(h_write(1,image_pixels(image),size)==size,"VP8 output");
    image_free(image);return 0;
}
