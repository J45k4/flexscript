// Stable binned surface-area split for instance boxes. A single scratch
// buffer is reused down both sides of the tree. Each of the 16 slots owns
// a count, three minima and maxima, and a running prefix cost.
import "world.flex";
fn sc_join_box(slot,box,count) {
    if !load64(slot) {sc_words(slot+8,box,48);}
    else {
        let k=0;
        while k<24 {
            let lo=load64(box+k);let hi=load64(box+24+k);
            if lo<load64(slot+8+k) {store64(slot+8+k,lo);}
            if hi>load64(slot+32+k) {store64(slot+32+k,hi);}
            k=k+8;
        }
    }
    store64(slot,load64(slot)+count);return 1;
}
fn sc_half_area(slot,shift) {
    let a=(load64(slot+32)-load64(slot+8))>>shift;
    let b=(load64(slot+40)-load64(slot+16))>>shift;
    let c=(load64(slot+48)-load64(slot+24))>>shift;
    return a*b+b*c+a*c;
}
fn sc_midpoint(obj,axis) {
    let low=load64(obj+160+axis);return low+(load64(obj+184+axis)-low)/2;
}
fn sc_split(ids,tmp,n,span,bins) {
    let shift=0;
    // Leave room for the instance count multiplier, even at 2^20 leaves.
    while span>262143 {span=span>>1;shift=shift+1;}
    let best=0x7fffffffffffffff;let selected=0;let left=0;let axis=0;
    let start=0;let width=0;let cut=0;let joined=bins+1024;
    while axis<24 {
        let low=sc_midpoint(load64(ids),axis);let high=low;let i=1;
        while i<n {
            let v=sc_midpoint(load64(ids+8*i),axis);
            if v<low {low=v;}if v>high {high=v;}i=i+1;
        }
        if high>low {
            let range=high-low+1;i=0;
            while i<16 {store64(bins+i*64,0);i=i+1;}
            i=0;
            while i<n {
                let item=load64(ids+8*i);
                let bin=(sc_midpoint(item,axis)-low)*16/range;
                sc_join_box(bins+bin*64,item+160,1);i=i+1;
            }
            store64(joined,0);i=0;
            while i<15 {
                let b=bins+i*64;
                if load64(b) {sc_join_box(joined,b+8,load64(b));}
                store64(b+56,load64(joined)*sc_half_area(joined,shift));i=i+1;
            }
            store64(joined,0);
            while i>0 {
                let b=bins+i*64;
                if load64(b) {
                    sc_join_box(joined,b+8,load64(b));let m=n-load64(joined);
                    let cost=load64(b-8)+load64(joined)*sc_half_area(joined,shift);
                    if m && (cost<best || (cost==best && sc_abs(2*m-n)<sc_abs(2*left-n))) {
                        best=cost;selected=axis;left=m;start=low;width=range;cut=i;
                    }
                }
                i=i-1;
            }
        }
        axis=axis+8;
    }
    if !left {return 0;}
    let l=0;let r=left;let i=0;
    while i<n {
        let obj=load64(ids+8*i);
        if (sc_midpoint(obj,selected)-start)*16<cut*width {
            store64(tmp+8*l,obj);l=l+1;
        }else {store64(tmp+8*r,obj);r=r+1;}
        i=i+1;
    }
    sc_words(ids,tmp,n*8);return left;
}
