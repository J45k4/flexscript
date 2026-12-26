// Polar lines. Each borrowed record contains signed rho in pixels, the
// normal angle in whole degrees and the number of supporting samples.
fn image_hough_count(r) {if r<=0 {return 0;}return load64(r+8);}
fn image_hough_free(r) {if r>0 {im_edge_drop(r,load64(r));}return 0;}
fn image_hough_line(r,index) {
    if index<0 || index>=image_hough_count(r) {return 0;}
    return r+16+24*index;
}
fn image_hough_rho(line) {return load64(line);}
fn image_hough_theta(line) {return load64(line+8);}
fn image_hough_votes(line) {return load64(line+16);}

// Sine of an integer angle from -90 to 180, in Q30. Reduce to the first
// quadrant and use the Taylor series through x^15. Keep the exact half
// and axial cases so votes on bin boundaries have reproducible rounding.
fn im_edge_sine(degrees) {
    let sign=1;
    if degrees<0 {degrees=-degrees;sign=-1;}
    if degrees>90 {degrees=180-degrees;}
    if !degrees {return 0;}
    if degrees==30 {return sign*536870912;}
    if degrees==90 {return sign*1073741824;}
    let x=(degrees*3373259426+90)/180;
    let square=(x*x+536870912)>>30;
    let term=x;let sum=x;let k=1;
    while k<8 {
        let divisor=1073741824*(2*k)*(2*k+1);
        term=(term*square+divisor/2)/divisor;
        if k&1 {sum=sum-term;}else {sum=sum+term;}
        k=k+1;
    }
    return sign*sum;
}
fn im_edge_vote(row,columns,points,end,theta) {
    let cs=im_edge_sine(90-theta);let sn=im_edge_sine(theta);
    bytes_fill(row,0,columns*4);
    let zero=row+(columns/2)*4;
    while points<end {
        let dot=bytes_load32(points)*cs+bytes_load32(points+4)*sn;
        let rho=(dot+536870912-(dot<0))>>30;
        let p=zero+4*rho;
        bytes_store32(p,bytes_load32(p)+1);points=points+8;
    }
    return 0;
}

// Keep a min-heap of at most 'limit' maxima in the output allocation.
// Higher rank means more votes, then smaller theta, then smaller rho.
// 26 vote bits, 8 angle bits and 27 biased distance bits fit in 61 bits.
fn im_edge_sink(heap,n,rank) {
    let k=0;let child=1;
    while child<n {
        if child+1<n && load64(heap+8*(child+1))<load64(heap+8*child) {child=child+1;}
        let next=load64(heap+8*child);
        if next>=rank {store64(heap+8*k,rank);return 0;}
        store64(heap+8*k,next);k=child;child=2*k+1;
    }
    store64(heap+8*k,rank);return 0;
}
fn im_edge_keep(r,limit,votes,theta,rho) {
    let rank=(votes<<35)|((179-theta)<<27)|(40000000-rho);
    let heap=r+16;let n=load64(r+8);
    if n==limit {
        if rank>load64(heap) {im_edge_sink(heap,n,rank);}
        return 0;
    }
    store64(r+8,n+1);
    while n {
        let k=(n-1)/2;let parent=load64(heap+8*k);
        if rank>=parent {store64(heap+8*n,rank);return 0;}
        store64(heap+8*n,parent);n=k;
    }
    store64(heap,rank);return 0;
}
fn im_edge_lines(r) {
    let n=load64(r+8);let heap=r+16;
    while n {
        let rank=load64(heap);n=n-1;
        if n {im_edge_sink(heap,n,load64(heap+8*n));}
        // Expanding in reverse never overwrites a live heap entry.
        let line=heap+24*n;
        store64(line,40000000-(rank&0x7ffffff));
        store64(line+8,179-((rank>>27)&255));store64(line+16,rank>>35);
    }
    return r;
}
fn im_edge_max3(p) {
    let a=bytes_load32(p-4);let b=bytes_load32(p);let d=bytes_load32(p+4);
    if a>b {b=a;}if d>b {b=d;}return b;
}
fn im_edge_peaks(r,limit,min_votes,theta,prev,row,next,columns) {
    let k=1;
    while k<columns-1 {
        let offset=k*4;let p=row+offset;let votes=bytes_load32(p);
        if votes>=min_votes && votes>bytes_load32(p-4) && votes>=bytes_load32(p+4) {
            let a=im_edge_max3(prev+offset);let b=im_edge_max3(next+offset);
            if (votes>a || (theta==0 && votes==a)) && (votes>b || (theta<179 && votes==b)) {
                im_edge_keep(r,limit,votes,theta,k-columns/2);
            }
        }
        k=k+1;
    }
    return 0;
}
fn image_hough_lines(c,i,threshold,min_votes,max_lines) {
    if !im_edge_source(c,i) {return 0;}
    if threshold<0 || threshold>255 || min_votes<1 || min_votes>40000000 ||
       max_lines<1 || max_lines>65536 {return im_fail(c,"Invalid Hough line parameters");}
    let w=image_width(i);let h=image_height(i);let src=image_pixels(i);
    let active=0;let k=0;
    while k<w*h {
        if im_luma(src+4*k)>=threshold {active=active+1;}
        k=k+1;
    }
    let size=16+24*max_lines;if active<min_votes {size=16;}
    let r=im_edge_alloc(c,size);if !r {return 0;}
    store64(r,size);if active<min_votes {return r;}

    // |rho| <= w+h-2. Keep a zero cell at either end for peak tests.
    let columns=2*(w+h-2)+3;let bytes=8*active+12*columns;
    let points=im_edge_alloc(c,bytes);
    if !points {image_hough_free(r);return 0;}
    let end=points;let y=0;
    while y<h {
        let x=0;
        while x<w {
            if im_luma(src)>=threshold {
                bytes_store32(end,x);bytes_store32(end+4,y);end=end+8;
            }
            src=src+4;x=x+1;
        }
        y=y+1;
    }
    // Three rolling rows suffice for 3x3 nonmaximum suppression. Voting
    // at -1 and 180 naturally reverses rho across the angular seam.
    let prev=end;let row=prev+4*columns;let next=row+4*columns;
    im_edge_vote(prev,columns,points,end,-1);
    im_edge_vote(row,columns,points,end,0);
    let theta=0;
    while theta<180 {
        im_edge_vote(next,columns,points,end,theta+1);
        im_edge_peaks(r,max_lines,min_votes,theta,prev,row,next,columns);
        let old=prev;prev=row;row=next;next=old;theta=theta+1;
    }
    im_edge_drop(points,bytes);return im_edge_lines(r);
}
