// Exercise the installed public import, the file boundary and ownership.
import "image";
import "../../scripts/lib/x11.flex";

fn it_reject(c,bad) {
    h_assert(!bad && image_error(c),"invalid input must supply a diagnostic");
    im_ok(c);
    return 0;
}
fn it_same(c,a,b) {
    h_assert(a && b && a!=b && !image_error(c),"independent images");
    let n=4*image_width(a)*image_height(a);
    h_assert(image_width(a)==image_width(b) && image_height(a)==image_height(b) &&
             bytes_common_prefix(image_pixels(a),image_pixels(b),n)==n,"round-trip pixels");
    return image_free(b);
}
fn it_plane(c) {
    let p=h_take(20);
    store64(p,0x80060504ff030201);bytes_store32(p+8,0xdeadbeef);
    store64(p+12,0xff0c0b0a00090807);
    it_reject(c,image_from_rgba(c,2,2,1,p,12,19));
    it_reject(c,image_from_rgba(c,2,2,1,p,7,20));
    it_reject(c,image_from_rgba(c,2,2,1,p,0x4000000000000000,20));
    it_reject(c,image_from_rgba(c,2,2,1,0x7ffffffffffffff0,12,20));
    it_reject(c,image_from_rgba(c,40000001,1,0,p,0,20));
    it_reject(c,image_from_rgba(c,1,1,1,0,4,4));
    let i=image_from_rgba(c,2,2,1,p,12,20);h_assert(i && !image_error(c),"padded input");
    bytes_fill(p,0,20);
    h_assert(image_stride(i)==8 && image_has_alpha(i) &&
             load64(image_pixels(i))==0x80060504ff030201 &&
             load64(image_pixels(i)+8)==0xff0c0b0a00090807,"last row has no padding");
    let mask=image_create(c,1,1,0);it_reject(c,image_apply_mask(c,i,mask));image_free(mask);
    mask=image_create(c,2,2,1);
    store64(image_pixels(mask),0x80808080ffffffff);
    store64(image_pixels(mask)+8,0xff000000ffffffff);
    let out=image_apply_mask(c,i,mask);
    h_assert(out && load64(image_pixels(out))==0x20060504ff030201 &&
             !load64(image_pixels(out)+8),"luma, coverage and straight alpha");
    image_free(mask);image_free(out);
    return i;
}
fn it_jpeg(c,i,path) {
    let wide=image_resize(c,i,13,9);
    let b=image_encode_jpeg(c,wide,94);image_free(wide);
    h_assert(b && image_blob_width(b)==13 && image_blob_height(b)==9 &&
             image_blob_quality(b)==94,"encoded blob outlives source");
    // APP1 with a little-endian TIFF IFD0 containing Orientation = 6.
    let n=image_blob_size(b);let p=h_zero(h_take(n+36),n+36);
    bytes_store32(p,0xe1ffd8ff);store8(p+5,34);bytes_copy(p+6,"Exif",4);
    bytes_store32(p+12,0x002a4949);store8(p+16,8);store8(p+20,1);
    bytes_store32(p+22,0x00030112);store8(p+26,1);store8(p+30,6);
    bytes_copy(p+38,image_blob_data(b)+2,n-2);image_blob_free(b);
    h_assert(image_orientation(p,n+36)==6 && file_atomic_save(path,p,n+36),"EXIF fixture");
    let raw=image_load_raw(c,path);let rotated=image_load(c,path);
    h_assert(raw && rotated && image_width(raw)==13 && image_width(rotated)==9 &&
             image_height(rotated)==13,"magic detection and automatic orientation");
    it_same(c,rotated,image_orient(c,raw,6));
    it_same(c,raw,image_decode(c,p,n+36));
    it_same(c,rotated,image_decode_oriented(c,p,n+36));
    let thumb=image_preview(c,p,n+36,10,4096);
    h_assert(thumb && image_blob_width(thumb)==6 && image_blob_height(thumb)==10 &&
             image_blob_quality(thumb)==85,"oriented preview");
    // EXIF beyond the declared RIFF size cannot rotate an unrelated image.
    let riff=h_zero(h_take(46),46);bytes_copy(riff,"RIFF",4);store8(riff+4,4);
    bytes_copy(riff+8,"WEBPEXIF",8);store8(riff+16,26);bytes_copy(riff+20,p+12,26);
    h_assert(image_orientation(riff,46)==1,"ignore trailing RIFF bytes");
    store8(riff+4,38);h_assert(image_orientation(riff,46)==6,"orientation inside RIFF");
    image_blob_free(thumb);image_free(raw);image_free(rotated);
    return 0;
}
fn it_files(c,i,dir) {
    let png=h_cat(dir,"/a.PnG");let jpg=h_cat(dir,"/b.JpEG");let webp=h_cat(dir,"/c.WEBP");
    it_reject(c,image_load(c,0));it_reject(c,image_load(c,""));
    it_reject(c,image_load(c,dir));it_reject(c,image_load(c,h_cat(dir,"/pipe.png")));
    it_reject(c,image_load(c,h_cat(dir,"/too-large.png")));
    it_reject(c,image_save(c,i,h_cat(dir,"/badpng"),90));
    it_reject(c,image_save(c,i,h_cat(dir,"/pipe.png"),0));
    it_reject(c,image_save(c,i,h_cat(dir,"/link.png"),0));
    h_assert(image_save(c,i,png,0) && image_save(c,i,webp,0) && image_save(c,i,jpg,88),
             "mixed-case output suffix");
    it_same(c,i,image_load(c,png));it_same(c,i,image_load(c,webp));
    let stored=h_read(jpg);let n=h_file_size;
    it_reject(c,image_save(c,i,jpg,0));it_reject(c,image_save(c,i,webp,101));
    let again=h_read(jpg);
    h_assert(n==h_file_size && h_bytes(stored,again,n),"failed save preserves existing file");
    it_same(c,i,image_load(c,webp));
    it_jpeg(c,i,png);
    let raw=h_take(20);store64(raw,0x1206050400030201);store64(raw+12,0x550c0b0af1090807);
    x_save_png(png,raw,2,2,12);
    let frame=image_load(c,png);
    h_assert(frame && load64(image_pixels(frame))==0xff040506ff010203 &&
             load64(image_pixels(frame)+8)==0xff0a0b0cff070809,"X11 padded BGRX export");
    image_free(frame);return 0;
}
fn it_paeth() {
    // Four different lanes per word. Every possible (left,up,corner)
    // combination must agree with the scalar reference, including ties.
    let l=0;
    while l<256 {
        let u=0;
        while u<256 {
            let k=0;
            while k<256 {
                let expected=im_png_paeth(l,u,k)|(im_png_paeth(l,u,k+1)<<16)|
                    (im_png_paeth(l,u,k+2)<<32)|(im_png_paeth(l,u,k+3)<<48);
                let v=im_png_paeth4(l*0x0001000100010001,u*0x0001000100010001,
                                     k*0x0001000100010001+0x0003000200010000);
                if v!=expected {h_die("parallel Paeth predictor");}
                k=k+4;
            }
            u=u+1;
        }
        l=l+1;
    }
    return 0;
}
fn main(argc,argv) {
    h_assert(argc==2,"integration SCRATCH_DIR");
    let c=image_context_scalar();h_assert(c && !image_acceleration(c,-1),"scalar context");
    it_reject(c,image_decode(c,0,16));it_reject(c,image_decode(c,"unsupported",11));
    it_reject(c,image_decode(c,"oversized",67108865));it_reject(c,image_clone(c,0));
    it_reject(c,image_encode_png(c,0));it_reject(c,image_encode_webp(c,0,0));
    it_reject(c,image_encode_jpeg(c,0,90));
    let i=it_plane(c);it_files(c,i,load64(argv+8));
    store64(i+32,20);
    it_reject(c,image_clone(c,i));it_reject(c,image_resize(c,i,3,7));
    it_reject(c,image_orient(c,i,6));store64(i+32,16);
    let b=image_encode_png(c,i);image_context_free(c);
    c=image_context();h_assert(c && b,"fresh context");
    it_same(c,i,image_decode(c,image_blob_data(b),image_blob_size(b)));
    image_blob_free(b);image_free(i);image_context_free(c);
    it_paeth();h_print(1,"PASS image ownership, files, orientation, masks, X11 pixels and exhaustive Paeth\n");
    return h_reset(0);
}
