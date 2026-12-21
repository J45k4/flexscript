import "host.flex";
import "../../compositor/compositor.flex";
// Optional per-camera-sample capture. Deep images encode surface coverage,
// including aperture and shutter samples. They do not split a transparent
// ray at every refractive boundary or encode continuous gas intervals.
fn path_deep_stop(c) {
    let a=load64(c+632);if !a {return 0;}
    film_check(hsa_free(load64(a)));store64(c+632,0);
    return syscall(11,a,48+16*load64(a+8)*load64(a+16),0,0,0,0);
}
fn path_deep_start(c,w,h,samples) {
    if !c || w<1 || h<1 || w>8192 || h>8192 || w*h>16777216 || samples<1 || samples>128 || w*h*samples>67108864 {return 0;}
    path_deep_stop(c);
    let a=alloc(48+16*w*h*samples);if a<=0 {return 0;}
    sc_v(a,film_memory(w*h*16),w*h,samples);sc_v(a+24,w,h,0);store64(c+632,a);return 1;
}
fn path_deep_take(c,n,p,j,indirect) {
    let a=load64(c+632);let args=c+256;
    h_assert(n==load64(a+8) && load64(a+24)==load64(c+80) && j>=0 && j<load64(a+16) && j==load64(a+40),"deep sample order");
    store64(args+40,indirect);film_dispatch(load64(c+624),n,p,load64(a),args);
    if indirect {
        film_check(hsa_download(a+48+j*n*16,load64(a),n*16));
        store64(a+40,j+1);
    }
    return 0;
}
fn path_deep_sort(src,n,pixel,steps,sorted) {
    let j=0;
    while j<steps {
        let s=src+16*(j*n+pixel);let target=sorted+16*j;
        let z=load64(s)&4294967295;
        while target>sorted && (load64(target-16)&4294967295)>z {
            store64(target,load64(target-16));store64(target+8,load64(target-8));target=target-16;
        }
        store64(target,load64(s));store64(target+8,load64(s+8));j=j+1;
    }
    return 1;
}
fn path_deep_write(c,path,space) {
    let a=load64(c+632);
    if !a || load64(a+16)!=load64(a+40) || (space!=COMP_REC709 && space!=COMP_ACESCG) {return 0;}
    let n=load64(a+8);let samples=load64(a+16);let bytes=n*samples*8;
    let total=(n+1)*8+bytes*4;let offsets=alloc(total);if offsets<=0 {return 0;}
    let rgb=offsets+(n+1)*8;let alpha=rgb+bytes;let depth=alpha+bytes;let ids=depth+bytes;
    let mark=h_mark();let sorted=h_take(samples*16);let count=0;let i=0;
    while i<n {
        store64(offsets+i*8,count);path_deep_sort(a+48,n,i,samples,sorted);
        let k=0;
        while k<samples {
            let item=load64(sorted+16*k);let z=item&4294967295;let id=(item>>32)&4294967295;
            let r=0;let g=0;let b=0;let d=0;let j=k;
            // Group subpixel samples on the same local surface, retaining
            // discontinuities both in identity and distance.
            while j<samples && (load64(sorted+16*j)&4294967295)<=z+1+(z>>10) && ((load64(sorted+16*j)>>32)&4294967295)==id {
                let col=load64(sorted+16*j+8);r=r+(col&131071);g=g+((col>>17)&131071);b=b+(col>>34);
                d=d+(load64(sorted+16*j)&4294967295);j=j+1;
            }
            // Conditional coverage. Remaining transmittance before this
            // layer is (samples-k)/samples. Store premultiplied RGB.
            let left=samples-k;let half=left>>1;
            if space==COMP_ACESCG {
                let red=(642879*r+356016*g+49681*b+524288)>>20;
                let green=(73603*r+960867*g+14106*b+524288)>>20;
                b=(21617*r+114892*g+912067*b+524288)>>20;r=red;g=green;
            }
            store64(rgb+8*count,((r+half)/left)|(((g+half)/left)<<17)|(((b+half)/left)<<34));
            store64(alpha+8*count,((j-k)*4096+half)/left);store64(depth+8*count,d/(j-k));
            store64(ids+8*count,id);count=count+1;k=j;
        }
        i=i+1;
    }
    store64(offsets+n*8,count);h_reset(mark);
    let ok=comp_deep_exr17(path,load64(a+24),load64(a+32),offsets,count,rgb,alpha,depth,ids,space);
    syscall(11,offsets,total,0,0,0,0);return ok;
}
