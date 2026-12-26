import "../../libs/image/edges.flex";

fn edge_test(ok,what) {
    if !ok {
        let n=0;while load8(what+n) {n=n+1;}
        syscall(1,2,what,n,0,0,0);syscall(1,2,"\n",1,0,0,0);
        syscall(60,1,0,0,0,0,0);
    }
    return 0;
}
fn edge_test_set(i,x,y,v) {
    return bytes_store32(image_pixels(i)+image_stride(i)*y+4*x,0xff000000|v*65793);
}
fn edge_test_pixel(i,x,y) {return bytes_load32(image_pixels(i)+image_stride(i)*y+4*x);}
fn edge_test_sobel(c) {
    // The independently computed luma plane is 21 26 23 / 34 27 26 /
    // 34 53 78. Include saturated, transparent and partially opaque samples.
    let i=image_create(c,3,3,1);let p=image_pixels(i);
    bytes_store32(p,0x07260d1f);bytes_store32(p+4,0x0008250c);bytes_store32(p+8,0xde05102a);
    bytes_store32(p+12,0x15412119);bytes_store32(p+16,0x3e01084a);bytes_store32(p+20,0x2f1c200f);
    bytes_store32(p+24,0xfd290852);bytes_store32(p+28,0x160d4b18);bytes_store32(p+32,0x0e3314c8);
    let s=image_sobel(c,i);
    edge_test(s && s!=i && image_pixels(s)!=p && image_has_alpha(s),"Sobel ownership");
    edge_test(bytes_load32(p+4)==0x0008250c && bytes_load32(p+32)==0x0e3314c8,"Sobel source changed");
    image_free(i);
    edge_test(edge_test_pixel(s,0,0)==0x07303030 && edge_test_pixel(s,1,0)==0x00141414 &&
              edge_test_pixel(s,2,0)==0xde141414,"Sobel top corners and alpha");
    edge_test(edge_test_pixel(s,0,1)==0x154c4c4c && edge_test_pixel(s,1,1)==0x3e989898 &&
              edge_test_pixel(s,2,1)==0x2fd4d4d4,"Sobel signs and luma rounding");
    edge_test(edge_test_pixel(s,0,2)==0xfd4c4c4c && edge_test_pixel(s,1,2)==0x16e4e4e4 &&
              edge_test_pixel(s,2,2)==0x0effffff,"Sobel bottom corners and clipping");
    image_free(s);return 0;
}
fn edge_test_canny(c) {
    let i=image_create(c,11,9,1);let k=0;
    while k<99 {
        let rgb=0;if k%11>=5 {rgb=0xffffff;}
        bytes_store32(image_pixels(i)+4*k,rgb|(k<<24));k=k+1;
    }
    let e=image_canny(c,i,75,180);
    edge_test(e && image_has_alpha(e) && edge_test_pixel(i,5,0)==0x05ffffff,"Canny ownership");
    image_free(i);k=0;
    while k<99 {
        let rgb=0;if k%11==4 {rgb=0xffffff;}
        edge_test(bytes_load32(image_pixels(e)+k*4)==(rgb|(k<<24)),"Canny plateau thinning");
        k=k+1;
    }
    image_free(e);

    // The left stripe crosses the high threshold only near the bottom.
    // Its top edge needs many backward hops. The other stripe stays weak.
    i=image_create(c,40,128,0);let y=0;
    while y<128 {
        let x=0;
        while x<40 {
            let v=0;
            if x>=6 && x<14 {v=32+y/2;}
            if x>=26 && x<34 {v=32;}
            edge_test_set(i,x,y,v);x=x+1;
        }
        y=y+1;
    }
    e=image_canny(c,i,50,180);
    let strong=image_canny(c,i,180,180);let all=image_canny(c,i,50,50);
    edge_test(e && strong && all && !image_has_alpha(e),"Canny threshold variants");
    edge_test(edge_test_pixel(e,5,0)==0xffffffff && edge_test_pixel(strong,5,0)==0xff000000,
              "Canny full backward hysteresis");
    edge_test(edge_test_pixel(e,25,0)==0xff000000 && edge_test_pixel(all,25,0)==0xffffffff,
              "Canny isolated weak response");
    image_free(strong);image_free(all);image_free(e);image_free(i);return 0;
}
fn edge_test_ring(c) {
    // A 9 by 7 box with a 5 by 3 hole and a disconnected island inside.
    let i=image_create(c,11,9,1);let y=0;
    while y<9 {
        let x=0;
        while x<11 {
            let v=127;
            if x>=1 && x<=9 && y>=1 && y<=7 {v=128;}
            if x>=3 && x<=7 && y>=3 && y<=5 {v=127;}
            if x==5 && y==4 {v=128;}
            edge_test_set(i,x,y,v);x=x+1;
        }
        y=y+1;
    }
    let cc=image_connected_components(c,i,128,4);image_free(i);
    edge_test(cc && image_components_width(cc)==11 && image_components_height(cc)==9 &&
              image_components_connectivity(cc)==4 && image_components_count(cc)==2,"Ring labels");
    edge_test(image_components_label(cc,5,4)==2 && image_components_label(cc,4,4)==0 &&
              image_components_label(cc,8,4)==1 && image_components_label(cc,11,0)==-1 &&
              image_components_label(cc,2,-1)==-1,"Label coordinates");
    edge_test(!image_component(cc,0) && !image_component(cc,3),"Stats range");
    let s=image_component(cc,1);
    edge_test(image_component_left(s)==1 && image_component_top(s)==1 &&
              image_component_width(s)==9 && image_component_height(s)==7,"Component box");
    edge_test(image_component_area(s)==48 && image_component_perimeter(s)==48 &&
              image_component_sum_x(s)==240 && image_component_sum_y(s)==192 &&
              image_component_centroid_x_q16(s)==5*65536 &&
              image_component_centroid_y_q16(s)==4*65536,"Ring moments and perimeter");
    let curves=image_contours_from_components(c,cc);image_components_free(cc);
    edge_test(curves && image_contours_count(curves)==3 && !image_contour(curves,-1) &&
              !image_contour(curves,3),"Contour ownership and bounds");
    let ring=image_contour(curves,0);let hole=image_contour(curves,1);let island=image_contour(curves,2);
    edge_test(image_contour_label(ring)==1 && image_contour_label(hole)==1 &&
              image_contour_label(island)==2,"Labels across nested boundaries");
    edge_test(image_contour_point_count(ring)==4 && image_contour_signed_area(ring)==63 &&
              image_contour_perimeter(ring)==32 && !image_contour_is_hole(ring),"Exterior geometry");
    edge_test(image_contour_x(ring,0)==1 && image_contour_y(ring,0)==1 &&
              image_contour_x(ring,1)==10 && image_contour_y(ring,1)==1 &&
              image_contour_x(ring,2)==10 && image_contour_y(ring,2)==8 &&
              image_contour_x(ring,3)==1 && image_contour_y(ring,3)==8 &&
              image_contour_x(ring,4)==-1 && image_contour_y(ring,-1)==-1,"Ordered exterior corners");
    edge_test(image_contour_signed_area(hole)==-15 && image_contour_area(hole)==15 &&
              image_contour_perimeter(hole)==16 && image_contour_is_hole(hole) &&
              image_contour_x(hole,1)==3 && image_contour_y(hole,1)==6,"Hole winding");
    edge_test(image_contour_left(hole)==3 && image_contour_top(hole)==3 &&
              image_contour_width(hole)==5 && image_contour_height(hole)==3 &&
              image_contour_centroid_x_q16(hole)==360448 &&
              image_contour_centroid_y_q16(hole)==294912,"Hole bounds and centroid");
    edge_test(image_contour_contains(ring,1,1) && !image_contour_contains(hole,1,1) &&
              image_contour_contains(hole,5,4) && image_contour_contains(island,5,4) &&
              image_contour_signed_area(island)==1 && image_contour_perimeter(island)==4,
              "Nested containment");
    image_contours_free(curves);return 0;
}
fn edge_test_diagonal(c) {
    let i=image_create(c,2,2,1);
    edge_test_set(i,1,0,255);edge_test_set(i,0,1,255);
    let four=image_contours(c,i,255,4);let eight=image_contours(c,i,255,8);
    edge_test(image_contours_count(four)==2 && image_contour_label(image_contour(four,1))==2 &&
              image_contours_count(eight)==1,"Saddle connectivity");
    let p=image_contour(eight,0);
    edge_test(image_contour_point_count(p)==8 && image_contour_area(p)==2 &&
              image_contour_perimeter(p)==8 && !image_contour_contains(p,0,0) &&
              image_contour_contains(p,1,0) && image_contour_contains(p,0,1),"Point contact");
    let hull=image_contour_hull(c,p);
    image_contours_free(four);image_contours_free(eight);image_free(i);
    edge_test(image_hull_count(hull)==6 && image_hull_area2(hull)==6 &&
              image_hull_perimeter_q16(hull)==447508 && image_hull_solidity_q16(hull)==43691,
              "Convex hull of diagonal contact");
    edge_test(image_hull_x(hull,0)==0 && image_hull_y(hull,0)==1 &&
              image_hull_x(hull,-1)==-1 && image_hull_y(hull,6)==-1,"Hull points and bounds");
    image_hull_free(hull);
    i=image_create(c,3,3,1);bytes_fill(image_pixels(i),255,36);
    edge_test_set(i,0,0,0);edge_test_set(i,1,1,0);
    four=image_contours(c,i,1,4);eight=image_contours(c,i,1,8);
    edge_test(image_contours_count(four)==1 && image_contour_signed_area(image_contour(four,0))==7 &&
              image_contours_count(eight)==2 && image_contour_signed_area(image_contour(eight,1))==-1,
              "Complementary background connectivity");
    image_contours_free(four);image_contours_free(eight);image_free(i);return 0;
}
fn edge_test_long_hull(c) {
    // The sloped side has length sqrt((w-1)^2 + 1). Its Q16 fractional
    // part is just above half a unit at w=65536 and just below at 65537.
    let w=65536;
    while w<=65537 {
        let i=image_create(c,w,2,1);edge_test_set(i,0,0,255);
        bytes_fill(image_pixels(i)+4*w,255,4*w);
        let loops=image_contours(c,i,1,4);image_free(i);
        let hull=image_contour_hull(c,image_contour(loops,0));image_contours_free(loops);
        edge_test(image_hull_count(hull)==5 && image_hull_area2(hull)==3*w+1 &&
                  image_hull_perimeter_q16(hull)==(2*w+3)*65536+(w==65536),
                  "Long hull edge and half-unit rounding");
        image_hull_free(hull);w=w+1;
    }
    return 0;
}
fn edge_test_line(r,k,rho,theta,votes) {
    let line=image_hough_line(r,k);
    return line && image_hough_rho(line)==rho && image_hough_theta(line)==theta &&
           image_hough_votes(line)==votes;
}
fn edge_test_hough(c) {
    let i=image_create(c,160,140,1);let k=0;
    while k<160 {edge_test_set(i,k,57,255);k=k+1;}
    k=0;
    while k<140 {
        edge_test_set(i,51,k,255);edge_test_set(i,109,k,255);
        if k<112 {edge_test_set(i,k+20,k,255);}
        k=k+1;
    }
    let lines=image_hough_lines(c,i,255,100,16);let top=image_hough_lines(c,i,255,100,2);
    image_free(i);
    edge_test(image_hough_count(lines)==4 && !image_hough_line(lines,4) &&
              !image_hough_line(lines,-1),"Hough peak count and bounds");
    edge_test(edge_test_line(lines,0,57,90,160) && edge_test_line(lines,1,51,0,140) &&
              edge_test_line(lines,2,109,0,140) && edge_test_line(lines,3,-14,135,112),
              "Polar angles, signed rho, vote counts and tie order");
    edge_test(image_hough_count(top)==2 && edge_test_line(top,0,57,90,160) &&
              edge_test_line(top,1,51,0,140),"Bounded top lines");
    image_hough_free(lines);image_hough_free(top);return 0;
}
fn edge_test_degenerate(c) {
    let i=image_create(c,1,1,1);bytes_store32(image_pixels(i),0x3100ff00);
    let s=image_sobel(c,i);let e=image_canny(c,i,0,0);
    edge_test(edge_test_pixel(s,0,0)==0x31000000 && edge_test_pixel(e,0,0)==0x31000000,
              "Single pixel gradients");
    image_free(s);image_free(e);
    let cc=image_connected_components(c,i,255,8);let loops=image_contours_from_components(c,cc);
    let lines=image_hough_lines(c,i,255,1,8);
    edge_test(cc && !image_components_count(cc) && loops && !image_contours_count(loops) &&
              lines && !image_hough_count(lines),"Owned empty results");
    image_components_free(cc);image_contours_free(loops);image_hough_free(lines);
    lines=image_hough_lines(c,i,0,1,8);
    edge_test(image_hough_count(lines)==1 && edge_test_line(lines,0,0,0,1),"Hough at origin");
    image_hough_free(lines);image_free(i);
    i=image_create(c,1,7,0);let y=0;
    while y<7 {edge_test_set(i,0,y,10*y);y=y+1;}
    s=image_sobel(c,i);
    edge_test(edge_test_pixel(s,0,0)==0xff282828 && edge_test_pixel(s,0,3)==0xff505050 &&
              edge_test_pixel(s,0,6)==0xff282828,"One column clamping");
    image_free(s);image_free(i);return 0;
}
fn edge_test_invalid(c) {
    let i=image_create(c,3,2,1);
    edge_test(!image_sobel(0,i) && !image_canny(-1,i,0,1) && !image_sobel(c,0) &&
              image_error(c),"Missing image or context");
    store64(i+16,8);edge_test(!image_canny(c,i,0,1) && image_error(c),"Invalid stride");store64(i+16,12);
    store64(i+32,20);edge_test(!image_contours(c,i,0,4),"Truncated allocation");store64(i+32,24);
    store64(i+8,0);edge_test(!image_hough_lines(c,i,0,1,1),"Invalid height");store64(i+8,2);
    store64(i,0x7fffffffffffffff);edge_test(!image_sobel(c,i),"Excessive width");store64(i,3);
    let p=image_pixels(i);store64(i+24,0);edge_test(!image_sobel(c,i),"Null plane");store64(i+24,p);
    store64(i+40,2);edge_test(!image_sobel(c,i),"Invalid alpha flag");store64(i+40,1);
    edge_test(!image_canny(c,i,-1,1) && !image_canny(c,i,1,0) && !image_canny(c,i,1,256),
              "Invalid Canny thresholds");
    edge_test(!image_connected_components(c,i,-1,8) && !image_connected_components(c,i,256,4) &&
              !image_contours(c,i,10,6) && !image_contours_from_components(c,0) &&
              !image_contour_hull(c,0),"Invalid mask parameters");
    edge_test(!image_hough_lines(c,i,-1,1,1) && !image_hough_lines(c,i,0,0,1) &&
              !image_hough_lines(c,i,0,40000001,1) && !image_hough_lines(c,i,0,1,0) &&
              !image_hough_lines(c,i,0,1,65537) && image_error(c),"Invalid Hough parameters");
    let good=image_sobel(c,i);edge_test(good && !image_error(c),"Error reset after success");
    image_free(good);image_free(i);image_components_free(0);image_contours_free(0);
    image_hough_free(0);image_hull_free(0);
    return 0;
}
fn main() {
    let c=image_context();edge_test(c,"Image context");
    edge_test_sobel(c);edge_test_canny(c);edge_test_ring(c);edge_test_diagonal(c);
    edge_test_long_hull(c);edge_test_hough(c);edge_test_degenerate(c);edge_test_invalid(c);
    image_context_free(c);return 0;
}
