// Host PNG output. Use the same write/rename transaction as the EXR writer.
import "io.flex";
import "../image/codecs.flex";

fn comp_png(path,rgba,w,h) {
    if !comp__size(w,h) || rgba<=0 {return 0;}
    let ctx=image_context();if !ctx {return 0;}
    let im=image_create(ctx,w,h,1);
    if !im {image_context_free(ctx);return 0;}
    bytes_copy(image_pixels(im),rgba,w*h*4);
    let png=image_encode_png(ctx,im);
    let ok=0;
    if png {
        let tmp=alloc(4096);
        if tmp>0 {
            let fd=comp__begin(path,tmp);
            if fd>=0 {
                ok=comp__finish(path,tmp,fd,comp__write(fd,image_blob_data(png),image_blob_size(png)));
            }
            comp__release(tmp,4096);
        }
        image_blob_free(png);
    }
    image_free(im);image_context_free(ctx);
    return ok;
}
