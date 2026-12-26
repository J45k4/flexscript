// Device readback is confined to this CPU oracle.
import "../../scripts/lib/host.flex";
import "../../libs/image/rdna.flex";
import "../../libs/image/edges.flex";
import "../../libs/image/mask.flex";
import "../../libs/scene/world.flex";

global ir_checks=0;
fn ir_equal(name,a,b,n) {
    let pos=bytes_common_prefix(a,b,n);
    if pos<n {
        h_print(2,h_cat3(name," mismatch at byte ",h_int(pos)));
        h_print(2,h_cat(" CPU ",h_int(load8(a+pos))));
        h_die(h_cat(" GPU ",h_int(load8(b+pos))));
    }
    ir_checks=ir_checks+1;return 0;
}
fn ir_check(c,g,name,ok,expected) {
    h_assert(ok && expected,name);
    let result=image_rdna_read(c,g);
    h_assert(result && image_width(result)==image_width(expected) &&
             image_height(result)==image_height(expected) &&
             image_has_alpha(result)==image_has_alpha(expected),name);
    ir_equal(name,image_pixels(expected),image_pixels(result),image_rdna_bytes(g));
    image_free(result);image_free(expected);return 0;
}
fn ir_linear(c,dir) {
    let g=image_rdna_open(dir,256,256);let linear=hsa_alloc_gpu(65536*8);
    let world=scene_new(1,1,1);
    h_assert(g && linear && world,"linear texture fixture");
    let mat=scene_material(world,sc_rgb(4096,4096,4096),0,1000,0);
    let bytes=65536*8;let raw=h_take(bytes);
    let src=image_create(c,256,256,1);let p=image_pixels(src);
    let lut=h_take(2048);let j=0;
    while j<256 {store64(lut+8*j,comp_srgb8_linear(j));j=j+1;}
    j=0;
    while j<65536 {
        let r=j&255;let b=j>>8;let green=255-r;let a=r^b;
        bytes_store32(p+4*j,r|(green<<8)|(b<<16)|(a<<24));
        store64(raw+8*j,load64(lut+8*r)|(load64(lut+8*green)<<16)|(load64(lut+8*b)<<32)|
                         (((4096*a+127)/255)<<48));
        j=j+1;
    }
    h_assert(!image_rdna_to_linear(g,linear,bytes) && image_rdna_upload(g,src) &&
             !image_rdna_to_linear(g,linear,bytes-1) && !image_rdna_to_linear(g,linear+4,bytes) &&
             !image_rdna_to_linear(g,image_rdna_pixels(g),bytes) &&
             !image_rdna_from_linear(g,linear,bytes,1,-1,0) &&
             !image_rdna_from_linear(g,linear,bytes,1,4096,3),"linear plane checks");
    let dst=h_take(bytes);
    h_assert(image_rdna_to_linear(g,linear,bytes) && scene_texture(world,mat,linear,256,256) &&
             !hsa_download(dst,linear,bytes),"linear material upload");
    ir_equal("sRGB to linear",raw,dst,bytes);
    ir_check(c,g,"texture round trip",image_rdna_from_linear(g,linear,bytes,1,4096,COMP_TONE_CLIP),src);
    h_assert(image_rdna_sobel(g) && image_rdna_to_linear(g,linear,bytes) &&
             scene_untexture(world,mat,linear),"refresh borrowed material texture");
    scene_drop(world);
    // Test all 65536 input codes, including values above nominal white.
    j=0;
    while j<65536 {
        store64(raw+8*j,j|((65535-j)<<16)|(((j*151)&65535)<<32)|(j<<48));j=j+1;
    }
    h_assert(!hsa_upload(linear,raw,bytes),"HDR fixture");
    j=0;
    while j<5 {
        let curve=j%3;let gain=4096;if j>2 {gain=16384;}
        let expected=image_create(c,256,256,0);
        h_assert(comp_display_curve(256,256,raw,image_pixels(expected),gain,curve),"tone oracle");
        ir_check(c,g,"linear to sRGB",image_rdna_from_linear(g,linear,bytes,0,gain,curve),expected);
        j=j+1;
    }
    hsa_free(linear);image_rdna_close(g);return 0;
}
fn ir_geometry(c,dir,w,h,dw,dh,alpha) {
    let g=image_rdna_open(dir,w,h);let out=image_rdna_open(dir,dw,dh);
    let i=image_create(c,w,h,alpha);h_assert(g && out && i,"geometry fixture");
    let k=0;let seed=1;
    while k<w*h {
        seed=(seed*1664525+1013904223)&4294967295;
        let v=seed;if !alpha {v=v|0xff000000;}
        bytes_store32(image_pixels(i)+4*k,v);k=k+1;
    }
    h_assert(image_rdna_upload(g,i) && !image_rdna_orient(g,out,9) &&
             !image_rdna_orient(g,out,0) && !image_rdna_resize(g,0),"geometry controls");
    ir_check(c,out,"resize",image_rdna_resize(g,out),image_resize(c,i,dw,dh));
    ir_check(c,out,"resize cached",image_rdna_resize(g,out),image_resize(c,i,dw,dh));
    ir_check(c,g,"retained input",image_rdna_resize(g,g),image_clone(c,i));
    if w!=h && w==dh && h==dw {
        h_assert(!image_rdna_orient(g,g,5) && !image_rdna_orient(g,out,4),"orientation dimensions");
        k=1;
        while k<=8 {
            let dst=g;if k>=5 {dst=out;}
            h_assert(image_rdna_upload(g,i),"rotation source");
            ir_check(c,dst,"EXIF",image_rdna_orient(g,dst,k),image_orient(c,i,k));k=k+1;
        }
    }
    image_free(i);image_rdna_close(out);image_rdna_close(g);return 0;
}
fn ir_test(c,dir,w,h,alpha) {
    let g=image_rdna_open(dir,w,h);h_assert(g,"load image kernels");
    let i=image_create(c,w,h,alpha);let n=w*h*4;
    let src=image_pixels(i);let j=0;let seed=3557;
    while j<n {
        seed=(seed*1664525+1013904223)&4294967295;
        let v=seed>>24;if !alpha && (j&3)==3 {v=255;}
        store8(src+j,v);j=j+1;
    }
    h_assert(!image_rdna_pixels(g) && !image_rdna_read(c,g) && !image_rdna_sobel(g),"empty session");
    h_assert(!image_rdna_upload(g,0) && image_rdna_upload(g,i),"upload");
    let p=image_rdna_pixels(g);
    h_assert(!image_rdna_bind(g,p,n-1,alpha) && !image_rdna_bind(g,p+1,n,alpha),"plane bounds");
    if n>4 {h_assert(!image_rdna_bind(g,p+4,n,alpha),"partial alias");}
    h_assert(!image_rdna_threshold(g,256) && !image_rdna_median(g,8) &&
        !image_rdna_gaussian(g,-1) && !image_rdna_sharpen(g,257) &&
        !image_rdna_unsharp_mask(g,12,512,0) && !image_rdna_bilateral(g,2,0,9) &&
        !image_rdna_box_blur(g,64) && !image_rdna_adaptive_threshold(g,0,1) &&
        !image_rdna_adaptive_threshold(g,2,-256) && !image_rdna_apply_mask(g,0) &&
        !image_rdna_morphology(g,4,0) && !image_rdna_bins(g,-1) &&
        !image_rdna_convolve(g,0,1,1,0) && image_rdna_pixels(g)==p,"bad controls");
    let back=hsa_alloc_gpu(n+16);h_assert(back && !hsa_zero_gpu(back,n+16),"allocate");
    h_assert(!image_rdna_copy(g,back,n-1) && image_rdna_copy(g,back,n),"device copy");
    let ref=h_take(2048);let hist=h_take(2048);
    j=0;
    while j<5 {
        h_assert(image_histogram(i,j,ref) && image_rdna_histogram(g,j,hist),"histogram");
        if bytes_common_prefix(ref,hist,2048)!=2048 {
            let sum=0;let k=0;while k<256 {sum=sum+load64(hist+8*k);k=k+1;}
            h_print(2,h_cat3(h_int(w)," x ",h_int(h)));h_print(2,h_cat3(" ch ",h_int(j),h_cat3(" total ",h_int(sum),"\n")));
        }
        ir_equal("histogram",ref,hist,2048);j=j+1;
    }
    h_assert(image_rdna_pixels(g)==p,"histogram is read only");
    h_assert(!image_rdna_bind(g,image_rdna_bins(g,0),n,0),"reject histogram as a pixel plane");
    h_assert(image_rdna_otsu_level(g)==image_otsu_level(c,i),"exact Otsu threshold");
    ir_check(c,g,"otsu",image_rdna_otsu(g),image_otsu(c,i));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"equalize",image_rdna_equalize(g),image_equalize(c,i));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"self mask",image_rdna_apply_mask(g,g),image_apply_mask(c,i,i));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"gray",image_rdna_grayscale(g),image_grayscale(c,i));
    h_assert(image_rdna_bind(g,back,n,alpha),"bind");
    ir_check(c,g,"threshold",image_rdna_threshold(g,127),image_threshold(c,i,127));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"sobel",image_rdna_sobel(g),image_sobel(c,i));
    j=0;
    while j<=255 {
        image_rdna_bind(g,back,n,alpha);
        ir_check(c,g,"canny",image_rdna_canny(g,j/3,j),image_canny(c,i,j/3,j));
        j=j+51;
    }
    let k=h_take(225*8);j=0;
    while j<225 {store64(k+8*j,(j*23+1)%19-9);j=j+1;}
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"convolve",image_rdna_convolve(g,k,5,18,89),image_convolve(c,i,k,5,18,89));
    j=0;while j<225 {store64(k+8*j,32768);j=j+1;}
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"15x15",image_rdna_convolve(g,k,15,16777216,-2),image_convolve(c,i,k,15,16777216,-2));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"sharpen",image_rdna_sharpen(g,171),image_sharpen(c,i,171));
    j=0;
    while j<4 {
        image_rdna_bind(g,back,n,alpha);
        let radius=j+1;if !j {radius=63;}
        ir_check(c,g,"morphology",image_rdna_morphology(g,j,radius),image_morphology(c,i,j,radius));
        j=j+1;
    }
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"gaussian",image_rdna_gaussian(g,11),image_gaussian(c,i,11));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"unsharp",image_rdna_unsharp_mask(g,3,614,17),image_unsharp_mask(c,i,3,614,17));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"unsharp max",image_rdna_unsharp_mask(g,11,1024,0),image_unsharp_mask(c,i,11,1024,0));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"bilateral",image_rdna_bilateral(g,2,3,52),image_bilateral(c,i,2,3,52));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"bilateral max",image_rdna_bilateral(g,7,255,255),image_bilateral(c,i,7,255,255));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"box",image_rdna_box_blur(g,63),image_box_blur(c,i,63));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"adaptive",image_rdna_adaptive_threshold(g,3,-7),image_adaptive_threshold(c,i,3,-7));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"adaptive max",image_rdna_adaptive_threshold(g,63,11),image_adaptive_threshold(c,i,63,11));
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,g,"median",image_rdna_median(g,7),image_median(c,i,7));
    image_rdna_bind(g,back,n,alpha);
    let a=image_median(c,i,1);let b=image_gaussian(c,a,2);let d=image_sobel(c,b);
    ir_check(c,g,"chain",image_rdna_median(g,1) && image_rdna_gaussian(g,2) && image_rdna_sobel(g),d);
    image_free(a);image_free(b);
    let up=image_rdna_open(dir,2*w,2*h);h_assert(up,"open 2x");
    h_assert(!image_rdna_super_resolution(g,g) && !image_rdna_denoise(g,101),"restoration bounds");
    j=0;
    while j<=100 {
        image_rdna_bind(g,back,n,alpha);
        ir_check(c,g,"denoise",image_rdna_denoise(g,j),image_denoise(c,i,j));
        j=j+20;
    }
    image_rdna_bind(g,back,n,alpha);
    ir_check(c,up,"2x",image_rdna_super_resolution(g,up),image_super_resolution(c,i));
    ir_check(c,up,"2x cached",image_rdna_super_resolution(g,up),image_super_resolution(c,i));
    ir_check(c,g,"denoise after 2x",image_rdna_denoise(g,75),image_denoise(c,i,75));
    // Alternate models as a movie does. Check that changing the denoise
    // strength leaves cached reconstruction coefficients untouched.
    j=0;
    while j<3 {
        let strength=75;if j {strength=12;}
        let clean=image_denoise(c,i,strength);let large=image_super_resolution(c,clean);
        ir_check(c,up,"movie chain",image_rdna_bind(g,back,n,alpha) && image_rdna_denoise(g,strength) &&
                 image_rdna_super_resolution(g,up) && image_rdna_sharpen(up,32),image_sharpen(c,large,32));
        image_free(large);image_free(clean);j=j+1;
    }
    image_rdna_close(up);
    let tmp=h_take(n+16);
    h_assert(!hsa_download(tmp,back,n+16) && !load64(tmp+n) && !load64(tmp+n+8),"guard");
    ir_equal("immutable texture",src,tmp,n);
    hsa_free(back);image_rdna_close(g);image_free(i);return 0;
}
fn main(argc,argv) {
    h_assert(argc==2,"rdna KERNEL_DIR");let dir=load64(argv+8);
    h_assert(!image_rdna_open(dir,1,1),"closed HSA");
    if !hsa_open() {h_die(hsa_error());}
    h_assert(!image_rdna_open("",1,1) && !image_rdna_open(dir,0,1) &&
             !image_rdna_open(dir,8192,8192),"bad session");
    let c=image_context();h_assert(c,"context");
    ir_test(c,dir,1,1,1);ir_test(c,dir,1,11,0);ir_test(c,dir,17,1,1);
    ir_test(c,dir,67,31,1);ir_test(c,dir,256,64,0);ir_test(c,dir,257,107,1);
    ir_test(c,dir,640,360,0);ir_linear(c,dir);
    ir_geometry(c,dir,19,87,87,19,1);ir_geometry(c,dir,513,261,123,48,0);
    ir_geometry(c,dir,67,69,301,217,1);ir_geometry(c,dir,3,8192,623,3,1);
    ir_geometry(c,dir,1,1,257,17,1);ir_geometry(c,dir,73,71,1,1,1);
    ir_geometry(c,dir,128,64,128,64,1);
    h_print(1,h_cat3("Image parity on ",hsa_device_name(),h_cat3(" passed ",h_int(ir_checks)," checks\n")));
    image_context_free(c);return hsa_close();
}
