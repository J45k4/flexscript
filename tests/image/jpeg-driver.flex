import "../../libs/image/jpeg.flex";

fn test_jpeg_write(fd,p,n) {
    while n>0 {
        let k=syscall(1,fd,p,n,0,0,0);
        if k<=0 {return 0;}
        p=p+k;n=n-k;
    }
    return 1;
}
fn test_jpeg_failure(c) {
    let s=image_error(c);let n=0;
    if !s {return 1;}
    while load8(s+n) {n=n+1;}
    test_jpeg_write(2,s,n);
    image_context_free(c);
    return 2;
}
fn main(argc,argv) {
    // The test runner supplies a regular file on stdin. Leave an inaccessible
    // page immediately after the final byte, and make the input read-only.
    let n=syscall(8,0,0,2,0,0,0);
    if n<0 || n>67108864 || syscall(8,0,0,0,0,0,0)!=0 {return 1;}
    let pages=(n+4095)&-4096;let region=alloc(pages+4096);
    if region<=0 || syscall(10,region+pages,4096,0,0,0,0)<0 {return 1;}
    let p=region+pages-n;let i=0;
    while i<n {
        let k=syscall(0,0,p+i,n-i,0,0,0);
        if k<=0 {return 1;}
        i=i+k;
    }
    if n && syscall(10,region,pages,1,0,0,0)<0 {return 1;}
    let c=image_context_scalar();
    if !c {return 1;}
    if argc==1 {
        if im_decode_jpeg(c,p,67108865) || !image_error(c) {return 1;}
        im_fail(c,"stale error");
        let image=im_decode_jpeg(c,p,n);
        syscall(11,region,pages+4096,0,0,0,0);
        if !image {return test_jpeg_failure(c);}
        if image_error(c) || image_has_alpha(image) || image_stride(image)!=image_width(image)*4 {return 1;}
        image_context_free(c);
        if !test_jpeg_write(1,image,16) || !test_jpeg_write(1,image_pixels(image),load64(image+32)) {return 1;}
        image_free(image);
    }else {
        if n<24 {return 1;}
        let w=load64(p);let h=load64(p+8);let q=load64(p+16);
        if !im_valid(w,h) || n!=24+w*h*4 {return 1;}
        let image=image_create(c,w,h,1);
        if !image {return 1;}
        bytes_copy(image_pixels(image),p+24,n-24);
        syscall(11,region,pages+4096,0,0,0,0);
        im_fail(c,"stale error");
        let blob=image_encode_jpeg(c,image,q);
        image_free(image);
        if !blob {return test_jpeg_failure(c);}
        if image_error(c) || image_blob_width(blob)!=w || image_blob_height(blob)!=h ||
           load64(blob+24)!=(2|(q<<8)) || image_blob_quality(blob)!=q ||
           image_blob_size(blob)>load64(blob+16) || image_blob_size(blob)>67108864 {return 1;}
        image_context_free(c);
        if !test_jpeg_write(1,image_blob_data(blob),image_blob_size(blob)) {return 1;}
        image_blob_free(blob);
    }
    return 0;
}
