import "core.flex";

// A running box filter, renormalized at clipped edges. Each input enters
// and leaves the window at most once, independent of the requested radius.
fn comp__box(src,dst,length,lines,step,line_step,radius) {
    let line=0;
    while line<lines {
        let start=0;let end=0;
        let r=0;let g=0;let b=0;
        let x=0;
        while x<length {
            while end<length && end<=x+radius {
                let c=load64(src+end*step);
                r=r+comp_r(c);g=g+comp_g(c);b=b+comp_b(c);end=end+1;
            }
            if start<x-radius {
                let c=load64(src+start*step);
                r=r-comp_r(c);g=g-comp_g(c);b=b-comp_b(c);start=start+1;
            }
            let n=end-start;let half=n>>1;
            store64(dst+x*step,((r+half)/n)|(((g+half)/n)<<16)|(((b+half)/n)<<32));
            x=x+1;
        }
        src=src+line_step;dst=dst+line_step;line=line+1;
    }
    return 1;
}

// A Q12 mask is also a valid one-channel input.
fn comp_blur(w,h,src,dst,radius) {
    if !comp__size(w,h) || src<=0 || dst<=0 || radius<0 || radius>65536 {return 0;}
    let n=w*h*8;
    if !radius {bytes_copy(dst,src,n);return 1;}
    let tmp=alloc(n);
    if tmp<=0 {return 0;}
    comp__box(src,tmp,w,h,8,w*8,radius);
    comp__box(tmp,dst,h,w,w*8,8,radius);
    comp__release(tmp,n);
    return 1;
}

// Isolate excess luminance without whitening colored lights, diffuse it
// with two separable boxes, then add the resulting bloom in scene light.
fn comp_glare(w,h,src,dst,threshold,gain,radius) {
    if !comp__size(w,h) || src<=0 || dst<=0 || radius<0 || radius>65536 ||
       threshold<0 || threshold>65535 || gain<0 || gain>65535 {return 0;}
    let n=w*h*8;
    if !radius || !gain {bytes_copy(dst,src,n);return 1;}
    let glow=alloc(n);let tmp=alloc(n);
    if glow<=0 || tmp<=0 {comp__release(glow,n);comp__release(tmp,n);return 0;}
    let i=0;
    while i<n {
        let c=load64(src+i);
        let y=comp__luma(comp_r(c),comp_g(c),comp_b(c));
        if y>threshold {store64(glow+i,comp__scale(c,(((y-threshold)<<12)+(y>>1))/y));}
        i=i+8;
    }
    let r=(radius+1)>>1;
    comp__box(glow,tmp,w,h,8,w*8,r);comp__box(tmp,glow,h,w,w*8,8,r);
    r=radius>>1;
    if r {comp__box(glow,tmp,w,h,8,w*8,r);comp__box(tmp,glow,h,w,w*8,8,r);}
    comp__release(tmp,n);
    i=0;
    while i<n {
        let c=load64(src+i);let halo=load64(glow+i);
        store64(dst+i,comp_pack(comp_r(c)+((comp_r(halo)*gain+2048)>>12),
                                comp_g(c)+((comp_g(halo)*gain+2048)>>12),
                                comp_b(c)+((comp_b(halo)*gain+2048)>>12)));
        i=i+8;
    }
    comp__release(glow,n);
    return 1;
}

// Q8 radius, proportional to |z - focus| / z. Sky is at infinity.
fn comp__coc(z,focus,aperture) {
    let max=aperture<<8;
    if z<=focus/2 {return max;}
    if z<focus {return ((focus-z)*max+z/2)/z;}
    return max-(focus*max+z/2)/z;
}

// Screen-space disk gather with a one-pixel falloff. Keep near and far
// taps on their own side of the focal plane to limit silhouette bleed.
fn comp_dof(w,h,src,depth,dst,focus,aperture) {
    if !comp__size(w,h) || src<=0 || depth<=0 || dst<=0 || dst==src || dst==depth ||
       focus<=0 || focus>0xffffffffffff || aperture<0 || aperture>32 {return 0;}
    let p=0;
    while p<w*h {
        let z=load64(depth+p*8);
        let radius=comp__coc(z,focus,aperture);
        if !radius {store64(dst+p*8,load64(src+p*8));}
        else {
            let near=z && z<focus;
            let x=p%w;let y=p/w;let reach=(radius+255)>>8;
            let x0=comp__clamp(x-reach,0,w-1);let x1=comp__clamp(x+reach,0,w-1);
            let j=comp__clamp(y-reach,0,h-1);let y1=comp__clamp(y+reach,0,h-1);
            let inner=radius*radius;let outer=(radius+256)*(radius+256);
            let r=0;let g=0;let b=0;let sum=0;
            while j<=y1 {
                let dy2=(y-j)*(y-j);
                let i=x0;
                while i<=x1 {
                    let d2=((i-x)*(i-x)+dy2)<<16;
                    if d2<outer {
                        let offset=(j*w+i)*8;
                        let other=load64(depth+offset);
                        if (near && other && other<focus) || (!near && (!other || other>focus)) {
                            let weight=4096;
                            if d2>inner {weight=((outer-d2)<<12)/(outer-inner);}
                            let c=load64(src+offset);
                            r=r+comp_r(c)*weight;g=g+comp_g(c)*weight;b=b+comp_b(c)*weight;
                            sum=sum+weight;
                        }
                    }
                    i=i+1;
                }
                j=j+1;
            }
            // The center always participates when radius is positive.
            let half=sum>>1;
            store64(dst+p*8,comp_pack((r+half)/sum,(g+half)/sum,(b+half)/sum));
        }
        p=p+1;
    }
    return 1;
}
