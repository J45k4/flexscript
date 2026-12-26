import "../../libs/image/features.flex";
import "../../scripts/lib/host.flex";

global feature_checks=0;
fn ft_check(ok,label) {h_assert(ok,label);feature_checks=feature_checks+1;return 0;}
fn ft_near(v,w,tol) {return v>=w-tol && v<=w+tol;}
fn ft_hash(x,y) {
    let r=(x*7243337+y*871783+81711129)&4294967295;
    r=((r^(r>>16))*73244475)&4294967295;
    r=((r^(r>>16))*73244475)&4294967295;
    return r^(r>>16);
}
fn ft_pixel(i,x,y) {return image_pixels(i)+y*image_stride(i)+x*4;}
fn ft_gray(i,x,y,l) {return bytes_store32(ft_pixel(i,x,y),0xff000000+l*65793);}
fn ft_texture(c,w,h) {
    let i=image_create(c,w,h,0);h_assert(i,image_error(c));
    let y=0;
    while y<h {
        let x=0;
        while x<w {
            let l=16+(ft_hash((x+1)/7,(y+2)/7)&127)+(ft_hash(x/3,y/3)&31)+(ft_hash(x,y)&15);
            ft_gray(i,x,y,l);x=x+1;
        }
        y=y+1;
    }
    return i;
}
fn ft_manual(c,i,x,y) {
    let xy=h_take(16);store64(xy,x);store64(xy+8,y);
    return image_describe_features(c,i,xy,1);
}
fn ft_brute_distance(a,b) {
    let d=0;let k=0;
    while k<32 {
        let byte=load8(a+k)^load8(b+k);let bit=0;
        while bit<8 {d=d+((byte>>bit)&1);bit=bit+1;}
        k=k+1;
    }
    return d;
}
// Independent Shi-Tomasi oracle on grayscale input. Compute the 25 gradients
// directly, then use positive semidefiniteness to bracket the lower eigenvalue.
fn ft_smooth(i,x,y) {
    let sum=0;let dy=-1;
    while dy<=1 {
        let dx=-1;
        while dx<=1 {
            sum=sum+load8(ft_pixel(i,x+dx,y+dy))*(1+(dx==0))*(1+(dy==0));
            dx=dx+1;
        }
        dy=dy+1;
    }
    return (sum+8)/16;
}
fn ft_corner_score(i,x,y) {
    let xx=0;let xy=0;let yy=0;let v=y-2;
    while v<=y+2 {
        let u=x-2;
        while u<=x+2 {
            let dx=ft_smooth(i,u+1,v)-ft_smooth(i,u-1,v);
            let dy=ft_smooth(i,u,v+1)-ft_smooth(i,u,v-1);
            xx=xx+dx*dx;xy=xy+dx*dy;yy=yy+dy*dy;u=u+1;
        }
        v=v+1;
    }
    let lo=0;let hi=65025;
    while lo<hi {
        let mid=(lo+hi+1)/2;let a=2*xx-50*mid+25;let b=2*yy-50*mid+25;
        if a>=0 && b>=0 && a*b>=4*xy*xy {lo=mid;}else {hi=mid-1;}
    }
    return lo;
}
fn ft_corners(c) {
    let i=image_create(c,100,100,0);let y=20;
    while y<80 {let x=20;while x<80 {ft_gray(i,x,y,255);x=x+1;}y=y+1;}
    let f=image_detect_features(c,i,64,100,5);
    ft_check(f && image_feature_count(f)==4,"four square corners");
    let k=0;
    while k<4 {
        ft_check(ft_near(image_feature_x(f,k),20+59*(k%2),1),"square corner x");
        ft_check(ft_near(image_feature_y(f,k),20+59*(k/2),1),"square corner y");
        ft_check(image_feature_score(f,k)>8000,"strong square corner score");
        k=k+1;
    }
    let m=image_match_features(c,f,f,80,85,2);
    ft_check(m && !image_match_count(m),"ambiguous symmetric corners rejected");
    image_matches_free(m);image_features_free(f);
    f=image_detect_features(c,i,64,100,100);
    ft_check(image_feature_count(f)==1,"minimum spacing suppresses all other corners");
    image_features_free(f);
    f=image_detect_features(c,i,1,65025,1);
    ft_check(f && !image_feature_count(f),"high score cutoff");image_features_free(f);
    y=0;
    while y<100 {bytes_fill(ft_pixel(i,0,y),0,200);bytes_fill(ft_pixel(i,50,y),255,200);y=y+1;}
    f=image_detect_features(c,i,64,1,1);
    ft_check(f && !image_feature_count(f),"straight edge has no two-axis response");
    image_features_free(f);image_free(i);
    i=ft_texture(c,29,29);f=image_detect_features(c,i,1,1,4096);
    ft_check(image_feature_count(f)==1 && image_feature_x(f,0)==14 && image_feature_y(f,0)==14
        && image_feature_score(f,0)==ft_corner_score(i,14,14),"single eligible point and clipped mask");
    image_features_free(f);image_free(i);
    i=ft_texture(c,161,119);
    f=image_detect_features(c,i,64,50,8);
    let again=image_detect_features(c,i,64,50,8);
    k=0;
    while k<image_feature_count(f) {
        ft_check(image_feature_score(f,k)==ft_corner_score(i,image_feature_x(f,k),image_feature_y(f,k)),
            "packed sliding tensor agrees with direct eigenvalue test");
        k=k+1;
    }
    image_free(i);
    ft_check(image_feature_count(f)==64 && image_feature_count(again)==64,"feature cap and lifetime");
    k=0;
    while k<64 {
        let x=image_feature_x(f,k);let py=image_feature_y(f,k);
        ft_check(x>=14 && x<147 && py>=14 && py<105,"descriptor footprint in image");
        ft_check(image_feature_score(f,k)>=50 && (!k || image_feature_score(f,k-1)>=image_feature_score(f,k)),
            "descending scores above threshold");
        ft_check(image_feature_x(again,k)==x && image_feature_y(again,k)==py
            && image_feature_score(again,k)==image_feature_score(f,k) && !image_feature_distance(f,k,again,k),
            "repeatable keypoints and descriptors");
        let j=0;
        while j<k {
            let dx=x-image_feature_x(f,j);let dy=py-image_feature_y(f,j);
            ft_check(dx*dx+dy*dy>=64,"Euclidean spacing");
            j=j+1;
        }
        let d=ft_brute_distance(image_feature_descriptor(f,0),image_feature_descriptor(f,k));
        ft_check(d==image_feature_distance(f,0,f,k),"Hamming distance agrees with bit-by-bit count");
        k=k+1;
    }
    image_features_free(again);image_features_free(f);return 0;
}

// Independently inverse-map a translated image, a quarter-turn, and a
// rotation plus scale with a=1.05, b=0.35 about (128,96). Add a luma offset.
fn ft_warp(c,src,mode) {
    let w=image_width(src);let h=image_height(src);let out=0;
    if mode==1 {out=image_create(c,h,w,0);}else {out=image_create(c,w,h,0);}
    let y=0;
    while y<image_height(out) {
        let x=0;
        while x<image_width(out) {
            let l=0;
            if mode==1 {l=load8(ft_pixel(src,y,h-1-x));}
            else if mode==2 {
                let u=6*(x-128)+2*(y-96)+7*128;let v=6*(y-96)-2*(x-128)+7*96;
                if u>=0 && u<7*(w-1) && v>=0 && v<7*(h-1) {
                    let p=ft_pixel(src,u/7,v/7);let q=p+image_stride(src);
                    let top=load8(p)*(7-u%7)+load8(p+4)*(u%7);
                    let bottom=load8(q)*(7-u%7)+load8(q+4)*(u%7);
                    l=(top*(7-v%7)+bottom*(v%7)+24)/49;
                }
            }else {
                let u=x-7;let v=y+5;
                if u>=0 && v<h {l=load8(ft_pixel(src,u,v));}
            }
            ft_gray(out,x,y,l+25);x=x+1;
        }
        y=y+1;
    }
    return out;
}
fn ft_motion(c) {
    let src=ft_texture(c,256,192);
    let f=image_detect_features(c,src,512,50,6);
    ft_check(image_feature_count(f)>300,"many repeatable landmarks");
    let mode=0;
    while mode<3 {
        let target=ft_warp(c,src,mode);let g=image_detect_features(c,target,512,50,6);
        let m=image_match_features(c,f,g,85,85,2);h_assert(m,image_error(c));
        let n=image_match_count(m);let inliers=image_match_inlier_count(m);
        if mode==0 {
            ft_check(inliers>350 && ft_near(image_match_a_q16(m),65536,64) && ft_near(image_match_b_q16(m),0,64)
                && ft_near(image_match_tx_q16(m),7*65536,8192) && ft_near(image_match_ty_q16(m),-5*65536,8192),
                "translation and exposure");
        }else if mode==1 {
            ft_check(inliers>400 && ft_near(image_match_a_q16(m),0,64) && ft_near(image_match_b_q16(m),65536,64)
                && ft_near(image_match_tx_q16(m),191*65536,8192) && ft_near(image_match_ty_q16(m),0,8192),
                "quarter-turn");
            let a=ft_manual(c,src,90,120);let b=ft_manual(c,target,71,90);
            ft_check(a && b && !image_feature_distance(a,0,b,0),"steered descriptor rotates exactly");
            ft_check(image_feature_cos_q15(a,0)==image_feature_sin_q15(b,0)
                && image_feature_sin_q15(a,0)==-image_feature_cos_q15(b,0),"rotated centroid direction");
            image_features_free(a);image_features_free(b);
        }else {
            ft_check(inliers>=100 && ft_near(image_match_a_q16(m),68813,512)
                && ft_near(image_match_b_q16(m),22938,512) && ft_near(image_match_tx_q16(m),1782579,65536)
                && ft_near(image_match_ty_q16(m),-3250586,65536),"oblique rotation and magnification");
        }
        let k=0;let count=0;let last=-1;let exact=0;
        while k<n {
            let a=image_match_from(m,k);let b=image_match_to(m,k);
            ft_check(a>last && a<image_feature_count(f) && b>=0 && b<image_feature_count(g),"mutual indices");
            last=a;
            ft_check(image_match_distance(m,k)==image_feature_distance(f,a,g,b)
                && image_match_distance(m,k)<=85,"reported descriptor distance");
            if image_match_inlier(m,k) {
                let x=image_feature_x(f,a);let y=image_feature_y(f,a);
                let u=image_feature_x(g,b);let v=image_feature_y(g,b);
                // Tied scores and the descriptor border can shift an NMS winner by a pixel.
                if !mode {
                    ft_check(ft_near(u,x+7,1) && ft_near(v,y-5,1),"translated inlier");
                    if u==x+7 && v==y-5 {exact=exact+1;}
                }
                if mode==1 {
                    ft_check(ft_near(u,191-y,1) && ft_near(v,x,1),"rotated inlier");
                    if u==191-y && v==x {exact=exact+1;}
                }
                if mode==2 {
                    let dx=20*(u-128)-21*(x-128)+7*(y-96);let dy=20*(v-96)-7*(x-128)-21*(y-96);
                    ft_check(dx*dx+dy*dy<=80*80,"magnified inlier within four pixels of ground truth");
                }
                count=count+1;
            }
            k=k+1;
        }
        ft_check(count==inliers,"inlier count agrees with mask");
        if mode<2 {ft_check(exact*100>=97*inliers,"at least 97 percent pixel-exact inliers");}
        image_matches_free(m);image_features_free(g);image_free(target);mode=mode+1;
    }
    image_features_free(f);image_free(src);return 0;
}

// Two independently moving regions with perfectly matching descriptors.
// The smaller region must fail geometry even though every distance is zero.
fn ft_outliers(c) {
    let i=ft_texture(c,320,224);let j=image_create(c,320,224,0);
    let y=0;
    while y<224 {
        let x=0;
        while x<320 {
            let u=x-6;let v=y+4;
            if x>=200 {u=x+9;v=y-8;}
            if u>=0 && u<320 && v>=0 && v<224 {ft_gray(j,x,y,20+load8(ft_pixel(i,u,v)));}
            x=x+1;
        }
        y=y+1;
    }
    let a=h_take(63*16);let b=h_take(63*16);let k=0;
    while k<63 {
        let x=26+(k%9)*24;let py=30+(k/9)*24;let dx=6;let dy=-4;
        if k%9>=6 {x=x+59;dx=-9;dy=8;}
        store64(a+16*k,x);store64(a+16*k+8,py);
        store64(b+16*(62-k),x+dx);store64(b+16*(62-k)+8,py+dy);k=k+1;
    }
    let first=image_describe_features(c,i,a,63);let second=image_describe_features(c,j,b,63);
    h_assert(first && second,image_error(c));image_free(i);image_free(j);
    let m=image_match_features(c,first,second,0,80,1);
    let again=image_match_features(c,first,second,0,80,1);
    image_features_free(first);image_features_free(second);
    ft_check(image_match_count(m)==63 && image_match_inlier_count(m)==42,"dominant motion wins consensus");
    ft_check(image_match_a_q16(m)==65536 && image_match_b_q16(m)==0
        && image_match_tx_q16(m)==6*65536 && image_match_ty_q16(m)==-4*65536,"outlier-resistant fit");
    k=0;
    while k<63 {
        ft_check(image_match_from(m,k)==k && image_match_to(m,k)==62-k && !image_match_distance(m,k),
            "reordered exact match");
        ft_check(image_match_inlier(m,k)==(k%9<6) && image_match_inlier(m,k)==image_match_inlier(again,k),
            "deterministic geometric outlier rejection");
        k=k+1;
    }
    image_matches_free(m);image_matches_free(again);return 0;
}

fn ft_stamp(i,x,y,w,h,mode) {
    let v=0;
    while v<h {
        let u=0;
        while u<w {
            let l=16+ft_hash(u,v)%92;
            if mode==1 {l=2*l+17;}
            if mode==2 && (u+v)%2 {l=16+ft_hash(u+40,v)%92;}
            if mode==3 && !u {l=40;}
            ft_gray(i,x+u,y+v,l);u=u+1;
        }
        v=v+1;
    }
    return 0;
}
fn ft_tracking(c) {
    let frame=ft_texture(c,106,80);ft_stamp(frame,4,12,13,11,0);
    let t=image_tracker_create(c,frame,4,12,13,11);h_assert(t,image_error(c));
    image_free(frame);
    ft_check(image_tracker_width(t)==13 && image_tracker_height(t)==11 && image_tracker_confidence(t)==1000,
        "tracker owns its initial template");
    let k=1;
    while k<=12 {
        frame=ft_texture(c,106,80);let x=4+k*4;let y=12+k*2;
        ft_stamp(frame,x,y,13,11,k%2);ft_stamp(frame,x+20,y,13,11,2);
        let radius=6;if k>8 {radius=24;}
        ft_check(image_tracker_update(c,t,frame,radius,800),"multi-frame track");
        ft_check(image_tracker_x(t)==x && image_tracker_y(t)==y && image_tracker_confidence(t)==1000
            && !image_tracker_lost(t),"exact translation across gain changes and distractors");
        image_free(frame);k=k+1;
    }
    frame=ft_texture(c,106,80);ft_stamp(frame,55,34,13,11,3);
    ft_check(image_tracker_update(c,t,frame,6,800) && image_tracker_x(t)==55 && image_tracker_y(t)==34
        && image_tracker_score(t)<1000,"minor occlusion lowers correlation");
    image_free(frame);
    frame=image_create(c,106,80,0);
    ft_check(!image_tracker_update(c,t,frame,12,800) && !image_error(c) && image_tracker_lost(t)
        && !image_tracker_confidence(t) && image_tracker_misses(t)==1,"full occlusion");
    image_free(frame);
    frame=ft_texture(c,106,80);ft_stamp(frame,35,34,13,11,0);ft_stamp(frame,75,34,13,11,1);
    ft_check(!image_tracker_update(c,t,frame,22,800) && image_tracker_score(t)==1000
        && !image_tracker_confidence(t) && image_tracker_misses(t)==2,"indistinguishable targets are ambiguous");
    ft_check(image_tracker_x(t)==55 && image_tracker_y(t)==34,"loss holds the last accepted box");
    image_free(frame);
    frame=ft_texture(c,106,80);ft_stamp(frame,70,23,13,11,1);
    ft_check(!image_tracker_update(c,t,frame,6,800) && image_tracker_misses(t)==3,"target outside radius");
    ft_check(image_tracker_update(c,t,frame,20,800) && image_tracker_x(t)==70 && image_tracker_y(t)==23
        && !image_tracker_misses(t),"reacquisition from the immutable template");
    image_free(frame);
    frame=ft_texture(c,106,80);ft_stamp(frame,93,69,13,11,0);
    ft_check(image_tracker_update(c,t,frame,128,800) && image_tracker_x(t)==93 && image_tracker_y(t)==69,
        "bottom-right search endpoint");
    ft_check(image_tracker_update(c,t,frame,0,1000),"zero-radius verification");
    image_free(frame);
    frame=ft_texture(c,105,80);
    ft_check(!image_tracker_update(c,t,frame,8,800) && image_error(c) && !image_tracker_lost(t)
        && image_tracker_x(t)==93 && image_tracker_confidence(t)==1000,"invalid update preserves tracker state");
    image_free(frame);image_tracker_free(t);
    frame=ft_texture(c,98,77);ft_stamp(frame,0,0,80,56,0);
    t=image_tracker_create(c,frame,0,0,80,56);image_free(frame);
    frame=ft_texture(c,98,77);ft_stamp(frame,18,21,80,56,1);
    ft_check(image_tracker_update(c,t,frame,24,950) && image_tracker_x(t)==18 && image_tracker_y(t)==21,
        "stratified sampling of a large ROI");
    image_tracker_free(t);image_free(frame);return 0;
}

fn ft_limits(c) {
    let i=image_create(c,28,30,0);let f=image_detect_features(c,i,64,1,1);
    ft_check(f && !image_feature_count(f) && !image_error(c),"small image yields empty success");
    ft_check(!ft_manual(c,i,14,14) && image_error(c),"point too close to an edge");
    ft_check(!image_tracker_create(c,i,0,0,28,30) && image_error(c),"flat target rejected");
    image_free(i);
    i=ft_texture(c,60,60);
    let a=ft_manual(c,i,14,14);let b=ft_manual(c,i,45,45);
    ft_check(a && b && !image_feature_score(a,0),"both inclusive footprint endpoints");
    let m=image_match_features(c,a,a,0,100,1);
    ft_check(image_match_count(m)==1 && !image_match_inlier_count(m) && !image_match_inlier(m,0)
        && !image_match_a_q16(m),"one raw match cannot establish a model");
    ft_check(image_match_from(m,-1)==-1 && image_match_to(m,1)==-1 && image_match_distance(m,1)==-1
        && !image_match_inlier(m,1),"checked match accessors");
    image_matches_free(m);
    m=image_match_features(c,a,f,256,100,256);
    ft_check(m && !image_match_count(m) && !image_error(c),"empty match success");
    image_matches_free(m);image_features_free(f);
    let xy=h_take(32);store64(xy,14);store64(xy+8,14);bytes_copy(xy+16,xy,16);
    let dup=image_describe_features(c,i,xy,2);
    m=image_match_features(c,a,dup,0,100,1);
    ft_check(m && !image_match_count(m),"forward ratio rejects ties");image_matches_free(m);
    m=image_match_features(c,dup,a,0,100,1);
    ft_check(m && !image_match_count(m),"reverse ratio rejects ties");
    image_matches_free(m);image_features_free(dup);
    store64(xy,15);store64(xy+16,16);
    let close=image_describe_features(c,i,xy,2);
    let best=image_feature_distance(a,0,close,0);let runner=image_feature_distance(a,0,close,1);
    ft_check(best>0 && best<runner,"distinct neighboring descriptors");
    let cutoff=100*best/runner;
    m=image_match_features(c,a,close,best,cutoff,1);
    ft_check(m && !image_match_count(m),"forward ratio below cutoff");image_matches_free(m);
    m=image_match_features(c,close,a,best,cutoff,1);
    ft_check(m && !image_match_count(m),"reverse ratio below cutoff");image_matches_free(m);
    m=image_match_features(c,a,close,best,cutoff+1,1);
    ft_check(image_match_count(m)==1 && image_match_to(m,0)==0 && image_match_distance(m,0)==best,
        "ratio above cutoff and inclusive Hamming bound");
    image_matches_free(m);
    m=image_match_features(c,a,close,best-1,100,1);
    ft_check(m && !image_match_count(m),"absolute Hamming bound");
    image_matches_free(m);image_features_free(close);
    f=image_describe_features(c,i,0,0);
    ft_check(f && !image_feature_count(f) && !image_error(c),"empty supplied point array");
    image_features_free(f);
    ft_check(!image_feature_descriptor(a,-1) && image_feature_x(a,1)==-1 && image_feature_y(a,1)==-1
        && image_feature_score(a,1)==-1 && image_feature_distance(a,0,b,2)==-1,"checked feature accessors");
    let max=0x7fffffffffffffff;
    ft_check(!image_detect_features(c,0,64,1,1) && !image_detect_features(c,i,max,1,1)
        && !image_detect_features(c,i,1,0,1) && !image_detect_features(c,i,1,1,4097) && image_error(c),
        "invalid feature parameters");
    ft_check(!image_describe_features(c,i,0,1) && !image_describe_features(c,i,xy,2049)
        && !ft_manual(c,i,max,0) && image_error(c),"invalid point array");
    ft_check(!image_match_features(c,a,b,257,100,1) && !image_match_features(c,a,b,256,0,1)
        && !image_match_features(c,a,b,256,100,0) && !image_match_features(c,a,0,256,100,2)
        && image_error(c),"invalid matching parameters");
    image_features_free(a);image_features_free(b);
    ft_check(!image_tracker_create(c,i,max,0,5,5) && !image_tracker_create(c,i,0,0,max,5)
        && !image_tracker_create(c,i,-1,0,5,5) && !image_tracker_create(c,i,0,0,3,5) && image_error(c),
        "invalid or overflowing tracking rectangle");
    let t=image_tracker_create(c,i,0,0,60,60);
    ft_check(t && image_tracker_update(c,t,i,128,1000),"whole-frame ROI");
    ft_check(!image_tracker_update(c,t,i,129,700) && !image_tracker_update(c,t,i,1,0)
        && !image_tracker_update(c,0,i,4,900) && !image_tracker_update(c,t,0,4,900)
        && image_error(c) && !image_tracker_misses(t),"invalid tracking update");
    let malformed=h_take(48);bytes_copy(malformed,i,48);store64(malformed+16,4);
    ft_check(!image_detect_features(c,malformed,32,1,4) && !image_describe_features(c,malformed,xy,1)
        && !image_tracker_create(c,malformed,0,0,8,8) && !image_tracker_update(c,t,malformed,0,700)
        && image_error(c),"invalid source layout rejected before pixel access");
    image_tracker_free(t);
    let hidden=image_create(c,60,60,1);
    let k=0;while k<3600 {
        bytes_store32(image_pixels(hidden)+k*4,bytes_load32(image_pixels(i)+k*4)&0xffffff);k=k+1;
    }
    f=image_detect_features(c,hidden,64,1,1);
    ft_check(f && !image_feature_count(f) && !image_tracker_create(c,hidden,0,0,40,40),
        "fully transparent texture cannot generate landmarks or a template");
    image_features_free(f);image_free(hidden);image_free(i);
    ft_check(!image_features_free(0) && !image_matches_free(0) && !image_tracker_free(0),"null release");
    return 0;
}
fn main() {
    let c=image_context();h_assert(c,"image context");
    ft_corners(c);ft_motion(c);ft_outliers(c);ft_tracking(c);ft_limits(c);
    image_context_free(c);
    h_print(1,h_cat3("Image features and tracking passed ",h_int(feature_checks)," checks\n"));
    h_reset(0);return 0;
}
