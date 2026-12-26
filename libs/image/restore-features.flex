// Pure patch and filter arithmetic shared by training, CPU and GPU.
// The importer supplies byte primitives for its address space.

fn imr_clip(v) {
    if v<0 {return 0;}
    if v>255 {return 255;}
    return v;
}

// 256 bytes per patch. Bytes 0..99 hold row-major RGBA samples, 100..124
// their luma. If coverage changes, 128..227 retain the original samples for
// premultiplied interpolation. Hidden colors cannot affect visible samples.
fn imr_patch(p,src,w,h,x,y,alpha) {
    let j=0;
    while j<5 {
        let sy=y+j-2;if sy<0 {sy=0;}else if sy>=h {sy=h-1;}
        let row=src+4*sy*w;let dst=p+20*j;
        if x>=2 && x+2<w {
            let a=row+4*x-8;
            store64(dst,load64(a));store64(dst+8,load64(a+8));
            bytes_store32(dst+16,bytes_load32(a+16));
        }else {
            let i=0;
            while i<5 {
                let sx=x+i-2;if sx<0 {sx=0;}else if sx>=w {sx=w-1;}
                bytes_store32(dst+i*4,bytes_load32(row+sx*4));i=i+1;
            }
        }
        j=j+1;
    }
    let mixed=0;
    if alpha {
        let center=load8(p+51);let a=3;
        while a<100 && load8(p+a)==center {a=a+4;}
        if a<100 {
            mixed=1;bytes_copy(p+128,p,100);a=0;
            while a<100 {
                let opacity=load8(p+a+3);
                if opacity<center {
                    // A partially covered neighbor can contribute at most
                    // its fraction of the center's coverage.
                    let k=0;
                    while k<3 {
                        let v=load8(p+a+k)*opacity+load8(p+48+k)*(center-opacity);
                        store8(p+a+k,(v+center/2)/center);k=k+1;
                    }
                }else if !opacity {bytes_store32(p+a,0);}
                a=a+4;
            }
        }
    }
    j=0;
    while j<25 {
        let q=p+j*4;
        store8(p+100+j,(load8(q)+2*load8(q+1)+load8(q+2)+2)>>2);
        j=j+1;
    }
    return mixed;
}

// Sum the 3x3 structure tensor of central differences. (u,v) encodes
// twice the principal angle. All operations fit in signed 32 bits.
// SR has three texture classes, then eight directions x three edge phases.
// Denoising uses three contrast classes and four coherent directions.
fn imr_bucket(p,variance) {
    let l=p+100;let xx=0;let yy=0;let xy=0;let j=0;
    while j<3 {
        let q=l+6+5*j;let i=0;
        while i<3 {
            let gx=load8(q+1)-load8(q-1);let gy=load8(q+5)-load8(q-5);
            xx=xx+gx*gx;yy=yy+gy*gy;xy=xy+gx*gy;
            q=q+1;i=i+1;
        }
        j=j+1;
    }
    let trace=xx+yy;let u=xx-yy;let v=2*xy;
    let a=u;if a<0 {a=-a;}let b=v;if b<0 {b=-b;}
    let coherent=4*(a+b)+6*a>=7*trace || 4*(a+b)+6*b>=7*trace;
    if variance {
        // 25 times the sum of squared deviations over RGB. For independent
        // white noise the expectation is 25 * 24 * 3 * variance.
        let r=0;let g=0;let blue=0;let energy=0;let q=p;
        while q<p+100 {
            let x=load8(q);let y=load8(q+1);let z=load8(q+2);
            r=r+x;g=g+y;blue=blue+z;energy=energy+x*x+y*y+z*z;
            q=q+4;
        }
        let spread=25*energy-r*r-g*g-blue*blue;
        if spread<2400*variance {return 0;}
        if spread<4800*variance {return 1;}
        if !coherent || trace<24*variance {return 2;}
        if a>=b {if u>=0 {return 3;}return 5;}
        if v>=0 {return 4;}return 6;
    }
    if trace<512 {return 0;}
    if !coherent {if trace<8192 {return 1;}return 2;}
    // tan(pi/8) is approximately 2/5. No trigonometry is needed.
    let angle=1;
    if 5*b<=2*a {angle=0;}else if 5*a<=2*b {angle=2;}
    if u<0 {angle=4-angle;}
    if v<0 {angle=(8-angle)&7;}
    // Classify the center as before, on, or after the edge. Reversing
    // contrast reverses both the Laplacian and the signed derivative.
    let dx=load8(l+13)-load8(l+11);let dy=load8(l+17)-load8(l+7);
    let bend=4*load8(l+12)-load8(l+11)-load8(l+13)-load8(l+7)-load8(l+17);
    let normal=dy;
    if angle<2 || angle==7 {normal=dx;}
    else if angle==2 {normal=dx+dy;}
    else if angle==6 {normal=dy-dx;}
    // At a ridge with no signed derivative there is no preferred side.
    // Keep the central phase so reflections and transposes commute.
    if !normal {bend=0;}else if normal<0 {bend=-bend;}
    if dx<0 {dx=-dx;}if dy<0 {dy=-dy;}
    let phase=1;
    if 3*bend< -(dx+dy) {phase=0;}else if 3*bend>dx+dy {phase=2;}
    return 3+angle*3+phase;
}

fn imr_variance(strength) {
    let v=(strength*strength*1024+5000)/10000;
    if v<1 {return 1;}return v;
}

// The denoising regressors see both ordinary and range-weighted neighbor
// differences. Share each gain across RGB so a color boundary also protects
// channels in which the boundary is less visible.
fn imr_gain(q,center,variance) {
    let r=load8(q)-load8(center);let g=load8(q+1)-load8(center+1);
    let b=load8(q+2)-load8(center+2);let t=8*variance;
    return (t<<8)/(t+r*r+g*g+b*b);
}

// Coverage for each output phase is the exact center-aligned bilinear
// footprint. Fade the learned color toward premultiplied interpolation as
// the four contributing coverages diverge. At zero coverage RGB is zero.
fn imr_coverage(p,phase,prediction) {
    let dx=-4;let dy=-20;
    if phase&1 {dx=4;}if phase&2 {dy=20;}
    let c=p+128+48;let x=c+dx;let y=c+dy;let xy=x+dy;
    let a=load8(c+3);let b=load8(x+3);let d=load8(y+3);let e=load8(xy+3);
    let sum=9*a+3*b+3*d+e;let alpha=(sum+8)>>4;
    if !alpha {return 0;}
    let lo=a;let hi=a;
    if b<lo {lo=b;}if b>hi {hi=b;}
    if d<lo {lo=d;}if d>hi {hi=d;}
    if e<lo {lo=e;}if e>hi {hi=e;}
    if lo==hi {return prediction|(alpha<<24);}
    let out=alpha<<24;let k=0;
    while k<3 {
        let v=9*a*load8(c+k)+3*b*load8(x+k)+3*d*load8(y+k)+e*load8(xy+k);
        let base=(v+sum/2)/sum;let learned=(prediction>>(8*k))&255;
        out=out|(((base*(hi-lo)+learned*lo+hi/2)/hi)<<(8*k));k=k+1;
    }
    return out;
}

fn imr_super_pixel(p,weights,mixed,alpha,dst,stride) {
    let bank=weights+800*imr_bucket(p,0);
    let phase=0;
    while phase<4 {
        let r=0;let g=0;let b=0;let q=p;
        while q<p+100 {
            let w=load64(bank);
            r=r+w*load8(q);g=g+w*load8(q+1);b=b+w*load8(q+2);
            q=q+4;bank=bank+8;
        }
        r=imr_clip((r+2048)>>12);g=imr_clip((g+2048)>>12);b=imr_clip((b+2048)>>12);
        let v=r|(g<<8)|(b<<16);
        if mixed {v=imr_coverage(p,phase,v);}
        else if !alpha {v=0;}
        else {v=v|(alpha<<24);}
        bytes_store32(dst+(phase&1)*4+(phase>>1)*stride,v);
        phase=phase+1;
    }
    return 0;
}

fn imr_denoise_pixel(p,weights,variance,alpha) {
    if !alpha {return 0;}
    let bank=weights+192*imr_bucket(p,variance);let center=p+48;
    let r=0;let g=0;let b=0;let j=0;
    while j<25 {
        if j!=12 {
            // Opposite taps share coefficients. The second half of a row
            // multiplies differences gated by the full RGB distance.
            let k=j;if k>12 {k=24-k;}
            let w=load64(bank+k*8);let z=load64(bank+96+k*8);
            let q=p+j*4;let gain=imr_gain(q,center,variance);
            let dr=load8(q)-load8(center);let dg=load8(q+1)-load8(center+1);
            let db=load8(q+2)-load8(center+2);
            r=r+w*dr+z*((dr*gain+128)>>8);
            g=g+w*dg+z*((dg*gain+128)>>8);
            b=b+w*db+z*((db*gain+128)>>8);
        }
        j=j+1;
    }
    r=imr_clip(load8(center)+((r+2048)>>12));
    g=imr_clip(load8(center+1)+((g+2048)>>12));
    b=imr_clip(load8(center+2)+((b+2048)>>12));
    return r|(g<<8)|(b<<16)|(alpha<<24);
}
