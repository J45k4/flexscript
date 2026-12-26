// File codecs run on the CPU. Upload each input once and download only
// the final filtered image. Size changes replace the working session.
import "../libs/image/rdna.flex";
import "lib/image-options.flex";

fn fr_help(fd) {
    h_print(fd,"fleximage-rdna KERNELS INPUT OUTPUT [operations ...] [--quality Q]\n");
    fi_filter_help(fd);return fd!=1;
}
fn fr_upload(c,dir,i) {
    let g=image_rdna_open(dir,image_width(i),image_height(i));
    if g && !image_rdna_upload(g,i) {g=image_rdna_close(g);}
    image_free(i);return g;
}
fn fr_filter(c,dir,g,op,args) {
    if h_equal(op,"--grayscale") {return image_rdna_grayscale(g);}
    if h_equal(op,"--equalize") {return image_rdna_equalize(g);}
    if h_equal(op,"--otsu") {return image_rdna_otsu(g);}
    if h_equal(op,"--sobel") {return image_rdna_sobel(g);}
    if h_equal(op,"--mask") {
        let mask=fr_upload(c,dir,fi_load(c,args));
        let ok=mask && image_rdna_apply_mask(g,mask);
        image_rdna_close(mask);return ok;
    }
    if h_equal(op,"--threshold") {return image_rdna_threshold(g,fi_int(args));}
    if h_equal(op,"--adaptive") {let r=fi_int(args);return image_rdna_adaptive_threshold(g,r,fi_int(args));}
    if h_equal(op,"--sharpen") {return image_rdna_sharpen(g,fi_int(args));}
    if h_equal(op,"--gaussian") {return image_rdna_gaussian(g,fi_int(args));}
    if h_equal(op,"--box") {return image_rdna_box_blur(g,fi_int(args));}
    if h_equal(op,"--median") {return image_rdna_median(g,fi_int(args));}
    if h_equal(op,"--denoise") {return image_rdna_denoise(g,fi_int(args));}
    if h_equal(op,"--erode") {return image_rdna_morphology(g,IMAGE_ERODE,fi_int(args));}
    if h_equal(op,"--dilate") {return image_rdna_morphology(g,IMAGE_DILATE,fi_int(args));}
    if h_equal(op,"--open") {return image_rdna_morphology(g,IMAGE_OPEN,fi_int(args));}
    if h_equal(op,"--close") {return image_rdna_morphology(g,IMAGE_CLOSE,fi_int(args));}
    if h_equal(op,"--canny") {let low=fi_int(args);return image_rdna_canny(g,low,fi_int(args));}
    if h_equal(op,"--bilateral") {
        let r=fi_int(args);let space=fi_int(args);
        return image_rdna_bilateral(g,r,space,fi_int(args));
    }
    if h_equal(op,"--unsharp") {
        let r=fi_int(args);let amount=fi_int(args);
        return image_rdna_unsharp_mask(g,r,amount,fi_int(args));
    }
    if h_equal(op,"--convolve") {
        let k=fi_kernel(args);return image_rdna_convolve(g,k+24,load64(k),load64(k+8),load64(k+16));
    }
    return 0;
}
fn fr_step(c,dir,g,op,args) {
    let w=image_rdna_width(g);let h=image_rdna_height(g);
    let orientation=0;let upscale=0;
    if h_equal(op,"--super") {upscale=1;w=2*w;h=2*h;}
    else if h_equal(op,"--resize") {w=fi_int(args);h=fi_int(args);}
    else if h_equal(op,"--fit") {
        let side=fi_int(args);
        if side<1 || side>16384 {return 0;}
        if w<=side && h<=side {return g;}
        if w>=h {h=h*side/w;w=side;if !h {h=1;}}
        else {w=w*side/h;h=side;if !w {w=1;}}
    }else if h_equal(op,"--orient") {
        orientation=fi_int(args);
        if orientation<1 || orientation>8 {return 0;}
        if orientation>=5 {let tmp=w;w=h;h=tmp;}
    }else {
        if fr_filter(c,dir,g,op,args) {return g;}
        return 0;
    }
    let out=g;
    if w!=image_rdna_width(g) || h!=image_rdna_height(g) {out=image_rdna_open(dir,w,h);}
    if !out {return 0;}
    let ok=0;
    if orientation {ok=image_rdna_orient(g,out,orientation);}
    else if upscale {ok=image_rdna_super_resolution(g,out);}
    else {ok=image_rdna_resize(g,out);}
    if !ok {
        if out!=g {image_rdna_close(out);}
        return 0;
    }
    if g!=out {image_rdna_close(g);}
    return out;
}
fn main(argc,argv) {
    if argc==2 && h_equal(load64(argv+8),"--help") {return fr_help(1);}
    if argc<4 {return fr_help(2);}
    let args=h_take(16);store64(args,argv+8);store64(args+8,argv+argc*8);
    let c=image_context_scalar();h_assert(c,"image context");
    let dir=fi_arg(args);let input=fi_load(c,args);let path=fi_arg(args);
    let quality=fi_default_quality(path);
    if !hsa_open() {h_die(hsa_error());}
    let g=fr_upload(c,dir,input);
    if !g {hsa_close();h_die("Cannot open image kernels or upload input at this size");}
    while fi_more(args) {
        let op=fi_arg(args);
        if h_equal(op,"--quality") {quality=fi_quality(args);}
        else {
            let next=fr_step(c,dir,g,op,args);
            if !next {
                image_rdna_close(g);hsa_close();
                h_die(h_cat("Invalid or failed RDNA operation ",op));
            }
            g=next;
        }
    }
    let out=image_rdna_read(c,g);
    image_rdna_close(g);hsa_close();
    fi_require(c,out && image_save(c,out,path,quality));
    image_free(out);return image_context_free(c);
}
