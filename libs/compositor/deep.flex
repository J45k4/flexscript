// Sorted deep point samples. Pixel p spans [offsets[p],offsets[p+1]).
// RGB is premultiplied by sample opacity. Empty pixels have no sample.
import "exr.flex";

fn comp__deep_check(w,h,offsets,count,alpha,depth,ids) {
    if !comp__size(w,h) || offsets<=0 || count<0 || count>268435456 ||
       (count && (alpha<=0 || depth<=0)) || ids<0 || load64(offsets)!=0 ||
       load64(offsets+w*h*8)!=count {return 0;}
    let largest=0;let start=0;let p=0;
    while p<w*h {
        let end=load64(offsets+(p+1)*8);
        if end<start || end>count || end-start>65536 {return 0;}
        if end-start>largest {largest=end-start;}
        let last=0;
        while start<end {
            let z=load64(depth+start*8);let a=load64(alpha+start*8);
            if z<=0 || z<last || a<0 || a>4096 {return 0;}
            if ids {
                let id=load64(ids+start*8);
                if id<0 {return 0;}
            }
            last=z;start=start+1;
        }
        p=p+1;
    }
    return largest+1;
}

fn comp_deep_exr(path,w,h,offsets,count,rgb,alpha,depth,ids,space) {
    return comp__deep_export(path,w,h,offsets,count,rgb,alpha,depth,ids,space,COMP_EXR_R,0);
}
// Optional point radiance variant. Three 17-bit Q12 lanes can carry the
// sum of a direct and an indirect pass before averaging camera samples.
fn comp_deep_exr17(path,w,h,offsets,count,rgb,alpha,depth,ids,space) {
    return comp__deep_export(path,w,h,offsets,count,rgb,alpha,depth,ids,space,comp__point17,0);
}
fn comp__deep_export(path,w,h,offsets,count,rgb,alpha,depth,ids,space,first,origin) {
    if (count && rgb<=0) || !comp__deep_check(w,h,offsets,count,alpha,depth,ids) {return 0;}
    let e=comp_exr_create(w,h,space);
    if !e {return 0;}
    store64(e+104,origin);store64(e+80,offsets);store64(e+88,count);
    let wide=0;let i=0;
    while ids && i<count && !wide {wide=load64(ids+i*8)>0xffffffff;i=i+1;}
    let ok=comp__channel(e,"A",alpha,COMP_EXR_Q12) &&
           comp__channel(e,"B",rgb,first+2) &&
           comp__channel(e,"G",rgb,first+1) &&
           comp__channel(e,"R",rgb,first) &&
           comp__channel(e,"Z",depth,COMP_EXR_Q16) &&
           (!ids || comp__channel(e,"ObjectID",ids,comp__id_low)) &&
           (!wide || comp__channel(e,"ObjectIDHigh",ids,comp__id_high)) && comp_exr_write(e,path);
    comp_exr_free(e);
    return ok;
}

// Front-to-back transmittance in Q24 avoids cumulative Q12 rounding on
// transparent stacks. The RGB result remains premultiplied over clear black.
fn comp_deep_flatten(w,h,offsets,count,rgb,alpha,depth,dst,dst_a) {
    if (count && rgb<=0) || dst<=0 || dst_a<0 || dst==dst_a ||
       dst==offsets || dst==rgb || dst==alpha || dst==depth ||
       (dst_a && (dst_a==offsets || dst_a==rgb || dst_a==alpha || dst_a==depth)) ||
       !comp__deep_check(w,h,offsets,count,alpha,depth,0) {return 0;}
    let p=0;
    while p<w*h {
        let i=load64(offsets+p*8);let end=load64(offsets+p*8+8);
        let t=16777216;let r=0;let g=0;let b=0;
        while i<end && t {
            let c=load64(rgb+i*8);
            r=r+t*comp_r(c);g=g+t*comp_g(c);b=b+t*comp_b(c);
            t=(t*(4096-load64(alpha+i*8))+2048)>>12;
            i=i+1;
        }
        store64(dst+p*8,comp_pack((r+8388608)>>24,(g+8388608)>>24,(b+8388608)>>24));
        if dst_a {store64(dst_a+p*8,(16777216-t+2048)>>12);}
        p=p+1;
    }
    return 1;
}

// Aggregate repeated IDs before ranking. Zero IDs occlude without receiving
// coverage. The two most visible IDs feed comp_exr_objects directly.
fn comp_deep_mattes(w,h,offsets,count,alpha,depth,ids,id1,weight1,id2,weight2) {
    if ids<=0 || id1<=0 || weight1<=0 || id2<=0 || weight2<=0 ||
       id1==weight1 || id1==id2 || id1==weight2 || weight1==id2 || weight1==weight2 || id2==weight2 {return 0;}
    let checked=comp__deep_check(w,h,offsets,count,alpha,depth,ids);
    if !checked {return 0;}
    let cap=2;
    while cap<(checked-1)*2 {cap=cap*2;}
    let table=alloc(cap*24);
    if table<=0 {return 0;}
    let p=0;
    while p<w*h {
        let i=load64(offsets+p*8);let end=load64(offsets+p*8+8);
        let t=16777216;let first=0;let second=0;
        while i<end && t {
            let id=load64(ids+i*8);
            let remaining=(t*(4096-load64(alpha+i*8))+2048)>>12;
            if id && remaining<t {
                // Slots are valid for one pixel, avoiding a full clear for
                // every pixel when a single stack is exceptionally long.
                let k=comp__bucket(id,cap);
                let slot=table+k*24;
                while load64(slot+16)==p+1 && load64(slot)!=id {
                    k=(k+1)&(cap-1);slot=table+k*24;
                }
                if load64(slot+16)!=p+1 {
                    store64(slot,id);store64(slot+8,0);store64(slot+16,p+1);
                }
                let coverage=load64(slot+8)+t-remaining;store64(slot+8,coverage);
                if slot!=first {
                    if !first || coverage>load64(first+8) {second=first;first=slot;}
                    else if !second || coverage>load64(second+8) {second=slot;}
                }
            }
            t=remaining;i=i+1;
        }
        let a=0;let b=0;let x=0;let y=0;
        if first {a=(load64(first+8)+2048)>>12;if a {x=load64(first);}}
        if second {
            b=comp__clamp((load64(second+8)+2048)>>12,0,4096-a);
            if b {y=load64(second);}
        }
        store64(id1+p*8,x);store64(weight1+p*8,a);
        store64(id2+p*8,y);store64(weight2+p*8,b);
        p=p+1;
    }
    comp__release(table,cap*24);
    return 1;
}
