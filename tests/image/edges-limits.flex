// Optional large input and constrained allocation tests. See edges.py --limits.
import "../../libs/image/edges.flex";

fn edge_limit_axis(c,w,h) {
    let n=w*h;let i=image_create(c,w,h,1);if !i {return 1;}
    bytes_fill(image_pixels(i),255,4*n);
    let cc=image_connected_components(c,i,0,8);
    if image_components_count(cc)!=1 {return 2;}
    let s=image_component(cc,1);
    if image_component_area(s)!=n || image_component_perimeter(s)!=2*(w+h) ||
       image_component_centroid_x_q16(s)!=(w-1)*32768 ||
       image_component_centroid_y_q16(s)!=(h-1)*32768 {return 3;}
    let loops=image_contours_from_components(c,cc);image_components_free(cc);
    if image_contours_count(loops)!=1 {return 4;}
    let loop=image_contour(loops,0);
    if image_contour_point_count(loop)!=4 || image_contour_signed_area(loop)!=n ||
       image_contour_centroid_x_q16(loop)!=w*32768 ||
       image_contour_centroid_y_q16(loop)!=h*32768 {return 5;}
    let hull=image_contour_hull(c,loop);image_contours_free(loops);
    if image_hull_count(hull)!=4 || image_hull_area2(hull)!=2*n ||
       image_hull_perimeter_q16(hull)!=2*(w+h)*65536 {return 6;}
    image_hull_free(hull);
    if image_hough_lines(c,i,0,1,1) || !image_error(c) {return 7;}

    // Both endpoints are legal image shapes. Test a step at the midpoint.
    bytes_fill(image_pixels(i),0,2*n);
    let sbl=image_sobel(c,i);
    if !sbl || image_error(c) || bytes_load32(image_pixels(sbl)+2*n-4)!=0x00ffffff ||
       bytes_load32(image_pixels(sbl)+2*n)!=0xffffffff {return 8;}
    image_free(sbl);
    let e=image_canny(c,i,20,180);
    if !e || bytes_load32(image_pixels(e)+2*n-4)!=0x00ffffff ||
       bytes_load32(image_pixels(e)+2*n)!=0xff000000 {return 9;}
    image_free(e);image_free(i);return 0;
}

fn edge_limit_checker(c,w,h) {
    let i=image_create(c,w,h,1);if !i {return 10;}
    let y=0;
    while y<h {
        let x=y&1;
        while x<w {bytes_store32(image_pixels(i)+4*(y*w+x),0xffffffff);x=x+2;}
        y=y+1;
    }
    let cc=image_connected_components(c,i,1,4);image_free(i);
    if 64*(w*h/2)>268435456 {
        if cc || !image_error(c) {return 11;}
    }else {
        if image_components_count(cc)!=w*h/2 {return 12;}
        if image_contours_from_components(c,cc) || !image_error(c) {return 13;}
        if image_components_label(cc,w-1,h-1)!=w*h/2 {return 14;}
        image_components_free(cc);
    }
    return 0;
}

fn edge_limit_memory(c) {
    // Under a 64 MiB address space limit the 30 MB source fits, but each
    // operation must unwind a partially constructed result or workspace.
    let i=image_create(c,3000,2500,1);if !i {return 15;}
    bytes_fill(image_pixels(i),255,30000000);let k=0;
    while k<4 {
        if image_sobel(c,i) || !image_error(c) {return 16;}
        if image_canny(c,i,0,1) || !image_error(c) {return 17;}
        if image_connected_components(c,i,0,4) || !image_error(c) {return 18;}
        if image_hough_lines(c,i,0,1,65536) || !image_error(c) {return 19;}
        k=k+1;
    }
    let check=image_create(c,3000,2800,1);if !check || image_error(c) {return 20;}
    image_free(check);image_free(i);return 0;
}

fn main(argc,argv) {
    let c=image_context();if !c {return 21;}
    let code=0;
    if argc>1 {code=edge_limit_memory(c);}
    else {
        code=edge_limit_axis(c,40000000,1);
        if !code {code=edge_limit_axis(c,1,40000000);}
        if !code {code=edge_limit_checker(c,3000,3000);}
        if !code {code=edge_limit_checker(c,2100,2200);}
    }
    image_context_free(c);return code;
}
