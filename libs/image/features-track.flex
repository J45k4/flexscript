// Fixed-size template. The tracker owns its samples and retains no images.
// Header words: bytes, frame width/height, x, y, w, h, confidence, misses,
// sample count, sum, Q8 norm and peak correlation. Then (dx,dy,luma) triples.
fn image_tracker_free(t) {if t>0 {syscall(11,t,load64(t),0,0,0,0);}return 0;}
fn image_tracker_x(t) {if t<=0 {return -1;}return load64(t+24);}
fn image_tracker_y(t) {if t<=0 {return -1;}return load64(t+32);}
fn image_tracker_width(t) {if t<=0 {return 0;}return load64(t+40);}
fn image_tracker_height(t) {if t<=0 {return 0;}return load64(t+48);}
fn image_tracker_confidence(t) {if t<=0 {return 0;}return load64(t+56);}
fn image_tracker_misses(t) {if t<=0 {return 0;}return load64(t+64);}
fn image_tracker_lost(t) {return image_tracker_misses(t)>0;}
fn image_tracker_score(t) {if t<=0 {return 0;}return load64(t+96);}

fn image_tracker_create(c,i,x,y,w,h) {
    if c<=0 {return 0;}im_ok(c);
    if !im_image_valid(i) || x<0 || y<0 || w<4 || h<4 || x>image_width(i)-w || y>image_height(i)-h {
        return im_fail(c,"Invalid tracking rectangle");
    }
    let nx=w;let ny=h;
    if nx>32 {nx=32;}if ny>32 {ny=32;}
    let n=nx*ny;let bytes=104+n*24;let t=alloc(bytes);
    if t<=0 {return im_fail(c,"Cannot allocate tracker");}
    store64(t,bytes);store64(t+8,image_width(i));store64(t+16,image_height(i));
    store64(t+24,x);store64(t+32,y);store64(t+40,w);store64(t+48,h);
    store64(t+56,1000);store64(t+72,n);store64(t+96,1000);
    // Sample every small-ROI pixel. For larger regions use one repeatable
    // offset per cell to avoid sampling the same phase of a periodic texture.
    let seed=14641;let sum=0;let squares=0;let p=t+104;let row=0;
    while row<ny {
        let col=0;
        while col<nx {
            let u=col*w/nx;let v=row*h/ny;
            seed=(seed*1664525+1013904223)&4294967295;u=u+(seed>>8)%((col+1)*w/nx-u);
            seed=(seed*1664525+1013904223)&4294967295;v=v+(seed>>8)%((row+1)*h/ny-v);
            let pixel=image_pixels(i)+(y+v)*image_stride(i)+(x+u)*4;
            let l=im_feat_pixel(pixel,image_has_alpha(i));
            store64(p,u);store64(p+8,v);store64(p+16,l);p=p+24;
            sum=sum+l;squares=squares+l*l;col=col+1;
        }
        row=row+1;
    }
    let variance=n*squares-sum*sum;
    if variance<9*n*n {
        image_tracker_free(t);return im_fail(c,"Tracking rectangle has too little contrast");
    }
    store64(t+80,sum);store64(t+88,im_feat_root(variance<<16));return t;
}

// Zero-mean normalized cross correlation. With at most 1024 samples the
// scaled numerator fits i64. Take the two Q8 roots separately so that the
// product of the unscaled variances never has to fit in a word.
fn im_feat_correlation(t,offsets,p) {
    let n=load64(t+72);let end=offsets+n*16;
    let sum=0;let squares=0;let dot=0;
    while offsets<end {
        let l=load8(p+load64(offsets));
        sum=sum+l;squares=squares+l*l;dot=dot+l*load64(offsets+8);
        offsets=offsets+16;
    }
    let cov=n*dot-sum*load64(t+80);let variance=n*squares-sum*sum;
    if cov<=0 || variance<9*n*n {return 0;}
    let norm=load64(t+88)*im_feat_root(variance<<16);
    let score=(cov*65536000+norm/2)/norm;
    if score>1000 {return 1000;}return score;
}
fn im_feat_peak(t,offsets,gray,stride,scores,left,top,nx,ny,min_confidence) {
    let bx=image_tracker_x(t)-left;let by=image_tracker_y(t)-top;
    let ox=bx;let oy=by;let best=0;let distance=0;
    let y=0;
    while y<ny {
        let x=0;
        while x<nx {
            let score=im_feat_correlation(t,offsets,gray+y*stride+x);
            bytes_store32(scores+(y*nx+x)*4,score);
            let ds=(x-ox)*(x-ox)+(y-oy)*(y-oy);
            if score>best || (score==best && ds<distance) {
                best=score;distance=ds;bx=x;by=y;
            }
            x=x+1;
        }
        y=y+1;
    }
    // Compare with the strongest distinct peak. Samples on the winning
    // peak's own shoulder should not count as a second object.
    let rx=image_tracker_width(t)/4;let ry=image_tracker_height(t)/4;
    let second=0;y=0;
    while y<ny {
        let x=0;
        while x<nx {
            if im_feat_abs(x-bx)>rx || im_feat_abs(y-by)>ry {
                let score=bytes_load32(scores+(y*nx+x)*4);
                if score>second {second=score;}
            }
            x=x+1;
        }
        y=y+1;
    }
    let confidence=(best-second)*8;
    if confidence>best {confidence=best;}
    store64(t+56,confidence);store64(t+96,best);
    if confidence<min_confidence {
        let misses=load64(t+64);
        if misses<2147483647 {store64(t+64,misses+1);}
        return 0;
    }
    store64(t+24,left+bx);store64(t+32,top+by);store64(t+64,0);return 1;
}
fn image_tracker_update(c,t,i,radius,min_confidence) {
    if c<=0 {return 0;}im_ok(c);
    if t<=0 || !im_image_valid(i) || radius<0 || radius>128 || min_confidence<1 || min_confidence>1000
        || image_width(i)!=load64(t+8) || image_height(i)!=load64(t+16) {
        return im_fail(c,"Invalid tracking frame, radius or confidence");
    }
    let w=image_tracker_width(t);let h=image_tracker_height(t);
    let left=image_tracker_x(t)-radius;let top=image_tracker_y(t)-radius;
    let right=image_tracker_x(t)+radius;let bottom=image_tracker_y(t)+radius;
    if left<0 {left=0;}if top<0 {top=0;}
    if right>image_width(i)-w {right=image_width(i)-w;}
    if bottom>image_height(i)-h {bottom=image_height(i)-h;}
    let nx=right-left+1;let ny=bottom-top+1;
    let stride=w+nx-1;let rows=h+ny-1;let n=load64(t+72);
    let bytes=n*16+nx*ny*4+stride*rows;let work=alloc(bytes);
    if work<=0 {return im_fail(c,"Cannot allocate tracking workspace");}
    let scores=work+n*16;let gray=scores+nx*ny*4;
    im_feat_luma(i,left,top,stride,rows,gray);
    let k=0;
    while k<n {
        let p=t+104+k*24;
        store64(work+k*16,load64(p)+load64(p+8)*stride);
        store64(work+k*16+8,load64(p+16));k=k+1;
    }
    let ok=im_feat_peak(t,work,gray,stride,scores,left,top,nx,ny,min_confidence);
    syscall(11,work,bytes,0,0,0,0);return ok;
}
