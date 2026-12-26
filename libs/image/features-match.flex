// Match header: allocation bytes, count, inliers, a, b, tx, ty, summed error.
// The similarity maps (x,y) to (a*x-b*y+tx, b*x+a*y+ty), in Q16.
// Records store source index, target index, Hamming distance and inlier flag.
fn image_matches_free(m) {if m>0 {syscall(11,m,load64(m),0,0,0,0);}return 0;}
fn image_match_count(m) {if m<=0 {return 0;}return load64(m+8);}
fn image_match_inlier_count(m) {if m<=0 {return 0;}return load64(m+16);}
fn image_match_a_q16(m) {if m<=0 {return 0;}return load64(m+24);}
fn image_match_b_q16(m) {if m<=0 {return 0;}return load64(m+32);}
fn image_match_tx_q16(m) {if m<=0 {return 0;}return load64(m+40);}
fn image_match_ty_q16(m) {if m<=0 {return 0;}return load64(m+48);}
fn im_feat_match_at(m,k) {
    if k<0 || k>=image_match_count(m) {return 0;}
    return m+64+k*32;
}
fn image_match_from(m,k) {let p=im_feat_match_at(m,k);if !p {return -1;}return load64(p);}
fn image_match_to(m,k) {let p=im_feat_match_at(m,k);if !p {return -1;}return load64(p+8);}
fn image_match_distance(m,k) {let p=im_feat_match_at(m,k);if !p {return -1;}return load64(p+16);}
fn image_match_inlier(m,k) {let p=im_feat_match_at(m,k);if !p {return 0;}return load64(p+24);}

fn im_feat_popcount(x) {
    x=x-((x>>1)&0x5555555555555555);
    x=(x&0x3333333333333333)+((x>>2)&0x3333333333333333);
    x=(x+(x>>4))&0x0f0f0f0f0f0f0f0f;
    return ((x*0x0101010101010101)>>56)&255;
}
fn im_feat_hamming(a,b) {
    return im_feat_popcount(load64(a)^load64(b))+im_feat_popcount(load64(a+8)^load64(b+8))
        +im_feat_popcount(load64(a+16)^load64(b+16))+im_feat_popcount(load64(a+24)^load64(b+24));
}
fn image_feature_distance(a,i,b,j) {
    let p=image_feature_descriptor(a,i);let q=image_feature_descriptor(b,j);
    if !p || !q {return -1;}
    return im_feat_hamming(p,q);
}
fn im_feat_nearest(p,index,d) {
    let best=load64(p);
    if d<best {store64(p+8,best);store64(p,d);store64(p+16,index);}
    else if d<load64(p+8) {store64(p+8,d);}
    return 0;
}
fn im_feat_unique(p,ratio) {
    let second=load64(p+8);
    return second==257 || load64(p)*100<second*ratio;
}
// Accumulate both directions in a single pass through the distance matrix.
fn im_feat_pairs(m,first,second,limit,ratio,neighbors,pairs) {
    let n=image_feature_count(first);let k=image_feature_count(second);
    let reverse=neighbors+n*24;
    let p=neighbors;
    while p<reverse+k*24 {store64(p,257);store64(p+8,257);p=p+24;}
    let i=0;
    while i<n {
        let a=first+16+i*72+40;let j=0;
        while j<k {
            let d=im_feat_hamming(a,second+16+j*72+40);
            im_feat_nearest(neighbors+i*24,j,d);im_feat_nearest(reverse+j*24,i,d);j=j+1;
        }
        i=i+1;
    }
    let count=0;i=0;
    while i<n {
        let near=neighbors+i*24;let j=load64(near+16);let back=reverse+j*24;
        if load64(near)<=limit && load64(back+16)==i && im_feat_unique(near,ratio) && im_feat_unique(back,ratio) {
            let rec=m+64+count*32;
            store64(rec,i);store64(rec+8,j);store64(rec+16,load64(near));
            let xy=pairs+count*32;
            bytes_copy(xy,first+16+i*72,16);bytes_copy(xy+16,second+16+j*72,16);
            count=count+1;
        }
        i=i+1;
    }
    store64(m+8,count);return count;
}

// Reject large residuals before squaring. Even at the largest tolerance
// and point count the sum of accepted squared errors fits a signed word.
fn im_feat_residual(p,a,b,tx,ty,tol) {
    let x=load64(p);let y=load64(p+8);
    let dx=a*x-b*y+tx-65536*load64(p+16);
    let dy=b*x+a*y+ty-65536*load64(p+24);
    if dx < -tol || dx>tol || dy < -tol || dy>tol {return -1;}
    let sq=dx*dx+dy*dy;
    if sq>tol*tol {return -1;}
    return sq;
}
// A two-point fit and a centered least-squares fit share the same formula.
// For up to 2048 points with a 14-pixel margin in a 40 MP image, even
// n*sum(x*x+y*y) stays in i64. Reduce the fraction before Q16 conversion.
fn im_feat_model(m,pairs,tol,dot,cross,den,sx,sy,su,sv,n) {
    while den>70368744177663 || im_feat_abs(dot)>70368744177663 || im_feat_abs(cross)>70368744177663 {
        den=den/2;dot=dot/2;cross=cross/2;
    }
    if den<=0 {return 0;}
    let a=im_feat_round(65536*dot,den);let b=im_feat_round(65536*cross,den);
    if im_feat_abs(a)>262144 || im_feat_abs(b)>262144 {return 0;}
    let scale2=a*a+b*b;
    if scale2<16384*16384 || scale2>262144*262144 {return 0;}
    let tx=im_feat_round(su*65536-a*sx+b*sy,n);
    let ty=im_feat_round(sv*65536-b*sx-a*sy,n);
    let votes=0;let error=0;let p=pairs;let end=pairs+image_match_count(m)*32;
    while p<end {
        let e=im_feat_residual(p,a,b,tx,ty,tol);
        if e>=0 {votes=votes+1;error=error+e;}
        p=p+32;
    }
    if votes<3 || votes<load64(m+16) || (votes==load64(m+16) && error>=load64(m+56)) {return 0;}
    store64(m+16,votes);store64(m+24,a);store64(m+32,b);
    store64(m+40,tx);store64(m+48,ty);store64(m+56,error);return 1;
}
fn im_feat_sample_pair(m,pairs,tol,p,q) {
    let x=load64(p)-load64(q);let y=load64(p+8)-load64(q+8);
    let u=load64(p+16)-load64(q+16);let v=load64(p+24)-load64(q+24);
    return im_feat_model(m,pairs,tol,x*u+y*v,x*v-y*u,x*x+y*y,
        load64(p)+load64(q),load64(p+8)+load64(q+8),
        load64(p+16)+load64(q+16),load64(p+24)+load64(q+24),2);
}
fn im_feat_refine(m,pairs,tol) {
    let sx=0;let sy=0;let su=0;let sv=0;let dot=0;let cross=0;let den=0;
    let p=pairs;let end=pairs+image_match_count(m)*32;
    while p<end {
        if im_feat_residual(p,load64(m+24),load64(m+32),load64(m+40),load64(m+48),tol)>=0 {
            let x=load64(p);let y=load64(p+8);let u=load64(p+16);let v=load64(p+24);
            sx=sx+x;sy=sy+y;su=su+u;sv=sv+v;
            den=den+x*x+y*y;dot=dot+x*u+y*v;cross=cross+x*v-y*u;
        }
        p=p+32;
    }
    let n=image_match_inlier_count(m);
    return im_feat_model(m,pairs,tol,n*dot-(sx*su+sy*sv),n*cross-(sx*sv-sy*su),
        n*den-(sx*sx+sy*sy),sx,sy,su,sv,n);
}
fn im_feat_consensus(m,pairs,tol) {
    let n=image_match_count(m);
    if n<3 {return 0;}
    // Enumerate small sets. Bound the work on large sets with a repeatable
    // sequence of distinct-index pairs, independent of global random state.
    if n<=56 {
        let i=0;
        while i<n-1 && image_match_inlier_count(m)<n {
            let j=i+1;
            while j<n && image_match_inlier_count(m)<n {
                im_feat_sample_pair(m,pairs,tol,pairs+i*32,pairs+j*32);j=j+1;
            }
            i=i+1;
        }
    }else {
        let seed=90311;let k=0;
        while k<1536 && image_match_inlier_count(m)<n {
            seed=(seed*1664525+1013904223)&4294967295;let i=(seed>>8)%n;
            seed=(seed*1664525+1013904223)&4294967295;let j=(seed>>8)%(n-1);
            if j>=i {j=j+1;}
            im_feat_sample_pair(m,pairs,tol,pairs+i*32,pairs+j*32);k=k+1;
        }
    }
    if !image_match_inlier_count(m) {return 0;}
    let pass=0;
    while pass<3 && im_feat_refine(m,pairs,tol) {pass=pass+1;}
    let k=0;
    while k<n {
        let e=im_feat_residual(pairs+k*32,load64(m+24),load64(m+32),load64(m+40),load64(m+48),tol);
        store64(m+64+k*32+24,e>=0);k=k+1;
    }
    return image_match_inlier_count(m);
}
fn image_match_features(c,first,second,max_distance,ratio_percent,tolerance) {
    if c<=0 {return 0;}im_ok(c);
    if first<=0 || second<=0 || max_distance<0 || max_distance>256 || ratio_percent<1
        || ratio_percent>100 || tolerance<1 || tolerance>256 {
        return im_fail(c,"Invalid feature matching arguments");
    }
    let n=image_feature_count(first);let k=image_feature_count(second);
    let capacity=n;if k<n {capacity=k;}
    let bytes=64+capacity*32;let m=alloc(bytes);
    if m<=0 {return im_fail(c,"Cannot allocate feature matches");}
    store64(m,bytes);if !capacity {return m;}
    let size=(n+k)*24+capacity*32;let work=alloc(size);
    if work<=0 {image_matches_free(m);return im_fail(c,"Cannot allocate matching workspace");}
    let pairs=work+(n+k)*24;
    im_feat_pairs(m,first,second,max_distance,ratio_percent,work,pairs);
    im_feat_consensus(m,pairs,tolerance*65536);
    syscall(11,work,size,0,0,0,0);return m;
}
