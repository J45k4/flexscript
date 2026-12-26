global IMAGE_ERODE=0;
global IMAGE_DILATE=1;
global IMAGE_OPEN=2;
global IMAGE_CLOSE=3;

// Three independent byte comparisons in 16-bit lanes. With bit 8 set
// before subtraction it survives in exactly those lanes where a >= b.
fn im_filter_lane_min(a,b) {
    let ge=((a|0x010001000100)-b)&0x010001000100;
    return a^((a^b)&(ge-(ge>>8)));
}
fn im_filter_lane_max(a,b) {
    let ge=((a|0x010001000100)-b)&0x010001000100;
    return b^((a^b)&(ge-(ge>>8)));
}
fn im_filter_lane_median(a,b,c) {
    let low=im_filter_lane_min(a,b);
    return im_filter_lane_max(low,im_filter_lane_min(a+b-low,c));
}

// For a 3x3 neighbourhood sort only the incoming column. Once all three
// columns are sorted, the median is the middle of the largest column low,
// the median column middle and the smallest column high. The other six
// samples each have at least five samples above or below them (ties OK).
fn im_filter_rank3(c,i,mode) {
    let out=im_filter_output(c,i);if !out {return 0;}
    let src=image_pixels(i);let dst=image_pixels(out);
    let w=image_width(i);let h=image_height(i);let y=0;
    while y<h {
        let north=4*w*(y>0);let south=4*w*(y<h-1);
        let left_lo=0;let left_mid=0;let left_hi=0;
        let mid_lo=0;let mid_mid=0;let mid_hi=0;
        let x=-1;
        while x<w {
            let at=x*4;
            let p=src+at+4*(x<w-1);
            let a=im_filter_rgb16(p-north);
            let b=im_filter_rgb16(p);
            let d=im_filter_rgb16(p+south);
            let pair=im_filter_lane_min(a,b);
            let lo=im_filter_lane_min(pair,d);
            let hi=im_filter_lane_max(a+b-pair,d);
            let mid=a+b+d-lo-hi;
            if x<0 {
                mid_lo=lo;mid_mid=mid;mid_hi=hi;
            }else {
                let v=0;
                if mode==0 {v=im_filter_lane_min(im_filter_lane_min(left_lo,mid_lo),lo);}
                else if mode==1 {v=im_filter_lane_max(im_filter_lane_max(left_hi,mid_hi),hi);}
                else {
                    let largest_lo=im_filter_lane_max(im_filter_lane_max(left_lo,mid_lo),lo);
                    let middle=im_filter_lane_median(left_mid,mid_mid,mid);
                    let smallest_hi=im_filter_lane_min(im_filter_lane_min(left_hi,mid_hi),hi);
                    v=im_filter_lane_median(largest_lo,middle,smallest_hi);
                }
                store8(dst+at,v);store8(dst+at+1,v>>16);store8(dst+at+2,v>>32);
                store8(dst+at+3,load8(src+at+3));
            }
            left_lo=mid_lo;left_mid=mid_mid;left_hi=mid_hi;
            mid_lo=lo;mid_mid=mid;mid_hi=hi;
            x=x+1;
        }
        src=src+4*w;dst=dst+4*w;y=y+1;
    }
    return out;
}

// Sliding maximum of each channel. Complement bytes for a minimum. The
// monotone queue packs (index,value), with at most 2*r+1 <= 127 entries.
// Clamping repeats edge samples, which never changes an extremum.
fn im_filter_extrema(src,dst,lines,length,pitch,step,r,dilate,queue) {
    if length==1 {bytes_copy(dst,src,lines*4);return 0;}
    let invert=(1-dilate)*255;
    let line=0;
    while line<lines {
        let channel=0;
        while channel<3 {
            let head=0;let tail=0;let next=0;let x=0;
            while x<length {
                if head<tail && (load64(queue+8*(head&127))>>8)<x-r {head=head+1;}
                while next<length && next<=x+r {
                    let value=load8(src+step*next+channel)^invert;
                    while head<tail && (load64(queue+8*((tail-1)&127))&255)<=value {
                        tail=tail-1;
                    }
                    store64(queue+8*(tail&127),(next<<8)|value);
                    tail=tail+1;next=next+1;
                }
                let best=load64(queue+8*(head&127))&255;
                store8(dst+step*x+channel,best^invert);
                if !channel {store8(dst+step*x+3,load8(src+step*x+3));}
                x=x+1;
            }
            channel=channel+1;
        }
        src=src+pitch;dst=dst+pitch;line=line+1;
    }
    return 0;
}
fn image_morphology(c,i,op,radius) {
    if !im_filter_begin(c,i) {return 0;}
    if op<0 || op>3 || radius<0 || radius>63 {
        return im_fail(c,"Invalid morphology operation or radius");
    }
    if !radius {return image_clone(c,i);}
    if radius==1 {
        let first=im_filter_rank3(c,i,op&1);
        if !first || op<2 {return first;}
        let result=im_filter_rank3(c,first,1-(op&1));
        image_free(first);
        return result;
    }
    let w=image_width(i);let h=image_height(i);
    let temp=im_filter_alloc(c,1024+w*h*4);if !temp {return 0;}
    let out=im_filter_output(c,i);
    if out {
        let src=image_pixels(i);let dst=image_pixels(out);
        let dilate=op&1;let passes=1+(op>>1);
        while passes {
            im_filter_extrema(src,temp+1024,h,w,w*4,4,radius,dilate,temp);
            im_filter_extrema(temp+1024,dst,w,h,4,w*4,radius,dilate,temp);
            src=dst;dilate=1-dilate;passes=passes-1;
        }
    }
    im_filter_release(temp,1024+w*h*4);
    return out;
}

// One byte per fine bin and per 16-value group is sufficient even with
// repeated boundary samples (the largest window has 225 samples).
fn im_filter_median_column(rows,side,offset,bins,delta) {
    let j=0;
    while j<side {
        let value=load8(load64(rows+8*j)+offset);
        let group=bins+256+(value>>4);
        store8(bins+value,load8(bins+value)+delta);
        store8(group,load8(group)+delta);
        j=j+1;
    }
    return 0;
}
fn im_filter_median_value(bins,rank) {
    let group=0;
    while load8(bins+256+group)<=rank {
        rank=rank-load8(bins+256+group);group=group+1;
    }
    let value=group*16;
    while load8(bins+value)<=rank {
        rank=rank-load8(bins+value);value=value+1;
    }
    return value;
}
fn image_median(c,i,radius) {
    if !im_filter_begin(c,i) {return 0;}
    if radius<0 || radius>7 {return im_fail(c,"Median radius must be 0 to 7");}
    if !radius {return image_clone(c,i);}
    if radius==1 {return im_filter_rank3(c,i,-1);}
    let side=2*radius+1;let rank=side*side/2;
    let bins=im_filter_alloc(c,272+8*side);if !bins {return 0;}
    let out=im_filter_output(c,i);
    if !out {im_filter_release(bins,272+8*side);return 0;}
    let rows=bins+272;let src=image_pixels(i);let dst=image_pixels(out);
    let w=image_width(i);let h=image_height(i);
    let length=w;let lines=h;let step=4;let pitch=w*4;
    // Keep sliding along a tall, narrow image instead of rebuilding each
    // histogram for just a handful of pixels.
    if w<side && h>w {length=h;lines=w;step=w*4;pitch=4;}
    let y=0;
    while y<lines {
        let j=0;
        while j<side {
            store64(rows+8*j,src+pitch*im_filter_clamp(y+j-radius,lines));
            j=j+1;
        }
        let channel=0;
        while channel<3 {
            bytes_fill(bins,0,272);
            im_filter_median_column(rows,side,channel,bins,radius+1);
            j=1;
            while j<=radius {
                let offset=step*im_filter_clamp(j,length)+channel;
                im_filter_median_column(rows,side,offset,bins,1);
                j=j+1;
            }
            let x=0;
            while x<length {
                if x {
                    let drop=step*im_filter_clamp(x-radius-1,length)+channel;
                    let add=step*im_filter_clamp(x+radius,length)+channel;
                    im_filter_median_column(rows,side,drop,bins,-1);
                    im_filter_median_column(rows,side,add,bins,1);
                }
                let at=pitch*y+step*x;
                store8(dst+at+channel,im_filter_median_value(bins,rank));
                if !channel {store8(dst+at+3,load8(src+at+3));}
                x=x+1;
            }
            channel=channel+1;
        }
        y=y+1;
    }
    im_filter_release(bins,272+8*side);
    return out;
}
