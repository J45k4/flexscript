// Optional large cases. Generate pixels in the native process so testing
// the library limits does not require full-size copies in the test runner.
import "../../libs/image/webp.flex";

fn wp_large_image(c) {
    let image=image_create(c,8000,5000,1);if !image {return 1;}
    let encoded=image_encode_webp(c,image,0);
    if !encoded || image_blob_size(encoded)>64 {return 2;}
    let out=im_decode_webp(c,image_blob_data(encoded),image_blob_size(encoded));
    if !out || image_width(out)!=8000 || image_height(out)!=5000 ||
       bytes_common_prefix(image_pixels(out),image_pixels(image),160000000)!=160000000 {return 3;}
    image_free(out);image_free(image);
    let header=image_blob_data(encoded)+21;
    bytes_store32(header,8000|(4999<<14)); // 8001 x 5000
    if im_decode_webp(c,image_blob_data(encoded),image_blob_size(encoded)) || !image_error(c) {return 4;}
    image_blob_free(encoded);return 0;
}

fn wp_large_input(c) {
    let image=image_create(c,1,1,1);if !image {return 5;}
    let encoded=image_encode_webp(c,image,0);image_free(image);if !encoded {return 6;}
    let n=67108864;let data=alloc(n+1);if data<=0 {return 7;}
    let len=image_blob_size(encoded);bytes_copy(data,image_blob_data(encoded),len);
    image_blob_free(encoded);
    bytes_store32(data+4,n-8);bytes_store32(data+len,0x6b6e756a); // junk
    bytes_store32(data+len+4,n-len-8);
    let out=im_decode_webp(c,data,n);
    if !out || image_width(out)!=1 || image_height(out)!=1 {return 8;}
    image_free(out);
    if im_decode_webp(c,data,n+1) || !image_error(c) {return 9;}
    syscall(11,data,n+1,0,0,0,0);return 0;
}

fn wp_large_output(c) {
    // Exactly 64 MiB of high-entropy RGBA. The compressed data plus the
    // container and code tables cannot fit the encoded output budget.
    let image=image_create(c,4096,4096,1);if !image {return 10;}
    let p=image_pixels(image);let end=p+67108864;let state=1729;
    while p<end {
        state=state*6364136223846793005+1442695040888963407;
        bytes_store32(p,state>>32);p=p+4;
    }
    if image_encode_webp(c,image,0) || !image_error(c) {return 11;}
    image_free(image);return 0;
}
fn main() {
    let c=image_context_scalar();if !c {return 12;}
    let result=wp_large_image(c);
    if !result {result=wp_large_input(c);}
    if !result {result=wp_large_output(c);}
    image_context_free(c);return result;
}
