// Optional fixed-size RGBA8 processing on an existing gfx1201 HSA session.
// The first 64 bytes are the eight launch words, starting with w and h.
// Current plane and alpha at 64/72. Owned ping-pong buffers at 80/88.
// Device coefficients and histogram at 96/104, twelve modules at 112..200.
// The host weights at 208 hold up to 23 binomial taps. Restoration uses
// the workspace and cached key at 392/400. Multi-pass operations share
// one lazily grown scratch plane and capacity at 408/416.
// Color LUT and exposure key at 424/432. Axis plans at 440..464.
import "../../lib/hsa-module.flex";
import "filters.flex";
import "rdna-restore.flex";
import "rdna-linear.flex";
import "rdna-geometry.flex";

global IM_RDNA_SIZE=472;

fn image_rdna_close(g) {
    if g>0 {
        let i=112;
        while i<=200 {hsa_unload_module(load64(g+i));i=i+8;}
        i=80;
        while i<=104 {hsa_free(load64(g+i));i=i+8;}
        hsa_free(load64(g+392));hsa_free(load64(g+408));
        hsa_free(load64(g+424));hsa_free(load64(g+440));
        syscall(11,g,IM_RDNA_SIZE,0,0,0,0);
    }
    return 0;
}
fn image_rdna_open(dir,w,h) {
    if dir<=0 || !hsa_is_open || hsa_pending_sync ||
       bytes_common_prefix(hsa_device_name(),"gfx1201",8)!=8 ||
       w<1 || h<1 || w>16384 || h>16384 || w*h>16777216 {return 0;}
    let g=alloc(IM_RDNA_SIZE);if g<=0 {return 0;}
    store64(g,w);store64(g+8,h);
    store64(g+112,hsa_module_from_dir(dir,"im_pixels.hsaco"));
    store64(g+120,hsa_module_from_dir(dir,"im_convolve.hsaco"));
    store64(g+128,hsa_module_from_dir(dir,"im_separable.hsaco"));
    store64(g+136,hsa_module_from_dir(dir,"im_median.hsaco"));
    store64(g+144,hsa_module_from_dir(dir,"im_histogram.hsaco"));
    store64(g+152,hsa_module_from_dir(dir,"im_restore.hsaco"));
    store64(g+160,hsa_module_from_dir(dir,"im_canny.hsaco"));
    store64(g+168,hsa_module_from_dir(dir,"im_link.hsaco"));
    store64(g+176,hsa_module_from_dir(dir,"im_box.hsaco"));
    store64(g+184,hsa_module_from_dir(dir,"im_bilateral.hsaco"));
    store64(g+192,hsa_module_from_dir(dir,"im_linear.hsaco"));
    store64(g+200,hsa_module_from_dir(dir,"im_geometry.hsaco"));
    let i=112;
    while i<=200 {if !load64(g+i) {return image_rdna_close(g);}i=i+8;}
    store64(g+80,hsa_alloc_gpu(4*w*h));
    store64(g+88,hsa_alloc_gpu(4*w*h));
    store64(g+96,hsa_alloc_gpu(8192));
    if !load64(g+80) || !load64(g+88) || !load64(g+96) {return image_rdna_close(g);}
    return g;
}
fn image_rdna_width(g) {if g<=0 {return 0;}return load64(g);}
fn image_rdna_height(g) {if g<=0 {return 0;}return load64(g+8);}
fn image_rdna_bytes(g) {return image_rdna_width(g)*image_rdna_height(g)*4;}
fn image_rdna_pixels(g) {if g<=0 {return 0;}return load64(g+64);}
fn im_rdna_ready(g) {return g>0 && hsa_is_open && !hsa_pending_sync;}
fn im_rdna_source(g) {return im_rdna_ready(g) && load64(g+64)!=0;}
fn im_rdna_scratch(g,n) {
    if load64(g+416)<n {
        let next=hsa_alloc_gpu(n);if !next {return 0;}
        hsa_free(load64(g+408));store64(g+408,next);store64(g+416,n);
    }
    return load64(g+408);
}
fn im_rdna_plane(g,p,n) {
    if !im_rdna_ready(g) || p<=0 || (p&3) || n<image_rdna_bytes(g) {return 0;}
    // Partial aliasing of either work plane would race the next dispatch.
    let bytes=image_rdna_bytes(g);let a=load64(g+80);let b=load64(g+88);
    if p>a-bytes && p<a+bytes && p!=a {return 0;}
    if p>b-bytes && p<b+bytes && p!=b {return 0;}
    let hist=load64(g+104);
    if hist && p>hist-bytes && p<hist+65*2048 {return 0;}
    return p<=0x7fffffffffffffff-bytes;
}
// The caller must keep a borrowed GPU-readable texture alive while current.
// A nontrivial pass replaces it with an owned result. Identity operations
// may keep the borrowed input current. No filter writes through this pointer.
fn image_rdna_bind(g,texture,bytes,alpha) {
    if !im_rdna_plane(g,texture,bytes) {return 0;}
    store64(g+64,texture);store64(g+72,alpha!=0);return 1;
}
fn im_rdna_target(g) {
    if load64(g+64)==load64(g+80) {return load64(g+88);}
    return load64(g+80);
}
fn image_rdna_upload(g,i) {
    if !im_rdna_ready(g) || !im_image_valid(i) || image_width(i)!=load64(g) ||
       image_height(i)!=load64(g+8) {return 0;}
    let p=im_rdna_target(g);
    if hsa_upload(p,image_pixels(i),image_rdna_bytes(g)) {return 0;}
    store64(g+64,p);store64(g+72,image_has_alpha(i));return 1;
}
fn image_rdna_read(c,g) {
    if !im_rdna_source(g) {return im_fail(c,"No completed GPU image");}
    let out=image_create(c,load64(g),load64(g+8),load64(g+72));
    if out && hsa_download(image_pixels(out),load64(g+64),image_rdna_bytes(g)) {
        image_free(out);return im_fail(c,"Cannot read GPU image");
    }
    return out;
}
// Optional device-to-device copy into an existing writable renderer texture.
fn image_rdna_copy(g,dst,bytes) {
    if !im_rdna_source(g) || !im_rdna_plane(g,dst,bytes) {return 0;}
    let src=load64(g+64);let n=image_rdna_bytes(g);
    if dst==src {return 1;}
    if dst>src-n && dst<src+n {return 0;}
    return !hsa_call("hsa_memory_copy",dst,src,n,0,0,0);
}
fn im_rdna_launch(g,module,src,dst) {
    let w=load64(g);let h=load64(g+8);
    // The compiler guards the flattened launch index against count before
    // entering kernel(). Include row padding here, then mask it in the kernel.
    let gx=(w+63)/64;
    return !hsa_dispatch_3d(module,gx,h,1,64,1,1,0,src,dst,gx*64*h,g,1);
}
fn im_rdna_pass(g,offset,a,b,c,d) {
    if !im_rdna_source(g) {return 0;}
    store64(g+16,a);store64(g+24,b);store64(g+32,c);store64(g+40,d);
    let dst=im_rdna_target(g);
    if !im_rdna_launch(g,load64(g+offset),load64(g+64),dst) {return 0;}
    store64(g+64,dst);return 1;
}
fn image_rdna_grayscale(g) {return im_rdna_pass(g,112,0,0,0,0);}
fn image_rdna_threshold(g,level) {
    if level<0 || level>255 {return 0;}
    return im_rdna_pass(g,112,1,level,0,0);
}
fn image_rdna_sobel(g) {return im_rdna_pass(g,112,2,0,0,0);}
fn image_rdna_apply_mask(g,mask) {
    if !im_rdna_source(g) || !im_rdna_source(mask) || load64(g)!=load64(mask) ||
       load64(g+8)!=load64(mask+8) {return 0;}
    let p=image_rdna_pixels(mask);let n=image_rdna_bytes(g);let dst=im_rdna_target(g);
    if p>dst-n && p<dst+n {return 0;}
    if !im_rdna_pass(g,112,6,p,0,0) {return 0;}
    store64(g+72,1);return 1;
}
fn image_rdna_convolve(g,kernel,side,divisor,bias) {
    if !im_rdna_source(g) || !im_filter_kernel(kernel,side,divisor,bias) {return 0;}
    let k=load64(g+96);if hsa_upload(k,kernel,side*side*8) {return 0;}
    return im_rdna_pass(g,120,side,k,divisor,bias);
}
fn image_rdna_sharpen(g,amount) {
    if !im_rdna_source(g) || amount<0 || amount>256 {return 0;}
    let k=g+208;let j=0;
    while j<9 {store64(k+8*j,-amount*(j&1));j=j+1;}
    store64(k+32,256+4*amount);
    return image_rdna_convolve(g,k,3,256,0);
}
fn im_rdna_lines(g,op,radius) {
    return im_rdna_pass(g,128,op,radius,0,load64(g+96)) &&
           im_rdna_pass(g,128,op,radius,1,load64(g+96));
}
fn im_rdna_binomial(g,radius) {
    let j=0;let weight=1;
    while j<=2*radius {
        store64(g+208+8*j,weight);
        weight=weight*(2*radius-j)/(j+1);j=j+1;
    }
    return !hsa_upload(load64(g+96),g+208,8*(2*radius+1));
}
fn image_rdna_gaussian(g,radius) {
    if !im_rdna_source(g) || radius<0 || radius>11 {return 0;}
    if !radius {return 1;}
    return im_rdna_binomial(g,radius) && im_rdna_lines(g,2,radius);
}
fn image_rdna_unsharp_mask(g,radius,amount,threshold) {
    if !im_rdna_source(g) || radius<0 || radius>11 || amount<0 || amount>1024 ||
       threshold<0 || threshold>255 {return 0;}
    if !radius || !amount {return 1;}
    let tmp=im_rdna_scratch(g,image_rdna_bytes(g));
    if !tmp || !im_rdna_binomial(g,radius) {return 0;}
    let src=image_rdna_pixels(g);let dst=im_rdna_target(g);let mod=load64(g+128);
    store64(g+16,2);store64(g+24,radius);store64(g+32,0);store64(g+40,load64(g+96));
    if !im_rdna_launch(g,mod,src,dst) {return 0;}
    store64(g+32,1);
    if !im_rdna_launch(g,mod,dst,tmp) {return 0;}
    return im_rdna_pass(g,112,5,tmp,amount,threshold);
}
fn im_rdna_box(g,radius,adaptive,offset) {
    if !im_rdna_source(g) || radius<adaptive || radius>63 || offset< -255 || offset>255 {return 0;}
    if !radius {return 1;}
    let tmp=im_rdna_scratch(g,2*image_rdna_bytes(g));if !tmp {return 0;}
    store64(g+16,radius);store64(g+24,adaptive);store64(g+32,0);
    if !im_rdna_launch(g,load64(g+176),image_rdna_pixels(g),tmp) {return 0;}
    return im_rdna_pass(g,176,radius,adaptive,tmp,offset);
}
fn image_rdna_box_blur(g,radius) {return im_rdna_box(g,radius,0,0);}
fn image_rdna_adaptive_threshold(g,radius,offset) {return im_rdna_box(g,radius,1,offset);}
fn image_rdna_bilateral(g,radius,sigma_space,sigma_color) {
    if !im_rdna_source(g) || radius<0 || radius>7 || sigma_space<1 || sigma_space>255 ||
       sigma_color<1 || sigma_color>255 {return 0;}
    if !radius {return 1;}
    let axis=(2*radius+1)*(2*radius+1)*8;let n=axis+511*8;
    let table=alloc(n);if table<=0 {return 0;}
    let center=axis+255*8;let vram=load64(g+96);
    im_filter_bilateral_tables(table,table+center,radius,sigma_space,sigma_color);
    let status=hsa_upload(vram,table,n);syscall(11,table,n,0,0,0,0);
    return !status && im_rdna_pass(g,184,radius,vram,vram+center,0);
}
fn image_rdna_morphology(g,op,radius) {
    if !im_rdna_source(g) || op<0 || op>3 || radius<0 || radius>63 {return 0;}
    if !radius {return 1;}
    if !im_rdna_lines(g,op&1,radius) {return 0;}
    if op>=2 {return im_rdna_lines(g,1-(op&1),radius);}
    return 1;
}
fn image_rdna_median(g,radius) {
    if radius<0 || radius>7 {return 0;}
    if !radius {return im_rdna_source(g);}
    return im_rdna_pass(g,136,radius,0,0,0);
}
// Leave all 256 i64 bins in VRAM until the next histogram or close. No
// pixel traffic to the CPU, even when the caller requests the small result.
fn image_rdna_bins(g,channel) {
    if !im_rdna_source(g) || channel<0 || channel>4 {return 0;}
    let banks=load64(g+104);
    if !banks {
        banks=hsa_alloc_gpu(65*2048);if !banks {return 0;}
        store64(g+104,banks);
    }
    let mod=load64(g+144);let out=banks+64*2048;
    store64(g+16,channel);store64(g+24,0);
    if hsa_zero_gpu(banks,64*2048) || !im_rdna_launch(g,mod,load64(g+64),banks) {return 0;}
    store64(g+24,1);
    if hsa_dispatch_3d(mod,4,1,1,64,1,1,0,banks,out,256,g,1) {return 0;}
    return out;
}
fn image_rdna_histogram(g,channel,out) {
    if out<=0 || (out>g-2048 && out<g+IM_RDNA_SIZE) {return 0;}
    let bins=image_rdna_bins(g,channel);
    return bins && !hsa_download(out,bins,2048);
}
fn im_rdna_tone_table(g,stage) {
    let bins=image_rdna_bins(g,IMAGE_LUMA);if !bins {return 0;}
    let scratch=load64(g+96);store64(g+24,stage);
    if hsa_dispatch_3d(load64(g+144),1,1,1,64,1,1,0,bins,scratch,1,g,1) {return 0;}
    if stage==2 {return scratch;}
    return bins;
}
fn image_rdna_otsu_level(g) {
    let level=im_rdna_tone_table(g,2);
    if !level || hsa_download(g+208,level,8) {return -1;}
    return load64(g+208);
}
fn image_rdna_otsu(g) {
    let level=im_rdna_tone_table(g,2);
    return level && im_rdna_pass(g,112,3,level,0,0);
}
fn image_rdna_equalize(g) {
    let lut=im_rdna_tone_table(g,3);
    return lut && im_rdna_pass(g,112,4,lut,0,0);
}

// Keep the source plane unchanged for alpha. Reuse the destination and
// one scratch plane for smoothing, gradients, thinning and exact hysteresis.
fn image_rdna_canny(g,low,high) {
    if !im_rdna_source(g) || low<0 || high<low || high>255 {return 0;}
    let tmp=im_rdna_scratch(g,image_rdna_bytes(g));if !tmp {return 0;}
    let src=image_rdna_pixels(g);let dst=im_rdna_target(g);let mod=load64(g+160);
    store64(g+24,low*low);store64(g+32,high*high);store64(g+40,tmp);
    store64(g+16,0);if !im_rdna_launch(g,mod,src,dst) {return 0;}
    store64(g+16,1);if !im_rdna_launch(g,mod,dst,tmp) {return 0;}
    store64(g+16,2);if !im_rdna_launch(g,mod,tmp,dst) {return 0;}
    store64(g+16,3);if !im_rdna_launch(g,mod,dst,tmp) {return 0;}
    let w=load64(g);let h=load64(g+8);let s=1;
    while low<high && (s<w || s<h) {
        let gx=(w+128*s-1)/(128*s);let gy=(h+2*s-1)/(2*s);
        store64(g+16,s);
        if hsa_dispatch_3d(load64(g+168),gx,gy,1,64,1,1,0,tmp,tmp,gx*gy*64,g,1) {return 0;}
        s=s*2;
    }
    return im_rdna_pass(g,160,4,0,0,tmp);
}
