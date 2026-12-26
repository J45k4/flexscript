import "../../libs/image/vp8enc.flex";

// Test-only raw interface. Stdin is four little-endian uint32 values
// (width, height, quality, flags) followed by packed RGBA8. Stdout is
// exactly one raw VP8 key frame. No image loader participates in the test.
// Flags select alpha (1) and a guarded, padded copy of the source (2).
fn ivp8e_test_transfer(write,p,n) {
    while n>0 {
        let r=syscall(write,write,p,n,0,0,0);
        if r>0 {p=p+r;n=n-r;}else if r!=-4 {return 0;}
    }
    return 1;
}
fn ivp8e_test_guard(c,image,q) {
    let w=image_width(image);let h=image_height(image);let stride=w*4+13;
    let n=h*stride-13;let pages=(n+4095)&-4096;
    let region=alloc(pages+4096);let view=alloc(48);
    if region<=0 || view<=0 {return 0;}
    let p=region+pages-n;
    let row=0;
    while row<h {
        bytes_copy(p+stride*row,image_pixels(image)+4*w*row,w*4);
        row=row+1;
    }
    // The final pixel ends at the inaccessible page. Protect the rest
    // against writes and check that a short last row is rejected.
    if syscall(10,region+pages,4096,0,0,0,0) || syscall(10,region,pages,1,0,0,0) {return 0;}
    bytes_copy(view,image,48);store64(view+16,stride);store64(view+24,p);
    store64(view+32,n-1);
    im_ok(c);
    if im_encode_vp8(c,view,q) || !image_error(c) {return 0;}
    store64(view+32,n);
    let blob=im_encode_vp8(c,view,q);
    syscall(11,region,pages+4096,0,0,0,0);syscall(11,view,48,0,0,0,0);
    return blob;
}
fn ivp8e_test_arithmetic() {
    let mem=alloc(1024);if mem<=0 {return 1;}
    // Compare every possible byte difference in the packed SAD routine
    // against a scalar sum. Use different alignments and adjacent signs.
    let a=mem+1;let b=mem+263;let k=0;
    while k<256 {
        let i=0;let sum=0;
        while i<256 {
            let v=(97*i+k)&255;
            store8(a+i,i);store8(b+i,v);
            if i<v {sum=sum+v-i;}else {sum=sum+i-v;}
            i=i+1;
            if (i==16 || i==128 || i==256) && ivp8e_sad(a,b,i)!=sum {return 2;}
        }
        k=k+1;
    }
    bytes_fill(a,0,256);bytes_fill(b,255,256);
    if ivp8e_sad(a,b,256)!=65280 {return 3;}
    // A carry ripples through two full bytes. The next output byte
    // overflows the bounded writer and must leave the guard intact.
    let w=mem+528;let p=w+64;store8(p+4,91);
    ivp8e_writer(w,p,p+4);
    ivp8e_byte(w,6);ivp8e_byte(w,255);ivp8e_byte(w,255);ivp8e_byte(w,256);
    if bytes_load32(p)!=7 || load64(w+48) {return 4;}
    if ivp8e_finish(w)>=0 || load8(p+4)!=91 {return 5;}
    syscall(11,mem,1024,0,0,0,0);return 0;
}
// Stress the 19-bit prediction partition with many local edges. Generate
// the 40 MP source here to avoid a second full-size copy in the caller.
fn ivp8e_test_large() {
    let c=image_context_scalar();if !c {return 1;}
    let image=image_create(c,8000,5000,0);if !image {return 2;}
    let p=image_pixels(image);let y=0;
    while y<5000 {
        let x=0;
        while x<8000 {
            let v=((x*5+y*9)^((x>>2)*7))&255;
            bytes_store32(p,v*0x010101|0xff000000);p=p+4;x=x+1;
        }
        y=y+1;
    }
    let blob=im_encode_vp8(c,image,75);image_free(image);
    if !blob || image_error(c) {return 3;}
    image_context_free(c);
    let ok=ivp8e_test_transfer(1,image_blob_data(blob),image_blob_size(blob));
    image_blob_free(blob);
    if !ok {return 4;}return 0;
}
fn main(argc,argv) {
    if argc>1 {
        if bytes_common_prefix(load64(argv+8),"--large",8)==8 {return ivp8e_test_large();}
        return ivp8e_test_arithmetic();
    }
    let c=image_context_scalar();if !c {return 1;}
    let hdr=alloc(16);if hdr<=0 || !ivp8e_test_transfer(0,hdr,16) {return 2;}
    let w=bytes_load32(hdr);let h=bytes_load32(hdr+4);
    let q=bytes_load32(hdr+8);let flags=bytes_load32(hdr+12);
    if q==0xffffffff {q=-1;}
    let image=image_create(c,w,h,flags&1);
    if !image || !ivp8e_test_transfer(0,image_pixels(image),w*h*4) {return 3;}
    let blob=0;
    if flags&2 {blob=ivp8e_test_guard(c,image,q);}
    else {blob=im_encode_vp8(c,image,q);}
    image_free(image);
    if !blob {
        if !image_error(c) || !load8(image_error(c)) {return 4;}
        image_context_free(c);return 5;
    }
    if image_error(c) || image_blob_width(blob)!=w || image_blob_height(blob)!=h ||
       image_blob_quality(blob)!=q || (load64(blob+24)&255)!=3 {return 6;}
    image_context_free(c);
    let ok=ivp8e_test_transfer(1,image_blob_data(blob),image_blob_size(blob));
    image_blob_free(blob);syscall(11,hdr,16,0,0,0,0);
    if !ok {return 7;}return 0;
}
