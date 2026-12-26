// One allocation holds (bytes, loop count), 88-byte loop records and
// the concatenated corner lists. Each corner is a pair of unsigned dwords.
fn image_contours_count(r) {if r<=0 {return 0;}return load64(r+8);}
fn image_contours_free(r) {if r>0 {im_edge_drop(r,load64(r));}return 0;}
fn image_contour(r,index) {
    if index<0 || index>=image_contours_count(r) {return 0;}
    return r+16+index*88;
}
fn image_contour_label(loop) {return load64(loop);}
fn image_contour_point_count(loop) {return load64(loop+8);}
fn image_contour_points(loop) {return load64(loop+16);}
fn image_contour_x(loop,k) {
    if loop<=0 || k<0 || k>=image_contour_point_count(loop) {return -1;}
    return bytes_load32(image_contour_points(loop)+8*k);
}
fn image_contour_y(loop,k) {
    if loop<=0 || k<0 || k>=image_contour_point_count(loop) {return -1;}
    return bytes_load32(image_contour_points(loop)+8*k+4);
}
fn image_contour_signed_area(loop) {return load64(loop+24);}
fn image_contour_area(loop) {
    let a=image_contour_signed_area(loop);if a<0 {return -a;}return a;
}
fn image_contour_is_hole(loop) {return image_contour_signed_area(loop)<0;}
fn image_contour_perimeter(loop) {return load64(loop+32);}
fn image_contour_left(loop) {return load64(loop+40);}
fn image_contour_top(loop) {return load64(loop+48);}
fn image_contour_width(loop) {return load64(loop+56);}
fn image_contour_height(loop) {return load64(loop+64);}
fn image_contour_centroid_x_q16(loop) {return load64(loop+72);}
fn image_contour_centroid_y_q16(loop) {return load64(loop+80);}

// Even-odd containment of pixel (x,y)'s center in this individual loop.
// Half-integer sample positions cannot fall on an integer grid edge.
fn image_contour_contains(loop,x,y) {
    if loop<=0 || x<image_contour_left(loop) || y<image_contour_top(loop) ||
       x>=image_contour_left(loop)+image_contour_width(loop) ||
       y>=image_contour_top(loop)+image_contour_height(loop) {return 0;}
    let p=image_contour_points(loop);let end=p+8*image_contour_point_count(loop);
    let prev=bytes_load32(end-4);let inside=0;
    while p<end {
        let next=bytes_load32(p+4);
        if (prev>y)!=(next>y) && bytes_load32(p)>x {inside=inside^1;}
        prev=next;p=p+8;
    }
    return inside;
}

// Each exposed pixel side contributes a directed edge, foreground on
// the right. A lattice vertex has at most two outgoing edges. The low
// nibble records east, south, west, north. The high nibble tracks visits.
fn im_edge_graph(labels,graph,w,h) {
    let y=0;
    while y<h {
        let x=0;let v=graph+y*(w+1);
        while x<w {
            if bytes_load32(labels) {
                if !y || !bytes_load32(labels-4*w) {store8(v,load8(v)|1);}
                if x+1==w || !bytes_load32(labels+4) {store8(v+1,load8(v+1)|2);}
                if y+1==h || !bytes_load32(labels+4*w) {store8(v+w+2,load8(v+w+2)|4);}
                if !x || !bytes_load32(labels-4) {store8(v+w+1,load8(v+w+1)|8);}
            }
            labels=labels+4;v=v+1;x=x+1;
        }
        y=y+1;
    }
    return 0;
}

// The first walk sizes the result and sets visited bits. The second walk
// clears them while writing. The first unvisited vertex in raster order
// is necessarily a turn. Closing on the directed edge, not just its start
// vertex, handles loops that touch themselves at a diagonal junction.
fn im_edge_walk(graph,components,records,points) {
    let w=image_components_width(components);let stride=w+1;
    let stop=graph+stride*(image_components_height(components)+1);
    let four=image_components_connectivity(components)==4;
    let start=graph;let count=0;let corners=0;
    while start<stop {
        let bits=load8(start);let pending=bits>>4;
        if !records {pending=pending^(bits&15);}
        if !pending {start=start+1;}
        else {
            let first=0;while !(pending&(1<<first)) {first=first+1;}
            let dir=first;let at=start;let prev=-1;let length=0;
            let x=(start-graph)%stride;let y=(start-graph)/stride;
            let left=x;let right=x;let top=y;let bottom=y;
            let area=0;let mx=0;let my=0;let begin=corners;
            while !length || at!=start || dir!=first {
                if dir!=prev {
                    if records {
                        bytes_store32(points+8*corners,x);bytes_store32(points+8*corners+4,y);
                        if x<left {left=x;}if x>right {right=x;}
                        if y>bottom {bottom=y;}
                    }
                    corners=corners+1;
                }
                store8(at,load8(at)^(16<<dir));
                let dx=(dir==0)-(dir==2);let dy=(dir==1)-(dir==3);
                if records {
                    // Integrate x dy, -2xy dx and 2xy dy. Each summand is
                    // bounded by twice the image area, even on a long row.
                    area=area+x*dy;
                    mx=mx-(2*x+dx)*y*dx;my=my+(2*y+dy)*x*dy;
                    x=x+dx;y=y+dy;
                }
                at=at+dx+stride*dy;length=length+1;prev=dir;
                let next=load8(at)&15;
                if !(next&(1<<dir)) {
                    // At a saddle choose a right turn for 4-connected
                    // foreground, a left turn for 8-connected foreground.
                    let cw=(dir+1)&3;let ccw=(dir+3)&3;
                    if next&(1<<cw) && (four || !(next&(1<<ccw))) {dir=cw;}
                    else {dir=ccw;}
                }
            }
            if records {
                let rec=records+88*count;
                let label=image_components_label(components,x-(first==1 || first==2),y-(first>=2));
                store64(rec,label);store64(rec+8,corners-begin);store64(rec+16,points+begin*8);
                store64(rec+24,area);store64(rec+32,length);
                store64(rec+40,left);store64(rec+48,top);
                store64(rec+56,right-left);store64(rec+64,bottom-top);
                store64(rec+72,im_edge_ratio_q16(mx,2*area));
                store64(rec+80,im_edge_ratio_q16(my,2*area));
            }
            count=count+1;
        }
    }
    return (count<<32)|corners;
}
fn image_contours_from_components(c,components) {
    if c<=0 {return 0;}im_ok(c);
    if components<=0 {return im_fail(c,"Missing connected components");}
    let w=image_components_width(components);let h=image_components_height(components);
    let conn=image_components_connectivity(components);
    if !im_valid(w,h) || (conn!=4 && conn!=8) {return im_fail(c,"Invalid component layout");}
    let n=(w+1)*(h+1);let graph=im_edge_alloc(c,n);if !graph {return 0;}
    im_edge_graph(image_components_labels(components),graph,w,h);
    let sizes=im_edge_walk(graph,components,0,0);
    let count=sizes>>32;let size=16+count*88+(sizes&0xffffffff)*8;
    let r=im_edge_alloc(c,size);
    if r {
        store64(r,size);store64(r+8,count);
        if count {im_edge_walk(graph,components,r+16,r+16+88*count);}
    }
    im_edge_drop(graph,n);return r;
}
fn image_contours(c,i,threshold,connectivity) {
    let components=image_connected_components(c,i,threshold,connectivity);
    if !components {return 0;}
    let r=image_contours_from_components(c,components);
    image_components_free(components);return r;
}
