import "core.flex";

global COMP_REC709=0;
global COMP_ACESCG=1;
global COMP_TONE_FILMIC=0;
global COMP_TONE_REINHARD=1;
global COMP_TONE_CLIP=2;

fn comp_exposure(w,h,src,dst,gain) {
    if !comp__size(w,h) || src<=0 || dst<=0 || gain<0 {return 0;}
    // A gain of 2^28 already saturates the smallest nonzero Q12 input.
    if gain>268435456 {gain=268435456;}
    let i=0;
    while i<w*h*8 {
        store64(dst+i,comp__scale(load64(src+i),gain));
        i=i+8;
    }
    return 1;
}

// Signed Q12 offsets in the three 16-bit lanes. Contrast about a linear
// pivot and saturation operate before the only clamp, preserving highlights.
fn comp_grade(w,h,src,dst,slope,offset,saturation,contrast,pivot) {
    if !comp__size(w,h) || src<=0 || dst<=0 || pivot<0 || pivot>65535 ||
       saturation<0 || saturation>65535 || contrast<0 || contrast>65535 {return 0;}
    let i=0;
    while i<w*h*8 {
        let c=load64(src+i);
        let r=((comp_r(c)*comp_r(slope)+2048)>>12)+comp__signed16(offset);
        let g=((comp_g(c)*comp_g(slope)+2048)>>12)+comp__signed16(offset>>16);
        let b=((comp_b(c)*comp_b(slope)+2048)>>12)+comp__signed16(offset>>32);
        let y=comp__luma(r,g,b);
        let base=((y-pivot)*contrast+(pivot<<12))<<12;
        let s=saturation*contrast;
        store64(dst+i,comp_pack((base+(r-y)*s+8388608)>>24,
                                (base+(g-y)*s+8388608)>>24,
                                (base+(b-y)*s+8388608)>>24));
        i=i+8;
    }
    return 1;
}

// Linear Rec.709 D65 <-> ACEScg AP1 D60, Bradford white adaptation. The
// coefficients are Q20 and each row sums to one. Unsigned output clips gamut.
fn comp_colorspace(w,h,src,dst,from,to) {
    if !comp__size(w,h) || src<=0 || dst<=0 || from<0 || from>1 || to<0 || to>1 {return 0;}
    if from==to {bytes_copy(dst,src,w*h*8);return 1;}
    let i=0;
    while i<w*h*8 {
        let c=load64(src+i);
        let r=comp_r(c);let g=comp_g(c);let b=comp_b(c);
        if to==COMP_ACESCG {
            c=comp_pack((642879*r+356016*g+49681*b+524288)>>20,
                        (73603*r+960867*g+14106*b+524288)>>20,
                        (21617*r+114892*g+912067*b+524288)>>20);
        }else {
            c=comp_pack((1787875*r-651996*g-87303*b+524288)>>20,
                        (-136583*r+1196220*g-11061*b+524288)>>20,
                        (-25169*r-135234*g+1208979*b+524288)>>20);
        }
        store64(dst+i,c);i=i+8;
    }
    return 1;
}

// Q30 linear display light. Apply gain before mapping, with headroom beyond
// packed Q12. The filmic curve is the Narkowicz rational approximation.
fn comp__tone(c,gain,curve) {
    let x=c*gain;
    if curve==COMP_TONE_REINHARD {
        // 1 - 1/(x+1) avoids shifting a very large highlight left.
        let denom=x+16777216;
        return 1073741824-((1<<54)+(denom>>1))/denom;
    }
    if curve==COMP_TONE_CLIP {return comp__clamp(x,0,16777216)<<6;}
    if x>=134217728 {return 1073741824;}
    // For x below 8.0 the two Q48 polynomials fit in signed words. Scale
    // the denominator before division to preserve precision at the toe.
    let a=x*(251*x+3*16777216);
    let b=x*(243*x+59*16777216)+14*16777216*16777216;
    if a>=b {return 1073741824;}
    let denom=(b+(1<<29))>>30;
    return (a+(denom>>1))/denom;
}

fn comp_tonemap(w,h,src,dst,gain,curve) {
    if !comp__size(w,h) || src<=0 || dst<=0 || gain<0 || curve<0 || curve>2 {return 0;}
    // Beyond 2^46 more gain cannot change a Q12 or 8-bit output.
    if gain>(1<<46) {gain=1<<46;}
    let i=0;
    while i<w*h*8 {
        let c=load64(src+i);
        store64(dst+i,comp_pack((comp__tone(comp_r(c),gain,curve)+131072)>>18,
                                (comp__tone(comp_g(c),gain,curve)+131072)>>18,
                                (comp__tone(comp_b(c),gain,curve)+131072)>>18));
        i=i+8;
    }
    return 1;
}

// Linear light at the sRGB code boundary (k+0.5)/255. For the nonlinear
// segment compute u^2.4 = u^2 * fifth_root(u^2) in Q30 once per boundary.
fn comp__srgb_code(twice) {
    if twice<21 {return (twice*100*1073741824+658919)/(510*1292);}
    let u=((100*twice+2805)<<30)/53805;
    let square=(u*u)>>30;
    let root=0;let step=1<<29;
    while step {
        let x=root+step;let xx=(x*x)>>30;
        if ((((xx*xx)>>30)*x)>>30)<=square {root=x;}
        step=step>>1;
    }
    return (square*root+(1<<29))>>30;
}
fn comp__srgb_boundary(k) {return comp__srgb_code(2*k+1);}
fn comp_srgb8_linear(k) {
    if k<0 || k>255 {return -1;}
    return (comp__srgb_code(2*k)+131072)>>18;
}

// Reuse a caller-owned 65536-byte table across frames at fixed exposure.
fn comp_display_lut(table,gain,curve) {
    if table<=0 || gain<0 || curve<0 || curve>2 {return 0;}
    // Beyond 2^46 more gain cannot change a Q12 or 8-bit output.
    if gain>(1<<46) {gain=1<<46;}
    let k=0;let start=0;
    while k<255 && start<65536 {
        let target=comp__srgb_boundary(k);
        let lo=start;let hi=65536;
        while lo<hi {
            let mid=(lo+hi)>>1;
            if comp__tone(mid,gain,curve)<target {lo=mid+1;}else {hi=mid;}
        }
        bytes_fill(table+start,k,lo-start);
        start=lo;k=k+1;
    }
    bytes_fill(table+start,255,65536-start);
    return 1;
}

fn comp_display_map(w,h,beauty,rgba,table) {
    if !comp__size(w,h) || beauty<=0 || rgba<=0 || table<=0 {return 0;}
    let i=0;
    while i<w*h {
        let c=load64(beauty+i*8);
        bytes_store32(rgba+i*4,load8(table+(c&65535))|
                    (load8(table+((c>>16)&65535))<<8)|
                    (load8(table+((c>>32)&65535))<<16)|0xff000000);
        i=i+1;
    }
    return 1;
}

fn comp_display_curve(w,h,beauty,rgba,exposure,curve) {
    if !comp__size(w,h) || beauty<=0 || rgba<=0 {return 0;}
    let table=alloc(65536);
    if table<=0 {return 0;}
    let ok=comp_display_lut(table,exposure,curve) && comp_display_map(w,h,beauty,rgba,table);
    comp__release(table,65536);
    return ok;
}

fn comp_display(w,h,beauty,rgba,exposure) {
    return comp_display_curve(w,h,beauty,rgba,exposure,COMP_TONE_FILMIC);
}

// A display LUT may already include both tone mapping and the transfer
// function. Quantize its encoded Q12 result once, without another curve.
fn comp_display_encoded(w,h,src,rgba) {
    if !comp__size(w,h) || src<=0 || rgba<=0 {return 0;}
    let i=0;
    while i<w*h {
        let c=load64(src+i*8);
        let r=(comp__mask(comp_r(c))*255+2048)>>12;
        let g=(comp__mask(comp_g(c))*255+2048)>>12;
        let b=(comp__mask(comp_b(c))*255+2048)>>12;
        bytes_store32(rgba+i*4,r|(g<<8)|(b<<16)|0xff000000);
        i=i+1;
    }
    return 1;
}
