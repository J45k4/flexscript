import "codecs.flex";
import "resize.flex";

fn image_preview(c,bytes,n,side,limit) {
    if side<1 || side>16384 || limit<1 || limit>67108864 {return im_fail(c,"Invalid preview bounds");}
    let image=image_decode_oriented(c,bytes,n);if !image {return 0;}
    if load64(image)>side || load64(image+8)>side {let next=image_fit(c,image,side);image_free(image);image=next;if !image {return 0;}}
    let quality=85;let attempt=0;let encoded=0;
    while attempt<3 {
        encoded=image_encode_jpeg(c,image,quality);if !encoded {image_free(image);return 0;}
        if load64(encoded+8)<=limit {image_free(image);return encoded;}
        image_blob_free(encoded);encoded=0;quality=70;if attempt {quality=50;}attempt=attempt+1;
    }image_free(image);return im_fail(c,"Normalized image exceeds snapshot limit");
}
