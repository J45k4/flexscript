// Components own a dense 32-bit label plane immediately following five
// header words (w, h, connectivity, count, stats), and one stats buffer.
fn image_components_width(r) {return load64(r);}
fn image_components_height(r) {return load64(r+8);}
fn image_components_connectivity(r) {return load64(r+16);}
fn image_components_count(r) {if r<=0 {return 0;}return load64(r+24);}
fn image_components_labels(r) {return r+40;}
fn image_components_label(r,x,y) {
    if r<=0 || x<0 || y<0 || x>=image_components_width(r) || y>=image_components_height(r) {return -1;}
    return bytes_load32(image_components_labels(r)+4*(y*image_components_width(r)+x));
}
fn image_component(r,label) {
    if label<1 || label>image_components_count(r) {return 0;}
    return load64(r+32)+(label-1)*64;
}
fn image_components_free(r) {
    if r<=0 {return 0;}
    im_edge_drop(load64(r+32),64*image_components_count(r));
    return im_edge_drop(r,40+4*image_components_width(r)*image_components_height(r));
}

// Coordinates of sample centers use integer pixel indices. Splitting the
// quotient keeps the largest possible first moment in a signed word.
fn im_edge_ratio_q16(n,d) {
    if d<0 {n=-n;d=-d;}
    return (n/d)*65536+((n%d)*65536+d/2)/d;
}
fn image_component_left(s) {return load64(s);}
fn image_component_top(s) {return load64(s+8);}
fn image_component_width(s) {return load64(s+16);}
fn image_component_height(s) {return load64(s+24);}
fn image_component_area(s) {return load64(s+32);}
fn image_component_perimeter(s) {return load64(s+40);}
fn image_component_sum_x(s) {return load64(s+48);}
fn image_component_sum_y(s) {return load64(s+56);}
fn image_component_centroid_x_q16(s) {return im_edge_ratio_q16(image_component_sum_x(s),image_component_area(s));}
fn image_component_centroid_y_q16(s) {return im_edge_ratio_q16(image_component_sum_y(s),image_component_area(s));}

// Link only toward older labels. After the first pass, the parent of any
// non-root has already been remapped when we number roots in scan order.
fn im_edge_root(parent,id) {
    let root=id;let next=bytes_load32(parent+4*root);
    while next {root=next;next=bytes_load32(parent+4*root);}
    while id!=root {
        next=bytes_load32(parent+4*id);bytes_store32(parent+4*id,root);id=next;
    }
    return root;
}
fn im_edge_merge(parent,a,b) {
    a=im_edge_root(parent,a);b=im_edge_root(parent,b);
    if a<b {bytes_store32(parent+4*b,a);return a;}
    if a>b {bytes_store32(parent+4*a,b);}
    return b;
}
fn im_edge_label(i,threshold,conn,labels,parent) {
    let w=image_width(i);let h=image_height(i);let src=image_pixels(i);
    let ids=0;let y=0;
    while y<h {
        let left=0;let x=0;
        while x<w {
            let id=0;
            if im_luma(src)>=threshold {
                let a=left;let b=0;
                if y {
                    let above=labels-4*w;
                    b=bytes_load32(above);
                    // When north exists, both upper diagonals already
                    // belong to its set. West similarly covers northwest.
                    if conn==8 && !b {
                        if !a && x {a=bytes_load32(above-4);}
                        if x+1<w {b=bytes_load32(above+4);}
                    }
                }
                if !a && !b {ids=ids+1;id=ids;}
                else if !a || a==b {id=b;}
                else if !b {id=a;}
                else {id=im_edge_merge(parent,a,b);}
                bytes_store32(labels,id);
            }
            left=id;src=src+4;labels=labels+4;x=x+1;
        }
        y=y+1;
    }
    let k=1;let count=0;
    while k<=ids {
        let p=bytes_load32(parent+k*4);
        if !p {count=count+1;bytes_store32(parent+k*4,count);}
        else {bytes_store32(parent+k*4,bytes_load32(parent+p*4));}
        k=k+1;
    }
    return count;
}

fn im_edge_stats(r,parent) {
    let w=image_components_width(r);let h=image_components_height(r);
    let labels=image_components_labels(r);let stats=load64(r+32);let y=0;
    while y<h {
        let x=0;let left=0;
        while x<w {
            let id=bytes_load32(labels);
            if id {
                id=bytes_load32(parent+4*id);bytes_store32(labels,id);
                let s=stats+(id-1)*64;let area=load64(s+32);
                if !area {store64(s,x);store64(s+8,y);}
                else if x<load64(s) {store64(s,x);}
                if x>=load64(s+16) {store64(s+16,x+1);}
                store64(s+24,y+1);store64(s+32,area+1);
                // Every previously seen shared side removes two unit edges.
                let shared=(left!=0)+(y && bytes_load32(labels-4*w));
                store64(s+40,load64(s+40)+4-2*shared);
                store64(s+48,load64(s+48)+x);store64(s+56,load64(s+56)+y);
            }
            left=id;labels=labels+4;x=x+1;
        }
        y=y+1;
    }
    let end=stats+64*image_components_count(r);
    while stats<end {
        store64(stats+16,load64(stats+16)-load64(stats));
        store64(stats+24,load64(stats+24)-load64(stats+8));
        stats=stats+64;
    }
    return 0;
}
fn image_connected_components(c,i,threshold,connectivity) {
    if !im_edge_source(c,i) {return 0;}
    if threshold<0 || threshold>255 {return im_fail(c,"Invalid component threshold");}
    if connectivity!=4 && connectivity!=8 {return im_fail(c,"Expected 4 or 8 connectivity");}
    let w=image_width(i);let h=image_height(i);let n=w*h;
    let r=im_edge_alloc(c,40+n*4);if !r {return 0;}
    store64(r,w);store64(r+8,h);store64(r+16,connectivity);
    // No two new labels can share a side. A snake walk over all cells
    // therefore encounters at most ceil(n/2) new labels, plus background.
    let size=4*((n+1)/2+1);let parent=im_edge_alloc(c,size);
    if !parent {image_components_free(r);return 0;}
    let count=im_edge_label(i,threshold,connectivity,image_components_labels(r),parent);
    store64(r+24,count);
    if count {
        let stats=im_edge_alloc(c,64*count);
        if !stats {im_edge_drop(parent,size);image_components_free(r);return 0;}
        store64(r+32,stats);im_edge_stats(r,parent);
    }
    im_edge_drop(parent,size);return r;
}
