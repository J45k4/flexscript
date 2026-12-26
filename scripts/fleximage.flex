// Freestanding Linux x86-64 image tool. Apply operations in argument order.
// All codec, image, model and vision work uses the public library.
import "../libs/image.flex";
import "lib/image-options.flex";
global fi_number=0;

fn fi_help(fd) {
    h_print(fd,"fleximage INPUT OUTPUT [operations ...] [--quality Q]\n");
    fi_filter_help(fd);
    h_print(fd,"  --segment X Y W H   --cutout X Y W H   --scribbles LABELS\n");
    h_print(fd,"  --interpolate NEXT TIME    (0..65536, 32768 is halfway)\n");
    h_print(fd,"fleximage info INPUT  |  match FIRST NEXT  |  flow FIRST NEXT X Y\n");
    h_print(fd,"fleximage features INPUT  |  contours MASK THRESHOLD CONNECTIVITY\n");
    h_print(fd,"fleximage lines EDGES THRESHOLD MIN_VOTES MAX_LINES\n");
    h_print(fd,"fleximage track FIRST X Y W H NEXT [NEXT ...]\n");
    return fd!=1;
}
// Contours can have millions of coordinates. Stream records without
// retaining a string allocation for every field in the host arena.
fn fi_print(label,value) {
    if !fi_number {fi_number=h_take(32);}
    h_print(1,label);
    if value<0 {h_print(1,"-");value=-value;}
    h_write(1,fi_number,file_atomic_decimal(fi_number,value));return 0;
}
fn fi_features(c,i) {
    let f=fi_require(c,image_detect_features(c,i,1024,64,5));
    let j=0;
    while j<image_feature_count(f) {
        fi_print("{\"x\":",image_feature_x(f,j));fi_print(",\"y\":",image_feature_y(f,j));
        fi_print(",\"score\":",image_feature_score(f,j));
        fi_print(",\"cos_q15\":",image_feature_cos_q15(f,j));fi_print(",\"sin_q15\":",image_feature_sin_q15(f,j));
        h_print(1,"}\n");j=j+1;
    }
    return image_features_free(f);
}
fn fi_contours(c,i,args) {
    let level=fi_int(args);let conn=fi_int(args);
    let curves=fi_require(c,image_contours(c,i,level,conn));let k=0;
    while k<image_contours_count(curves) {
        let loop=image_contour(curves,k);
        fi_print("{\"label\":",image_contour_label(loop));fi_print(",\"hole\":",image_contour_is_hole(loop));
        fi_print(",\"area\":",image_contour_signed_area(loop));fi_print(",\"perimeter\":",image_contour_perimeter(loop));
        fi_print(",\"left\":",image_contour_left(loop));fi_print(",\"top\":",image_contour_top(loop));
        fi_print(",\"width\":",image_contour_width(loop));fi_print(",\"height\":",image_contour_height(loop));
        h_print(1,",\"points\":[");let j=0;
        while j<image_contour_point_count(loop) {
            if j {h_print(1,",");}
            fi_print("[",image_contour_x(loop,j));fi_print(",",image_contour_y(loop,j));h_print(1,"]");
            j=j+1;
        }
        h_print(1,"]}\n");k=k+1;
    }
    return image_contours_free(curves);
}
fn fi_lines(c,i,args) {
    let level=fi_int(args);let votes=fi_int(args);let limit=fi_int(args);
    let lines=fi_require(c,image_hough_lines(c,i,level,votes,limit));let j=0;
    while j<image_hough_count(lines) {
        let line=image_hough_line(lines,j);
        fi_print("{\"rho\":",image_hough_rho(line));fi_print(",\"theta\":",image_hough_theta(line));
        fi_print(",\"votes\":",image_hough_votes(line));h_print(1,"}\n");j=j+1;
    }
    return image_hough_free(lines);
}
fn fi_info(c,i) {
    let bins=h_take(2048);h_assert(image_histogram(i,IMAGE_LUMA,bins),"histogram");
    let features=fi_require(c,image_detect_features(c,i,1024,64,5));
    let threshold=image_otsu_level(c,i);if threshold<0 {h_die(image_error(c));}
    fi_print("{\"width\":",image_width(i));fi_print(",\"height\":",image_height(i));
    fi_print(",\"alpha\":",image_has_alpha(i));fi_print(",\"otsu\":",threshold);
    fi_print(",\"features\":",image_feature_count(features));image_features_free(features);
    h_print(1,",\"luma\":[");
    let k=0;
    while k<256 {if k {h_print(1,",");}h_print(1,h_int(load64(bins+k*8)));k=k+1;}
    h_print(1,"]}\n");return 0;
}
fn fi_match(c,i,next) {
    let a=fi_require(c,image_detect_features(c,i,1024,64,5));
    let b=fi_require(c,image_detect_features(c,next,1024,64,5));
    let m=fi_require(c,image_match_features(c,a,b,80,85,3));
    fi_print("{\"features_a\":",image_feature_count(a));fi_print(",\"features_b\":",image_feature_count(b));
    fi_print(",\"matches\":",image_match_count(m));fi_print(",\"inliers\":",image_match_inlier_count(m));
    fi_print(",\"a_q16\":",image_match_a_q16(m));fi_print(",\"b_q16\":",image_match_b_q16(m));
    fi_print(",\"tx_q16\":",image_match_tx_q16(m));fi_print(",\"ty_q16\":",image_match_ty_q16(m));
    h_print(1,"}\n");image_matches_free(m);image_features_free(a);image_features_free(b);return 0;
}
fn fi_flow(c,i,next,args) {
    let x=fi_int(args);let y=fi_int(args);
    h_assert(x>=0 && y>=0 && x<image_width(i) && y<image_height(i),"flow point outside image");
    let f=fi_require(c,image_flow(c,i,next));
    fi_print("{\"cut\":",image_flow_cut(f));fi_print(",\"dx_q16\":",image_flow_dx(f,x,y));
    fi_print(",\"dy_q16\":",image_flow_dy(f,x,y));fi_print(",\"confidence\":",image_flow_confidence(f,x,y));
    h_print(1,"}\n");image_flow_free(f);return 0;
}
fn fi_track(c,i,args) {
    let x=fi_int(args);let y=fi_int(args);let w=fi_int(args);let h=fi_int(args);
    let t=fi_require(c,image_tracker_create(c,i,x,y,w,h));
    h_assert(fi_more(args),"track requires a second image");
    let frame=1;
    while fi_more(args) {
        let next=fi_load(c,args);
        let ok=image_tracker_update(c,t,next,32,650);
        if !ok && image_error(c) {h_die(image_error(c));}
        fi_print("{\"frame\":",frame);fi_print(",\"x\":",image_tracker_x(t));fi_print(",\"y\":",image_tracker_y(t));
        fi_print(",\"confidence\":",image_tracker_confidence(t));fi_print(",\"lost\":",image_tracker_lost(t));
        h_print(1,"}\n");image_free(next);frame=frame+1;
    }
    image_tracker_free(t);return 0;
}
fn fi_filter(c,i,op,args) {
    if h_equal(op,"--grayscale") {return image_grayscale(c,i);}
    if h_equal(op,"--equalize") {return image_equalize(c,i);}
    if h_equal(op,"--otsu") {return image_otsu(c,i);}
    if h_equal(op,"--sobel") {return image_sobel(c,i);}
    if h_equal(op,"--super") {return image_super_resolution(c,i);}
    if h_equal(op,"--interpolate") || h_equal(op,"--mask") || h_equal(op,"--scribbles") {
        let second=fi_load(c,args);let out=0;
        if h_equal(op,"--mask") {out=image_apply_mask(c,i,second);}
        else if h_equal(op,"--scribbles") {out=image_segment_scribbles(c,i,second);}
        else {out=image_interpolate(c,i,second,fi_int(args));}
        image_free(second);return out;
    }
    if h_equal(op,"--segment") || h_equal(op,"--cutout") {
        let x=fi_int(args);let y=fi_int(args);let w=fi_int(args);let h=fi_int(args);
        let mask=image_segment(c,i,x,y,w,h);
        if !mask || h_equal(op,"--segment") {return mask;}
        let cutout=image_apply_mask(c,i,mask);image_free(mask);return cutout;
    }
    if h_equal(op,"--resize") {let w=fi_int(args);return image_resize(c,i,w,fi_int(args));}
    if h_equal(op,"--fit") {return image_fit(c,i,fi_int(args));}
    if h_equal(op,"--orient") {return image_orient(c,i,fi_int(args));}
    if h_equal(op,"--threshold") {return image_threshold(c,i,fi_int(args));}
    if h_equal(op,"--adaptive") {let r=fi_int(args);return image_adaptive_threshold(c,i,r,fi_int(args));}
    if h_equal(op,"--sharpen") {return image_sharpen(c,i,fi_int(args));}
    if h_equal(op,"--gaussian") {return image_gaussian(c,i,fi_int(args));}
    if h_equal(op,"--box") {return image_box_blur(c,i,fi_int(args));}
    if h_equal(op,"--median") {return image_median(c,i,fi_int(args));}
    if h_equal(op,"--denoise") {return image_denoise(c,i,fi_int(args));}
    if h_equal(op,"--erode") {return image_morphology(c,i,IMAGE_ERODE,fi_int(args));}
    if h_equal(op,"--dilate") {return image_morphology(c,i,IMAGE_DILATE,fi_int(args));}
    if h_equal(op,"--open") {return image_morphology(c,i,IMAGE_OPEN,fi_int(args));}
    if h_equal(op,"--close") {return image_morphology(c,i,IMAGE_CLOSE,fi_int(args));}
    if h_equal(op,"--canny") {let low=fi_int(args);return image_canny(c,i,low,fi_int(args));}
    if h_equal(op,"--bilateral") {
        let r=fi_int(args);let space=fi_int(args);
        return image_bilateral(c,i,r,space,fi_int(args));
    }
    if h_equal(op,"--unsharp") {
        let r=fi_int(args);let amount=fi_int(args);
        return image_unsharp_mask(c,i,r,amount,fi_int(args));
    }
    if h_equal(op,"--convolve") {
        let k=fi_kernel(args);return image_convolve(c,i,k+24,load64(k),load64(k+8),load64(k+16));
    }
    return im_fail(c,h_cat("unknown image operation ",op));
}
fn main(argc,argv) {
    if argc==2 && h_equal(load64(argv+8),"--help") {return fi_help(1);}
    if argc<3 {return fi_help(2);}
    let args=h_take(16);store64(args,argv+8);store64(args+8,argv+argc*8);
    let c=image_context();h_assert(c,"image context");
    let cmd=fi_arg(args);
    if h_equal(cmd,"info") || h_equal(cmd,"match") || h_equal(cmd,"flow") || h_equal(cmd,"track") ||
       h_equal(cmd,"contours") || h_equal(cmd,"features") || h_equal(cmd,"lines") {
        let i=fi_load(c,args);
        if h_equal(cmd,"info") {fi_info(c,i);}
        else if h_equal(cmd,"features") {fi_features(c,i);}
        else if h_equal(cmd,"contours") {fi_contours(c,i,args);}
        else if h_equal(cmd,"lines") {fi_lines(c,i,args);}
        else if h_equal(cmd,"track") {fi_track(c,i,args);}
        else {
            let next=fi_load(c,args);
            if h_equal(cmd,"flow") {fi_flow(c,i,next,args);}else {fi_match(c,i,next);}
            image_free(next);
        }
        h_assert(!fi_more(args),"unexpected image argument");image_free(i);
    }else {
        let input=fi_require(c,image_load(c,cmd));let path=fi_arg(args);let quality=fi_default_quality(path);
        while fi_more(args) {
            let op=fi_arg(args);
            if h_equal(op,"--quality") {quality=fi_quality(args);}
            else {
                let out=fi_require(c,fi_filter(c,input,op,args));
                image_free(input);input=out;
            }
        }
        fi_require(c,image_save(c,input,path,quality));image_free(input);
    }
    image_context_free(c);return 0;
}
