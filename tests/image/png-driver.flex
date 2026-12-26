import "../../libs/image/png.flex";

fn test_png_write(fd,p,n) {
    while n {
        let written=syscall(1,fd,p,n,0,0,0);if written<=0 {return 0;}
        p=p+written;n=n-written;
    }
    return 1;
}

fn test_png_error(c) {
    let message=image_error(c);if !message {return 1;}
    let n=0;while load8(message+n) {n=n+1;}
    test_png_write(2,message,n);image_context_free(c);return 2;
}

fn main(argc,argv) {
    // Position the final input byte immediately before an inaccessible page.
    let n=syscall(8,0,0,2,0,0,0);
    if n<0 || n>67108864 || syscall(8,0,0,0,0,0,0)!=0 {return 1;}
    let pages=((n+4095)/4096)*4096;let region=alloc(pages+4096);
    if region<=0 || syscall(10,region+pages,4096,0,0,0,0)<0 {return 1;}
    let input=region+pages-n;let i=0;
    while i<n {
        let got=syscall(0,0,input+i,n-i,0,0,0);if got<=0 {return 1;}i=i+got;
    }
    if n && syscall(10,region,pages,1,0,0,0)<0 {return 1;}
    let c=image_context_scalar();if !c {return 1;}
    if im_decode_png(c,input,67108865) || !image_error(c) {return 1;}
    let image=im_decode_png(c,input,n);
    syscall(11,region,pages+4096,0,0,0,0);
    if !image {return test_png_error(c);}
    if image_error(c) || !test_png_write(1,image,24) || !test_png_write(1,image+40,8) {return 1;}
    if !test_png_write(1,image_pixels(image),load64(image+32)) {return 1;}
    if argc>1 {
        let size=load64(image+32);store64(image+32,size-1);
        if image_encode_png(c,image) || !image_error(c) {return 1;}
        store64(image+32,size);
        if syscall(10,image_pixels(image),size,1,0,0,0)<0 {return 1;}
        let blob=image_encode_png(c,image);
        if !blob {image_free(image);return test_png_error(c);}
        if image_error(c) || image_blob_width(blob)!=image_width(image) ||
           image_blob_height(blob)!=image_height(image) || load64(blob+24)!=1 ||
           image_blob_size(blob)>load64(blob+16) {return 1;}
        image_free(image);image_context_free(c);
        if !test_png_write(1,image_blob_data(blob),image_blob_size(blob)) {return 1;}
        image_blob_free(blob);
    }else {image_free(image);image_context_free(c);}
    return 0;
}
