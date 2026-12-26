import "../../libs/image/png.flex";

// Large optional checks. Bound the encoded result independently of raw size.
fn main() {
    let c=image_context_scalar();if !c {return 1;}
    let image=image_create(c,40000000,1,1);if !image {return 2;}
    let pixels=image_pixels(image);
    bytes_store32(pixels,0x76543210);bytes_store32(pixels+159999996,0xfedcba98);
    let blob=image_encode_png(c,image);if !blob || image_blob_size(blob)>=1048576 {return 3;}
    let decoded=im_decode_png(c,image_blob_data(blob),image_blob_size(blob));
    if !decoded || image_width(decoded)!=40000000 || image_height(decoded)!=1 {return 4;}
    if bytes_common_prefix(pixels,image_pixels(decoded),160000000)!=160000000 {return 5;}
    image_free(decoded);image_blob_free(blob);image_free(image);

    // Exactly 64 MiB of high-entropy RGBA, before filter and wrapper overhead.
    image=image_create(c,4096,4096,1);if !image {return 6;}
    pixels=image_pixels(image);let i=0;let state=1729;
    while i<67108864 {
        state=state*6364136223846793005+1442695040888963407;
        bytes_store32(pixels+i,state>>32);i=i+4;
    }
    if image_encode_png(c,image) || !image_error(c) {return 7;}
    image_free(image);image_context_free(c);return 0;
}
