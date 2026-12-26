// Integer routines shared by the CPU and RDNA. The lookup table is
// built in place. The caller supplies 96 additional scratch bytes for Otsu.
fn im_filter_equal_lut(bins,n) {
    let first=0;
    while first<255 && !load64(bins+first*8) {first=first+1;}
    let remaining=n-load64(bins+first*8);
    if !remaining {
        store64(bins+first*8,first);return 0;
    }
    // Reuse the histogram as a CDF lookup table, with CDF_min removed.
    store64(bins+first*8,0);
    let count=0;let j=first+1;
    while j<256 {
        count=count+load64(bins+j*8);
        store64(bins+j*8,(255*count+remaining/2)/remaining);
        j=j+1;
    }
    return 1;
}

// Shift RGB equally while in gamut. If that clips, scale all differences
// from the darkest (or brightest) component by the same factor. Using the
// unrounded luma in the scale gives the target luma even after rounding.
fn im_filter_set_luma(dst,src,old,target) {
    let red=load8(src);let green=load8(src+1);let blue=load8(src+2);
    let delta=target-old;
    if red+delta<0 || green+delta<0 || blue+delta<0 {
        let low=red;
        if green<low {low=green;}
        if blue<low {low=blue;}
        let den=77*red+150*green+29*blue-256*low;
        let num=256*target;
        store8(dst,((red-low)*num+den/2)/den);
        store8(dst+1,((green-low)*num+den/2)/den);
        store8(dst+2,((blue-low)*num+den/2)/den);
    }else if red+delta>255 || green+delta>255 || blue+delta>255 {
        let high=red;
        if green>high {high=green;}
        if blue>high {high=blue;}
        let den=256*high-77*red-150*green-29*blue;
        let num=256*(255-target);
        store8(dst,255-((high-red)*num+den/2)/den);
        store8(dst+1,255-((high-green)*num+den/2)/den);
        store8(dst+2,255-((high-blue)*num+den/2)/den);
    }else {
        store8(dst,red+delta);store8(dst+1,green+delta);store8(dst+2,blue+delta);
    }
    store8(dst+3,load8(src+3));
    return 0;
}
// Otsu maximises d^2 / (left*right), d = left*sum - n*left_sum.
// The exact cross-products can reach 162 bits at 40 MP. Each factor fits
// in two base-2^30 digits. Multiply into six digits so even very close
// scores compare exactly, without overflow or floating-point tie drift.
fn im_filter_otsu_product(p,d,den) {
    store64(p,1);store64(p+8,0);store64(p+16,0);
    store64(p+24,0);store64(p+32,0);store64(p+40,0);
    let k=0;
    while k<3 {
        let factor=d;if k==2 {factor=den;}
        let low=factor&1073741823;let high=factor>>30;
        let previous=0;let carry=0;let j=0;
        while j<48 {
            let digit=load64(p+j);
            let value=digit*low+previous*high+carry;
            store64(p+j,value&1073741823);
            carry=value>>30;previous=digit;j=j+8;
        }
        k=k+1;
    }
    return 0;
}
fn im_filter_otsu_better(scratch,d,den,best,best_den) {
    im_filter_otsu_product(scratch,d,best_den);
    im_filter_otsu_product(scratch+48,best,den);
    let j=40;
    while j>=0 {
        let a=load64(scratch+j);let b=load64(scratch+48+j);
        if a!=b {return a>b;}
        j=j-8;
    }
    return 0;
}
fn im_filter_otsu(bins,n,scratch) {
    let j=0;let sum=0;
    while j<256 {sum=sum+j*load64(bins+j*8);j=j+1;}
    let left=0;let left_sum=0;let best=0;let best_den=1;
    // A flat image has no valid two-class split. Use mid-grey in that case.
    let level=128;
    j=0;
    while j<255 {
        let count=load64(bins+j*8);
        left=left+count;left_sum=left_sum+j*count;
        if count && left<n {
            let d=left*sum-n*left_sum;let den=left*(n-left);
            if im_filter_otsu_better(scratch,d,den,best,best_den) {
                best=d;best_den=den;level=j+1;
            }
        }
        j=j+1;
    }
    return level;
}
