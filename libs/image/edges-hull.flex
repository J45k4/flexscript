// Convex geometry of one contour. A hull can have diagonal segments and
// half-pixel areas, so it has its own measurement units and ownership.
fn image_hull_free(r) {if r>0 {im_edge_drop(r,load64(r));}return 0;}
fn image_hull_count(r) {if r<=0 {return 0;}return load64(r+8);}
fn image_hull_area2(r) {return load64(r+16);}
fn image_hull_perimeter_q16(r) {return load64(r+24);}
fn image_hull_solidity_q16(r) {return load64(r+32);}
fn image_hull_points(r) {return r+40;}
fn image_hull_x(r,k) {
    if k<0 || k>=image_hull_count(r) {return -1;}
    return bytes_load32(image_hull_points(r)+8*k);
}
fn image_hull_y(r,k) {
    if k<0 || k>=image_hull_count(r) {return -1;}
    return bytes_load32(image_hull_points(r)+8*k+4);
}

// Exact integer square root followed by 16 fractional digits in base two.
// Shifting the whole squared distance by 32 would overflow for long edges.
fn im_edge_distance_q16(dx,dy) {
    if dx<0 {dx=-dx;}if dy<0 {dy=-dy;}
    if !dx || !dy {return (dx+dy)*65536;}
    let n=dx*dx+dy*dy;let r=1<<((word_high_bit(n)+2)/2);
    let next=(r+n/r)/2;
    while next<r {r=next;next=(r+n/r)/2;}
    let rest=n-r*r;let k=0;
    while k<16 {
        r=r*2;rest=rest*4;
        if rest>2*r {rest=rest-2*r-1;r=r+1;}
        k=k+1;
    }
    return r+(rest>r);
}
fn im_edge_turn(a,b,p) {
    let x=a&0xffffffff;let y=a>>32;
    return ((b&0xffffffff)-x)*((p>>32)-y)-((b>>32)-y)*((p&0xffffffff)-x);
}
fn im_edge_chain(dst,count,extrema,bins,rows,back) {
    let base=count;let k=0;
    while k<bins {
        let index=k;if back {index=bins-1-k;}
        let p=load64(extrema+16*index+8*(rows!=back))-1;
        if p>=0 {
            while count>=base+2 && im_edge_turn(load64(dst+8*count-16),load64(dst+8*count-8),p)<=0 {
                count=count-1;
            }
            store64(dst+8*count,p);count=count+1;
        }
        k=k+1;
    }
    return count;
}
fn image_contour_hull(c,loop) {
    if c<=0 {return 0;}im_ok(c);
    if loop<=0 {return im_fail(c,"Missing contour");}
    let left=image_contour_left(loop);let top=image_contour_top(loop);
    let w=image_contour_width(loop);let h=image_contour_height(loop);
    let n=image_contour_point_count(loop);let points=image_contour_points(loop);
    if !im_valid(w,h) || left<0 || top<0 || left>40000000-w || top>40000000-h ||
       n<4 || n>4*w*h || points<=0 {return im_fail(c,"Invalid contour layout");}

    // Only the two extreme corners of each column (or row) can lie on
    // the hull. Index by the shorter axis, at most 6325 bins for 40 MP.
    // Packed (x,y) words sort by y, then x. Add one to reserve zero.
    let rows=h<w;let bins=w+1;if rows {bins=h+1;}
    let ext=im_edge_alloc(c,16*bins);if !ext {return 0;}
    let k=0;
    while k<n {
        let key=load64(points+k*8);let x=(key&0xffffffff)-left;let y=(key>>32)-top;
        if x<0 || x>w || y<0 || y>h {
            im_edge_drop(ext,16*bins);return im_fail(c,"Contour corner outside bounds");
        }
        let bin=ext+16*x;if rows {bin=ext+16*y;}
        if !load64(bin) || key+1<load64(bin) {store64(bin,key+1);}
        if key+1>load64(bin+8) {store64(bin+8,key+1);}
        k=k+1;
    }
    let size=40+16*bins;let r=im_edge_alloc(c,size);
    if !r {im_edge_drop(ext,16*bins);return 0;}
    store64(r,size);let dst=image_hull_points(r);
    let count=im_edge_chain(dst,0,ext,bins,rows,0);
    count=im_edge_chain(dst,count,ext,bins,rows,1);
    im_edge_drop(ext,16*bins);
    let twice=0;let perimeter=0;k=0;
    while k<count {
        let j=k+1;if j==count {j=0;}
        let a=load64(dst+8*k);let b=load64(dst+8*j);
        twice=twice+im_edge_turn(0,a,b);
        perimeter=perimeter+im_edge_distance_q16((b&0xffffffff)-(a&0xffffffff),(b>>32)-(a>>32));
        k=k+1;
    }
    if twice<=0 {image_hull_free(r);return im_fail(c,"Degenerate contour hull");}
    store64(r+8,count);store64(r+16,twice);store64(r+24,perimeter);
    store64(r+32,im_edge_ratio_q16(2*image_contour_area(loop),twice));return r;
}
