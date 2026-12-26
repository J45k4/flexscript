import "motion-flow.flex";

// Cross-check each trajectory at its other endpoint. Retain the confidence
// loss on occluded patches even when the best-looking match has low SAD.
fn im_motion_check(level,f,side) {
    let count=load64(f+40);let cols=load64(f+24);let step=load64(f+16);
    let w=load64(f);let h=load64(f+8);let i=0;
    let frame=load64(level+32+side*8);let stride=load64(level+16);
    let p=f+128+side*count*32;
    while i<count {
        let sx=im_motion_min(w-1,(i%cols)*step+step/2);
        let sy=im_motion_min(h-1,(i/cols)*step+step/2);
        let x=sx+((load64(p)+128)>>8);let y=sy+((load64(p+8)+128)>>8);
        let quality=0;
        if x>=0 && y>=0 && x<w && y<h {
            let q=im_motion_grid_at(f,x,y)+(1-side)*count*32;
            let drift=im_motion_abs(load64(p)+load64(q))+im_motion_abs(load64(p+8)+load64(q+8));
            let src=frame+(sy-4)*stride+sx-4;
            let texture=im_motion_sad(src,src+2,stride)+im_motion_sad(src,src+2*stride,stride);
            quality=im_motion_min(255,32+texture/10);
            if drift>128 {quality=quality*384/(384+2*(drift-128));}
            let sad=load64(p+16);
            if sad>128 {quality=quality*1536/(1536+2*(sad-128));}
        }
        store64(p+24,quality);p=p+32;i=i+1;
    }
    return 0;
}
fn im_motion_change(p,q) {
    let d=im_motion_abs(load8(p)-load8(q))+im_motion_abs(load8(p+1)-load8(q+1))
         +im_motion_abs(load8(p+2)-load8(q+2));
    return (d*im_motion_min(load8(p+3),load8(q+3))+382)/765;
}
fn im_motion_cut(f,a,b) {
    let count=load64(f+40);let cols=load64(f+24);let step=load64(f+16);
    let w=load64(f);let h=load64(f+8);
    let before=0;let after=0;let good=0;let agreement=0;let tracked=0;
    let n=im_motion_min(count,2048);let j=0;
    while j<n {
        let i=(2*j+1)*count/(2*n);let p=f+128+32*i;
        let x=im_motion_min(w-1,(i%cols)*step+step/2);
        let y=im_motion_min(h-1,(i/cols)*step+step/2);
        let qx=im_motion_clip(x+((load64(p)+128)>>8),0,w-1);
        let qy=im_motion_clip(y+((load64(p+8)+128)>>8),0,h-1);
        let src=image_pixels(a)+(y*w+x)*4;let dest=image_pixels(b);
        let change=im_motion_change(src,dest+(y*w+x)*4);
        before=before+change;
        agreement=agreement+load64(p+24);tracked=tracked+change*load64(p+24);
        after=after+im_motion_change(src,dest+(qy*w+qx)*4);
        if load64(p+24)>=64 || load64(p+16)<192 {good=good+1;}
        j=j+1;
    }
    // Two unrelated shots can share enough dark patches for a low SAD.
    // Their chance matches rarely track back to the same point. Require
    // this disagreement both across the frame and where colours changed.
    if n>=64 && before>n*24 && agreement<8*n && tracked<8*before {return 1;}
    // A cut must change the visible colours, not just alpha. Check whether
    // alignment explains the change so fast pans don't look like hard cuts.
    return before>n*32 && after>n*28 && after*5>before*3 &&
           (good*3<n || (after>n*64 && after*10>before*9));
}

// Robust centered similarity transform. The model stores Q8 translation
// and Q16 (scale*cos(angle)-1, scale*sin(angle)). A point stores integer
// pixel coordinates relative to frame center, observed Q8 flow and weight.
fn im_motion_candidate(m,p,q) {
    let a=0;let b=0;
    if p!=q {
        let x=load64(q)-load64(p);let y=load64(q+8)-load64(p+8);
        let u=load64(q+16)-load64(p+16);let v=load64(q+24)-load64(p+24);
        let length=x*x+y*y;
        if length<64 {return 0;}
        a=im_motion_round(256*(x*u+y*v),length);
        b=im_motion_round(256*(x*v-y*u),length);
        if im_motion_abs(a)>8192 || im_motion_abs(b)>12288 {return 0;}
    }
    let tx=load64(p+16)-((a*load64(p)-b*load64(p+8)+128)>>8);
    let ty=load64(p+24)-((a*load64(p+8)+b*load64(p)+128)>>8);
    store64(m,tx);store64(m+8,ty);store64(m+16,a);store64(m+24,b);
    return 1;
}
fn im_motion_residual(m,p) {
    let x=load64(p);let y=load64(p+8);let a=load64(m+16);let b=load64(m+24);
    let dx=load64(p+16)-load64(m)-((a*x-b*y+128)>>8);
    let dy=load64(p+24)-load64(m+8)-((a*y+b*x+128)>>8);
    return im_motion_max(im_motion_abs(dx),im_motion_abs(dy));
}
fn im_motion_score(m,points,n,radius) {
    let end=points+n*40;let score=0;
    while points<end {
        let d=im_motion_residual(m,points);
        if d<radius {score=score+(2*radius-d)*load64(points+32);}
        points=points+40;
    }
    return score;
}
// Refit on consensus points, downweighting observations near the cutoff.
// Center the normal equations so translation and rotation don't compete.
fn im_motion_refit(m,p,n,radius,span) {
    let end=p+n*40;let weight=0;
    let sx=0;let sy=0;let su=0;let sv=0;let length=0;let dot=0;let cross=0;
    while p<end {
        let d=im_motion_residual(m,p);
        if d<radius {
            let w=(4-d*4/radius)*load64(p+32);
            let x=load64(p);let y=load64(p+8);let u=load64(p+16);let v=load64(p+24);
            sx=sx+w*x;sy=sy+w*y;su=su+w*u;sv=sv+w*v;weight=weight+w;
            length=length+w*(x*x+y*y);dot=dot+w*(x*u+y*v);cross=cross+w*(x*v-y*u);
        }
        p=p+40;
    }
    if !weight {return 0;}
    length=length-im_motion_round(sx*sx+sy*sy,weight);
    let a=0;let b=0;
    if n>=8 && length>64*weight {
        a=im_motion_round(256*(dot-im_motion_round(sx*su+sy*sv,weight)),length);
        b=im_motion_round(256*(cross-im_motion_round(sx*sv-sy*su,weight)),length);
        if im_motion_abs(a)*span<24576 || im_motion_abs(a)>8192 {a=0;}
        if im_motion_abs(b)*span<24576 || im_motion_abs(b)>12288 {b=0;}
    }
    store64(m,im_motion_round(su-((a*sx-b*sy+128)>>8),weight));
    store64(m+8,im_motion_round(sv-((a*sy+b*sx+128)>>8),weight));
    store64(m+16,a);store64(m+24,b);return 0;
}
fn im_motion_model(c,f) {
    let count=load64(f+40);let cols=load64(f+24);let step=load64(f+16);
    let w=load64(f);let h=load64(f+8);let span=im_motion_max(w,h);
    let radius=im_motion_min(768,320+span/8);let i=0;let valid=0;
    while i<count {
        if load64(f+128+i*32+24)>=48 {valid=valid+1;}
        i=i+1;
    }
    if valid<3 {return 1;}
    let n=im_motion_min(valid,768);let bytes=n*40+32;
    let points=alloc(bytes);
    if points<=0 {return im_fail(c,"Cannot allocate motion consensus points");}
    let candidate=points+n*40;let best=f+64;
    let j=0;let seen=0;let weight=0;i=0;
    while j<n {
        let p=f+128+i*32;
        if load64(p+24)>=48 {
            if seen==(2*j+1)*valid/(2*n) {
                let out=points+j*40;
                let x=im_motion_min(w-1,(i%cols)*step+step/2);
                let y=im_motion_min(h-1,(i/cols)*step+step/2);
                let votes=1+load64(p+24)/64;
                store64(out,x-w/2);store64(out+8,y-h/2);store64(out+16,load64(p));
                store64(out+24,load64(p+8));store64(out+32,votes);
                j=j+1;weight=weight+votes;
            }
            seen=seen+1;
        }
        i=i+1;
    }
    // Deterministic RANSAC includes identity and translation-only hypotheses.
    let score=im_motion_score(best,points,n,radius);let seed=17;let trial=0;
    while trial<80 && score<2*radius*weight {
        seed=(seed*1664525+1013904223)&0xffffffff;
        let p=points+((seed*n)>>32)*40;let q=p;
        if trial%4 {
            seed=(seed*1664525+1013904223)&0xffffffff;
            q=points+((seed*n)>>32)*40;
        }
        if im_motion_candidate(candidate,p,q) {
            let value=im_motion_score(candidate,points,n,radius);
            if value>score {score=value;bytes_copy(best,candidate,32);}
        }
        trial=trial+1;
    }
    if score*4>=2*radius*weight {
        im_motion_refit(best,points,n,radius,span);
        im_motion_refit(best,points,n,radius,span);
        store64(f+96,score*255/(2*radius*weight));
    }else {bytes_fill(best,0,32);}
    syscall(11,points,bytes,0,0,0,0);return 1;
}
// Exact scrolling is common in captured displays and game cameras. Verify
// every overlapping pixel before extending this single unambiguous vector
// through repeated textures and flat interiors. Newly hidden points have
// zero confidence, including when their colours happen to repeat.
fn im_motion_scroll(f,a,b) {
    if !load64(f+96) {return 0;}
    let dx=im_motion_round(load64(f+64),256);let dy=im_motion_round(load64(f+72),256);
    let w=load64(f);let h=load64(f+8);
    if (!dx && !dy) || im_motion_abs(dx)*2>w || im_motion_abs(dy)*2>h {return 0;}
    let first=im_motion_max(0,-dy)*w+im_motion_max(0,-dx);
    let p=image_pixels(a)+4*first;let q=image_pixels(b)+4*(first+w*dy+dx);
    let n=4*(w-im_motion_abs(dx));let rows=h-im_motion_abs(dy);
    while rows {
        if bytes_common_prefix(p,q,n)!=n {return 0;}
        p=p+4*w;q=q+4*w;rows=rows-1;
    }
    store64(f+64,dx*256);store64(f+72,dy*256);store64(f+80,0);store64(f+88,0);
    store64(f+96,255);store64(f+112,1);
    let count=load64(f+40);let cols=load64(f+24);let step=load64(f+16);
    p=f+128;let side=0;
    while side<2 {
        let i=0;
        while i<count {
            let x=im_motion_min(w-1,(i%cols)*step+step/2)+dx;
            let y=im_motion_min(h-1,(i/cols)*step+step/2)+dy;
            store64(p,dx*256);store64(p+8,dy*256);store64(p+16,0);
            let quality=im_motion_max(64,load64(p+24));
            store64(p+24,quality*(x>=0 && y>=0 && x<w && y<h));
            p=p+32;i=i+1;
        }
        dx= -dx;dy= -dy;side=side+1;
    }
    return 1;
}
// A repeated pattern can lead a coarse search into the wrong basin. Offer
// the camera model as one more hypothesis to poorly tracked patches, keeping
// independently moving objects when their local photometric fit is better.
fn im_motion_repair(level,f,side) {
    let w=load64(f);let h=load64(f+8);let step=load64(f+16);let cols=load64(f+24);
    let count=load64(f+40);let p=f+128+side*count*32;
    let src=load64(level+32+side*8);let dest=load64(level+40-side*8);let stride=load64(level+16);
    let tx=load64(f+64);let ty=load64(f+72);let a=load64(f+80);let b=load64(f+88);
    if side {
        let norm=(65536+a)*(65536+a)+b*b;
        a=im_motion_round((65536+a)*4294967296,norm)-65536;
        b=im_motion_round(-b*4294967296,norm);
        let x=tx;
        tx= -(((65536+a)*x-b*ty+32768)>>16);
        ty= -(((65536+a)*ty+b*x+32768)>>16);
    }
    let i=0;let changes=0;
    while i<count {
        if load64(p+24)<96 && load64(p+16)>32 {
            let x=im_motion_min(w-1,(i%cols)*step+step/2);let y=im_motion_min(h-1,(i/cols)*step+step/2);
            let dx=tx+((a*(x-w/2)-b*(y-h/2))>>8);let dy=ty+((a*(y-h/2)+b*(x-w/2))>>8);
            let d=im_motion_abs(dx-load64(p))+im_motion_abs(dy-load64(p+8));
            let u=(dx+128)>>8;let v=(dy+128)>>8;
            if d>384 && x+u>=0 && y+v>=0 && x+u<w && y+v<h {
                let pos=(y-4)*stride+x-4;let q=dest+pos+v*stride+u;
                let sad=im_motion_sad(src+pos,q,stride);
                if sad+32<load64(p+16) {
                    store64(p,u*256);store64(p+8,v*256);store64(p+16,sad);
                    if sad>=32 && sad<3072 {im_motion_fraction(p,src+pos,q,stride);}
                    changes=changes+1;
                }
            }
        }
        i=i+1;p=p+32;
    }
    return changes;
}
fn im_motion_estimate(c,a,b,sparse) {
    if c<=0 {return 0;}
    im_ok(c);
    if !im_motion_pair(c,a,b) {return 0;}
    let w=image_width(a);let h=image_height(a);let bytes=w*h*4;
    if a==b || bytes_common_prefix(image_pixels(a),image_pixels(b),bytes)==bytes {
        return im_motion_grid(c,w,h,sparse,1);
    }
    let level=im_motion_level(c,w,h);
    if !level {return 0;}
    let alpha=im_motion_translucent(a) || im_motion_translucent(b);
    let channel=im_motion_channel(a,b);
    im_motion_luma(level,0,a,alpha,channel);im_motion_luma(level,1,b,alpha,channel);
    let f=im_motion_pyramid(c,level,sparse,0);
    if !f {im_motion_release(level);return 0;}
    im_motion_check(level,f,0);im_motion_check(level,f,1);
    if im_motion_cut(f,a,b) {store64(f+48,1);}
    else if !im_motion_model(c,f) {image_flow_free(f);f=0;}
    else if !im_motion_scroll(f,a,b) && !sparse && load64(f+96)>=96 {
        if im_motion_repair(level,f,0)+im_motion_repair(level,f,1)>0 {
            im_motion_check(level,f,0);im_motion_check(level,f,1);
        }
    }
    im_motion_release(level);
    return f;
}
fn image_flow(c,a,b) {return im_motion_estimate(c,a,b,0);}
