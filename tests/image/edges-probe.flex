// Binary fixture bridge for edges.py. Frames contain nine little-endian
// words followed by tightly packed RGBA. No codecs or external libraries.
import "../../libs/image/edges.flex";

fn edge_probe_io(write,p,n) {
    while n {
        let done=syscall(write,write,p,n,0,0,0);
        if done<=0 {return 0;}
        p=p+done;n=n-done;
    }
    return 1;
}
fn edge_probe_time(t) {
    syscall(228,1,t,0,0,0,0);return load64(t)*1000000000+load64(t+8);
}
fn edge_probe_results(c,tmp,s,e,cc,curves,lines) {
    let n=image_width(s)*image_height(s);
    if !edge_probe_io(1,image_pixels(s),4*n) || !edge_probe_io(1,image_pixels(e),4*n) {return 0;}
    store64(tmp,image_components_count(cc));store64(tmp+8,image_contours_count(curves));
    store64(tmp+16,image_hough_count(lines));
    if !edge_probe_io(1,tmp,24) || !edge_probe_io(1,image_components_labels(cc),4*n) {return 0;}
    let k=1;
    while k<=image_components_count(cc) {
        let stat=image_component(cc,k);
        bytes_copy(tmp,stat,64);
        store64(tmp+64,image_component_centroid_x_q16(stat));
        store64(tmp+72,image_component_centroid_y_q16(stat));
        if !edge_probe_io(1,tmp,80) {return 0;}
        k=k+1;
    }
    k=0;
    while k<image_contours_count(curves) {
        let loop=image_contour(curves,k);
        // Omit the borrowed pointer. Send the actual coordinates instead.
        bytes_copy(tmp,loop,16);bytes_copy(tmp+16,loop+24,64);
        if !edge_probe_io(1,tmp,80) ||
           !edge_probe_io(1,image_contour_points(loop),8*image_contour_point_count(loop)) {return 0;}
        let hull=image_contour_hull(c,loop);
        if !hull || !edge_probe_io(1,hull+8,32+8*image_hull_count(hull)) {return 0;}
        image_hull_free(hull);
        k=k+1;
    }
    if image_hough_count(lines) {return edge_probe_io(1,image_hough_line(lines,0),24*image_hough_count(lines));}
    return 1;
}
fn main() {
    let c=image_context();let args=alloc(72);let tmp=alloc(80);let time=alloc(80);
    if !c || args<=0 || tmp<=0 || time<=0 {return 1;}
    while edge_probe_io(0,args,72) {
        let w=load64(args);let h=load64(args+8);
        let low=load64(args+16);let high=load64(args+24);let threshold=load64(args+32);
        let conn=load64(args+40);let min_votes=load64(args+48);let limit=load64(args+56);
        let bench=load64(args+64);let i=image_create(c,w,h,1);
        if !i || !edge_probe_io(0,image_pixels(i),4*w*h) {return 2;}
        let start=edge_probe_time(tmp);let s=image_sobel(c,i);
        if !s {return 3;}store64(time,edge_probe_time(tmp)-start);
        start=edge_probe_time(tmp);let e=image_canny(c,i,low,high);
        if !e {return 4;}store64(time+8,edge_probe_time(tmp)-start);
        start=edge_probe_time(tmp);let cc=image_connected_components(c,i,threshold,conn);
        if !cc {return 5;}store64(time+16,edge_probe_time(tmp)-start);
        start=edge_probe_time(tmp);let curves=image_contours_from_components(c,cc);
        if !curves {return 6;}store64(time+24,edge_probe_time(tmp)-start);
        let mask=i;if bench {mask=e;}
        start=edge_probe_time(tmp);let lines=image_hough_lines(c,mask,threshold,min_votes,limit);
        if !lines {return 7;}store64(time+32,edge_probe_time(tmp)-start);
        if bench {
            store64(time+40,image_components_count(cc));store64(time+48,image_contours_count(curves));
            store64(time+56,image_hough_count(lines));
            if !edge_probe_io(1,time,64) {return 8;}
        }else if !edge_probe_results(c,tmp,s,e,cc,curves,lines) {return 9;}
        image_hough_free(lines);image_contours_free(curves);image_components_free(cc);
        image_free(e);image_free(s);image_free(i);
    }
    image_context_free(c);
    syscall(11,args,72,0,0,0,0);syscall(11,tmp,80,0,0,0,0);syscall(11,time,80,0,0,0,0);
    return 0;
}
