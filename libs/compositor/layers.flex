import "core.flex";

global COMP_OVER=0;
global COMP_ADD=1;
global COMP_MULTIPLY=2;
global COMP_SUBTRACT=3;
global COMP_DIFFERENCE=4;
global COMP_MASK_UNION=1;
global COMP_MASK_INTERSECT=2;
global COMP_MASK_SUBTRACT=3;

// Smoothstep for a continuous key. Equal bounds request a hard threshold.
fn comp__key(value,lo,hi) {
    if value<lo {return 0;}
    if value>=hi {return 4096;}
    let x=((value-lo)<<12)/(hi-lo);
    return (x*x*(12288-2*x)+8388608)>>24;
}

fn comp_id_mask(w,h,ids,dst,id) {
    if !comp__size(w,h) || ids<=0 || dst<=0 || id<0 {return 0;}
    let i=0;
    while i<w*h*8 {
        store64(dst+i,(load64(ids+i)==id)<<12);
        i=i+8;
    }
    return 1;
}

// Pick fractional coverage from one or two visibility-ranked ID planes.
fn comp_object_mask(w,h,ids,weights,ids2,weights2,dst,id) {
    if !comp__size(w,h) || ids<=0 || weights<=0 || ids2<0 || weights2<0 ||
       (!ids2)!=(!weights2) || dst<=0 || id<=0 {return 0;}
    let i=0;
    while i<w*h*8 {
        let coverage=0;
        if load64(ids+i)==id {coverage=load64(weights+i);}
        else if ids2 && load64(ids2+i)==id {coverage=load64(weights2+i);}
        store64(dst+i,comp__mask(coverage));i=i+8;
    }
    return 1;
}

// Independent fractional coverage, using the same overlap term for all
// three operations. With binary masks these reduce to OR, AND and A AND !B.
fn comp_mask_combine(w,h,left,right,dst,op) {
    if !comp__size(w,h) || left<=0 || right<=0 || dst<=0 || op<1 || op>3 {return 0;}
    let i=0;
    while i<w*h*8 {
        let a=comp__mask(load64(left+i));let b=comp__mask(load64(right+i));
        let overlap=(a*b+2048)>>12;let value=overlap;
        if op==COMP_MASK_UNION {value=a+b-overlap;}
        if op==COMP_MASK_SUBTRACT {value=a-overlap;}
        store64(dst+i,value);i=i+8;
    }
    return 1;
}

// Q16 distances. Sky is never in the depth selection.
fn comp_depth_mask(w,h,depth,dst,near,far,feather) {
    if !comp__size(w,h) || depth<=0 || dst<=0 || near<0 || far<near ||
       far>0xffffffffffff || feather<0 || feather>0xffffffffffff {return 0;}
    let i=0;
    while i<w*h*8 {
        let z=load64(depth+i);let t=0;
        if z>0 {
            if z<near {t=comp__key(z,near-feather,near);}
            else if z>far {t=4096-comp__key(z,far,far+feather);}
            else {t=4096;}
        }
        store64(dst+i,t);i=i+8;
    }
    return 1;
}

// Axis is a packed signed Q14 unit vector. Bounds are signed Q14 cosines.
fn comp_normal_mask(w,h,normals,dst,axis,lo,hi) {
    if !comp__size(w,h) || normals<=0 || dst<=0 || !(axis&0xffffffffffff) || lo< -16384 || hi>16384 || lo>hi {return 0;}
    let x=comp__signed16(axis);let y=comp__signed16(axis>>16);let z=comp__signed16(axis>>32);
    let i=0;
    while i<w*h*8 {
        let n=load64(normals+i);
        let dot=x*comp__signed16(n)+y*comp__signed16(n>>16)+z*comp__signed16(n>>32);
        let t=0;
        if n&0xffffffffffff {t=comp__key((dot+8192)>>14,lo,hi);}
        store64(dst+i,t);i=i+8;
    }
    return 1;
}

fn comp_luma_mask(w,h,src,dst,lo,hi) {
    if !comp__size(w,h) || src<=0 || dst<=0 || lo<0 || hi>65535 || lo>hi {return 0;}
    let i=0;
    while i<w*h*8 {
        let c=load64(src+i);
        store64(dst+i,comp__key(comp__luma(comp_r(c),comp_g(c),comp_b(c)),lo,hi));
        i=i+8;
    }
    return 1;
}

fn comp_invert_mask(w,h,mask,dst) {
    if !comp__size(w,h) || mask<=0 || dst<=0 {return 0;}
    let i=0;
    while i<w*h*8 {
        store64(dst+i,4096-comp__mask(load64(mask+i)));i=i+8;
    }
    return 1;
}

fn comp__blend(a,b,t,mode) {
    if mode==COMP_ADD {return a+((b*t+2048)>>12);}
    if mode==COMP_SUBTRACT {return a-((b*t+2048)>>12);}
    if mode==COMP_MULTIPLY {b=(a*b+2048)>>12;}
    if mode==COMP_DIFFERENCE {b=comp__abs(a-b);}
    return (a*(4096-t)+b*t+2048)>>12;
}

// Straight RGB layers, optional Q12 mask and uniform opacity. Blend the
// unbounded result before packing, so small weights retain bright detail.
fn comp_mix(w,h,back,front,mask,dst,opacity,mode) {
    if !comp__size(w,h) || back<=0 || front<=0 || mask<0 || dst<=0 ||
       opacity<0 || opacity>4096 || mode<0 || mode>4 {return 0;}
    let i=0;
    while i<w*h*8 {
        let a=load64(back+i);let b=load64(front+i);let t=opacity;
        if mask {t=(t*comp__mask(load64(mask+i))+2048)>>12;}
        let c=0;
        if mode==COMP_OVER {c=comp__mix(a,b,t);}
        else {
            c=comp_pack(comp__blend(comp_r(a),comp_r(b),t,mode),
                        comp__blend(comp_g(a),comp_g(b),t,mode),
                        comp__blend(comp_b(a),comp_b(b),t,mode));
        }
        store64(dst+i,c);i=i+8;
    }
    return 1;
}

// Porter-Duff source-over for premultiplied RGB and separate Q12 alpha.
// An omitted background alpha means opaque. Output alpha is optional.
fn comp_over(w,h,back,back_a,front,front_a,dst,dst_a) {
    if !comp__size(w,h) || back<=0 || back_a<0 || front<=0 || front_a<=0 ||
       dst<=0 || dst_a<0 || dst==dst_a {return 0;}
    let i=0;
    while i<w*h*8 {
        let a=load64(back+i);let b=load64(front+i);
        let t=4096-comp__mask(load64(front_a+i));
        let alpha=4096;
        if back_a {alpha=4096-t+((t*comp__mask(load64(back_a+i))+2048)>>12);}
        store64(dst+i,comp_pack(comp_r(b)+((comp_r(a)*t+2048)>>12),
                                comp_g(b)+((comp_g(a)*t+2048)>>12),
                                comp_b(b)+((comp_b(a)*t+2048)>>12)));
        if dst_a {store64(dst_a+i,alpha);}
        i=i+8;
    }
    return 1;
}

// Opaque Z merge. Zero is infinitely far, ties preserve the first input.
fn comp_z_merge(w,h,a,az,b,bz,dst,out_z) {
    if !comp__size(w,h) || a<=0 || az<=0 || b<=0 || bz<=0 || dst<=0 || out_z<0 || dst==out_z {return 0;}
    let i=0;
    while i<w*h*8 {
        let z=load64(az+i);let other=load64(bz+i);let c=load64(a+i);
        if other && (!z || other<z) {z=other;c=load64(b+i);}
        store64(dst+i,c);
        if out_z {store64(out_z+i,z);}
        i=i+8;
    }
    return 1;
}
