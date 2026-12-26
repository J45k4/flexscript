import "core.flex";
import "features-match.flex";
import "features-track.flex";

// Each owned set has a byte size and count, followed by 72-byte records.
// Each record stores x, y, score, Q15 cosine and sine, and 32 descriptor bytes.
fn image_features_free(f) {if f>0 {syscall(11,f,load64(f),0,0,0,0);}return 0;}
fn image_feature_count(f) {if f<=0 {return 0;}return load64(f+8);}
fn im_feat_at(f,k) {
    if k<0 || k>=image_feature_count(f) {return 0;}
    return f+16+k*72;
}
fn image_feature_x(f,k) {let p=im_feat_at(f,k);if !p {return -1;}return load64(p);}
fn image_feature_y(f,k) {let p=im_feat_at(f,k);if !p {return -1;}return load64(p+8);}
fn image_feature_score(f,k) {let p=im_feat_at(f,k);if !p {return -1;}return load64(p+16);}
fn image_feature_cos_q15(f,k) {let p=im_feat_at(f,k);if !p {return 0;}return load64(p+24);}
fn image_feature_sin_q15(f,k) {let p=im_feat_at(f,k);if !p {return 0;}return load64(p+32);}
fn image_feature_descriptor(f,k) {let p=im_feat_at(f,k);if !p {return 0;}return p+40;}

fn im_feat_abs(a) {if a<0 {return -a;}return a;}
fn im_feat_round(a,b) {if a<0 {return (a-b/2)/b;}return (a+b/2)/b;}
fn im_feat_root(n) {
    if n<=0 {return 0;}
    let r=1<<((word_high_bit(n)+2)/2);
    let s=(r+n/r)/2;
    while s<r {r=s;s=(r+n/r)/2;}
    return r;
}
// Integer BT.601 luma. Composite over black to ignore hidden RGB.
fn im_feat_pixel(p,alpha) {
    let l=im_luma(p);
    if alpha {l=(l*load8(p+3)+127)/255;}
    return l;
}
fn im_feat_luma(i,x,y,w,h,out) {
    let stride=image_stride(i);let row=image_pixels(i)+stride*y+x*4;
    let alpha=image_has_alpha(i);let end=out+w*h;
    while out<end {
        let p=row;let stop=p+w*4;
        while p<stop {
            store8(out,im_feat_pixel(p,alpha));p=p+4;out=out+1;
        }
        row=row+stride;
    }
    return 0;
}
// Smooth with [1 2 1] in both directions. The outermost pixel is never sampled.
fn im_feat_gray(i,raw,gray) {
    let w=image_width(i);let h=image_height(i);
    im_feat_luma(i,0,0,w,h,raw);
    let y=1;
    while y<h-1 {
        let p=raw+w*y;let q=gray+w*y;
        let a=load8(p-w)+2*load8(p)+load8(p+w);
        let b=load8(p-w+1)+2*load8(p+1)+load8(p+w+1);
        let x=1;
        while x<w-1 {
            let d=load8(p+x+1-w)+2*load8(p+x+1)+load8(p+x+1+w);
            store8(q+x,(a+2*b+d+8)>>4);a=b;b=d;x=x+1;
        }
        y=y+1;
    }
    return 0;
}

// Pack the three sums for a 5x5 structure tensor. Each square needs 21
// bits (25*255^2), and the biased cross product fits in the upper 22 bits.
fn im_feat_tensor(p,w) {
    let dx=load8(p+1)-load8(p-1);let dy=load8(p+w)-load8(p-w);
    return dx*dx | ((dy*dy)<<21) | ((dx*dy+65025)<<42);
}
fn im_feat_score(sum,threshold) {
    let xx=sum&2097151;let yy=(sum>>21)&2097151;let xy=((sum>>42)&4194303)-1625625;
    if xx<threshold || yy<threshold {return 0;}
    let d=xx-yy;let sq=d*d+4*xy*xy;let root=im_feat_root(sq);
    // The root is subtracted. Round it up before the final floor division
    // to obtain the nearest integer minimum eigenvalue per pixel.
    if root*root<sq {root=root+1;}
    return (xx+yy-root+25)/50;
}
fn im_feat_scores(gray,w,y,columns,row,threshold) {
    let start=14-2;let end=w-14+2;
    let next=gray+(y+2)*w;let old=gray+(y-3)*w;
    let x=start;
    while x<end {
        let p=columns+x*8;
        let v=load64(p)+im_feat_tensor(next+x,w);
        if y==14 {
            let at=next+x-w;let k=0;
            while k<4 {v=v+im_feat_tensor(at,w);at=at-w;k=k+1;}
        }else {v=v-im_feat_tensor(old+x,w);}
        store64(p,v);x=x+1;
    }
    let sum=0;x=start;
    while x<start+4 {sum=sum+load64(columns+x*8);x=x+1;}
    while x<end {
        sum=sum+load64(columns+x*8);
        bytes_store32(row+(x-2)*4,im_feat_score(sum,threshold));
        sum=sum-load64(columns+(x-4)*8);x=x+1;
    }
    return 0;
}
// Equal neighboring scores favor the earlier pixel in raster order.
// A 2x2 block can contribute at most one peak. Store linked buckets of
// 32-bit pixel offsets so ranking all peaks takes linear time and space.
fn im_feat_peaks(w,y,above,row,below,min_score,buckets,nodes,count) {
    let x=14;
    while x<w-14 {
        let j=x*4;let s=bytes_load32(row+j);
        if s>=min_score && s>bytes_load32(row+j-4) && s>=bytes_load32(row+j+4)
            && s>bytes_load32(above+j-4) && s>bytes_load32(above+j) && s>bytes_load32(above+j+4)
            && s>=bytes_load32(below+j-4) && s>=bytes_load32(below+j) && s>=bytes_load32(below+j+4) {
            count=count+1;
            let bucket=buckets+s*8;let tail=bytes_load32(bucket+4);
            if tail {bytes_store32(nodes+tail*8+4,count);}else {bytes_store32(bucket,count);}
            bytes_store32(bucket+4,count);bytes_store32(nodes+count*8,y*w+x);
        }
        x=x+1;
    }
    return count;
}
fn im_feat_mask(mask,w,h,x,y,d) {
    let dy=1-d;
    if dy < -y {dy=-y;}
    while dy<d && y+dy<h {
        let span=im_feat_root(d*d-1-dy*dy);
        let lo=x-span;let hi=x+span;
        if lo<0 {lo=0;}if hi>=w {hi=w-1;}
        bytes_fill(mask+(y+dy)*w+lo,1,hi-lo+1);dy=dy+1;
    }
    return 0;
}
fn im_feat_corners(out,w,h,gray,mask,work,limit,min_score,distance) {
    let columns=work;let above=columns+8*w;let row=above+4*w;let below=row+4*w;
    let buckets=below+4*w;let nodes=buckets+65026*8;
    let count=0;let y=14;
    while y<h-14 {
        im_feat_scores(gray,w,y,columns,below,min_score*25-12);
        if y>14 {count=im_feat_peaks(w,y-1,above,row,below,min_score,buckets,nodes,count);}
        let swap=above;above=row;row=below;below=swap;y=y+1;
    }
    bytes_fill(below,0,w*4);
    count=im_feat_peaks(w,y-1,above,row,below,min_score,buckets,nodes,count);
    if !count {return 0;}
    bytes_fill(mask,0,w*h);
    let s=65025;let n=0;
    while s>=min_score && n<limit {
        let k=bytes_load32(buckets+s*8);
        while k && n<limit {
            let node=nodes+k*8;let offset=bytes_load32(node);
            if !load8(mask+offset) {
                let x=offset%w;let py=offset/w;let p=out+16+n*72;
                store64(p,x);store64(p+8,py);store64(p+16,s);n=n+1;
                if distance>2 {im_feat_mask(mask,w,h,x,py,distance);}
            }
            k=bytes_load32(node+4);
        }
        s=s-1;
    }
    store64(out+8,n);return n;
}

// Deterministic BRIEF pairs in a radius-12 disk. Reject near-coincident
// pairs. Generate the same table once per extraction, without global state.
fn im_feat_pattern(table) {
    let seed=12723;let n=0;
    while n<512 {
        seed=(seed*1664525+1013904223)&4294967295;let x=(seed>>8)%25;
        seed=(seed*1664525+1013904223)&4294967295;let y=(seed>>8)%25;
        if (x-12)*(x-12)+(y-12)*(y-12)<=144 {
            let ok=1;
            if n&1 {
                let dx=x-load8(table+n*2-2);let dy=y-load8(table+n*2-1);
                ok=dx*dx+dy*dy>=9;
            }
            if ok {store8(table+n*2,x);store8(table+n*2+1,y);n=n+1;}
        }
    }
    return 0;
}
fn im_feat_sample(p,w,offset,co,si) {
    let x=load8(offset)-12;let y=load8(offset+1)-12;
    let u=im_feat_round(co*x-si*y,128);let v=im_feat_round(si*x+co*y,128);
    let q=p+(v>>8)*w+(u>>8);let fx=u&255;let fy=v&255;
    let top=(256-fx)*load8(q)+fx*load8(q+1);
    let bottom=(256-fx)*load8(q+w)+fx*load8(q+w+1);
    return (256-fy)*top+fy*bottom;
}
fn im_feat_describe(out,w,gray,table) {
    im_feat_pattern(table);
    let i=0;
    while i<image_feature_count(out) {
        let rec=out+16+72*i;let p=gray+load64(rec+8)*w+load64(rec);
        // The intensity centroid selects a local coordinate frame.
        let mx=0;let my=0;let y=-12;
        while y<=12 {
            let span=im_feat_root(144-y*y);let x=-span;
            while x<=span {
                let l=load8(p+y*w+x);mx=mx+x*l;my=my+y*l;x=x+1;
            }
            y=y+1;
        }
        let length=im_feat_root((mx*mx+my*my)<<16);let co=32768;let si=0;
        if length {co=im_feat_round(mx*8388608,length);si=im_feat_round(my*8388608,length);}
        store64(rec+24,co);store64(rec+32,si);
        let k=0;
        while k<4 {
            let bits=0;let j=0;
            while j<64 {
                let offset=table+k*256+j*4;
                let a=im_feat_sample(p,w,offset,co,si);let b=im_feat_sample(p,w,offset+2,co,si);
                if a<b {bits=bits|(1<<j);}j=j+1;
            }
            store64(rec+40+k*8,bits);k=k+1;
        }
        i=i+1;
    }
    return out;
}
fn im_feat_extract(c,i,limit,min_score,distance,xy) {
    let w=image_width(i);let h=image_height(i);let pixels=w*h;
    let size=16+limit*72;let out=alloc(size);
    if out<=0 {return im_fail(c,"Cannot allocate feature set");}
    store64(out,size);
    if xy {
        let k=0;
        while k<limit {
            let x=load64(xy+16*k);let y=load64(xy+16*k+8);
            if x<14 || x>=w-14 || y<14 || y>=h-14 {
                image_features_free(out);return im_fail(c,"Feature center lacks a 14-pixel border");
            }
            store64(out+16+k*72,x);store64(out+24+k*72,y);k=k+1;
        }
        store64(out+8,limit);
    }
    if w<29 || h<29 || !limit {return out;}
    // One byte per raw and smoothed pixel, a 1024-byte pattern, and for
    // detection three score rows, tensor columns, buckets and peak records.
    let bytes=2*pixels+1024;
    if !xy {bytes=bytes+20*w+65026*8+(pixels/4+1)*8;}
    let buf=alloc(bytes);
    if buf<=0 {image_features_free(out);return im_fail(c,"Cannot allocate feature workspace");}
    let gray=buf+pixels;let table=gray+pixels;
    im_feat_gray(i,buf,gray);
    if !xy {im_feat_corners(out,w,h,gray,buf,table+1024,limit,min_score,distance);}
    if image_feature_count(out) {im_feat_describe(out,w,gray,table);}
    syscall(11,buf,bytes,0,0,0,0);return out;
}
fn image_detect_features(c,i,limit,min_score,min_distance) {
    if c<=0 {return 0;}im_ok(c);
    if !im_image_valid(i) || limit<1 || limit>2048 || min_score<1 || min_score>65025 || min_distance<1 || min_distance>4096 {
        return im_fail(c,"Invalid feature detection arguments");
    }
    return im_feat_extract(c,i,limit,min_score,min_distance,0);
}
fn image_describe_features(c,i,xy,count) {
    if c<=0 {return 0;}im_ok(c);
    if !im_image_valid(i) || count<0 || count>2048 || (count && xy<=0) {
        return im_fail(c,"Invalid feature point array");
    }
    return im_feat_extract(c,i,count,0,0,xy);
}
