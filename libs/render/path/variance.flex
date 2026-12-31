import "math.flex";

// Three à trous steps with a separable [1 2 1] kernel. Use the measured
// standard errors of BOTH pixels so a bright but stable reflection isn't
// mistaken for an isolated, statistically uncertain path. Launch words
// are width, height, guides, moment plane, step, optional direct plane and
// the sample-count dependent floor in squared radiance units. For step
// zero, word five instead carries the spectral chroma blend in Q12.
// Word seven selects the retained sensor's direct or bounced light.
fn pv_signed(n) {return ((n&65535)^32768)-32768;}
fn pv_distance(a,b) {
    let r=(a&65535)-(b&65535);let g=((a>>16)&65535)-((b>>16)&65535);
    let z=((a>>32)&65535)-((b>>32)&65535);
    return (r*r+2*g*g+z*z)>>2;
}
fn pv_noise(o) {
    let e=(load64(gpu_launch_word(3)+o)>>48)&65535;return e*e;
}
// Filter illumination while retaining the camera-integrated albedo.
// The additive floor limits the gain on dark surfaces with a strong
// specular component. Mixed object boundaries retain their original
// coverage rather than inheriting the first sample's silhouette.
fn pv_transfer(v,a,b,floor) {
    return pt_ratio(v*(a+floor),b+floor);
}
fn pv_relight(c,a,b) {
    let floor=720;if gpu_launch_word(7)==256 {floor=300;}
    return film_pack(pv_transfer(c&65535,a&65535,b&65535,floor),
                     pv_transfer((c>>16)&65535,(a>>16)&65535,(b>>16)&65535,floor),
                     pv_transfer(c>>32,a>>32,b>>32,floor));
}
fn pv_weight(a,b,noise,step) {
    let sq=pv_distance(a,b);
    // Sampling variance falls with increasing support. Keep the range
    // nonzero even when low sample counts miss a rare light path entirely.
    let scale=gpu_launch_word(6)+(noise*2)/step;
    if gpu_launch_word(7) {
        // A random high-energy bounce has a large measured error. Let
        // nearby stable samples contribute even when its RGB differs.
        let weight=4;if gpu_launch_word(7)==256 {weight=8;}
        scale=gpu_launch_word(6)+(noise*weight)/step;
    }
    // Keep the high word in the exact conversion range of pt_float even
    // for a two-sample pixel that contains one saturated light path.
    if scale>16777216 {scale=scale>>8;sq=sq>>8;}
    let ratio=pt_ratio(scale*1024,scale+sq);
    return (ratio*ratio)>>10;
}
// A pixel on a fine silhouette may see several objects through the
// lens. Its first random normal and ID are a poor guide there. In the
// first, local step only, use the integrated pigment and the uncertainty
// of the lighting. Keep direct shadows tighter than indirect light.
fn pv_edge_weight(a,b,diff,noise) {
    let scale=gpu_launch_word(6)+noise*4;let tint=86016;
    if gpu_launch_word(7)==256 {scale=scale+noise*5;tint=196608;}
    let d=pv_distance(a,b);
    if scale>16777216 {scale=scale>>8;d=d>>8;}
    let w=pt_ratio(1024*scale,scale+d);
    return pt_ratio(w*tint,tint+diff);
}

// In spectral mode the signed matching functions introduce colour
// noise even when radiance is perfectly neutral. Average chromaticity
// inside a 7 by 7 tent. Keep the centre's 3:6:1 linear luma.
// Only mix similar albedos on the same object. Downweight
// bright/dark edges. Use integer sums before the final normalization.
fn pv_luma(c) {return 3*(c&65535)+6*((c>>16)&65535)+(c>>32);}
fn pv_chroma(index,input,count) {
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);let guides=gpu_launch_word(2);
    let stride=count*8;let off=index*8;let x=index%w;let y=index/w;
    let c=load64(input+off);let key=pv_luma(c);if !key {return 0;}
    let id=load64(guides+3*stride+off);let color=load64(guides+2*stride+off);
    let r=0;let g=0;let b=0;
    let v=pt_max(0,y-3);
    while v<pt_min(y+4,h) {
        let u=pt_max(0,x-3);
        while u<pt_min(x+4,w) {
            let at=(v*w+u)*8;
            if load64(guides+3*stride+at)==id && pv_distance(load64(guides+2*stride+at),color)<1048576 {
                let other=load64(input+at);let near=pv_luma(other);
                let scale=(key+near+1024)>>7;let diff=film_abs(near-key)>>7;
                let tent=(4-film_abs(x-u))*(4-film_abs(y-v));
                let weight=pt_ratio(16*tent*scale*scale,scale*scale+20*diff*diff);
                r=r+weight*(other&65535);g=g+weight*((other>>16)&65535);b=b+weight*(other>>32);
            }
            u=u+1;
        }
        v=v+1;
    }
    // With at most 4096 total weight, each colour sum fits 28 bits.
    // These products need full 64-bit division. Reject out-of-gamut
    // chromaticities instead of losing highlight energy to clipping.
    let sum=3*r+6*g+b;if !sum {return c;}
    r=(r*key+sum/2)/sum;g=(g*key+sum/2)/sum;b=(b*key+sum/2)/sum;
    if r>65535 || g>65535 || b>65535 {return c;}
    let k=gpu_launch_word(5);
    return film_pack((r*k+(c&65535)*(4096-k)+2048)>>12,
        (g*k+((c>>16)&65535)*(4096-k)+2048)>>12,
        (b*k+(c>>32)*(4096-k)+2048)>>12);
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    if !gpu_launch_word(4) {store64(output+index*8,pv_chroma(index,input,count));return 0;}
    let w=gpu_launch_word(0);let h=gpu_launch_word(1);let guides=gpu_launch_word(2);
    let stride=count*8;let off=index*8;let p=guides+off;let step=gpu_launch_word(4);
    let x=index%w;let y=index/w;
    let depth=load64(p);let normal=load64(p+stride);let color=load64(p+2*stride);let id=load64(p+3*stride);
    let c=load64(input+off);let var=pv_noise(off);
    if depth {
        // Start with a denser kernel for retained stills. Combined
        // support is 2+2+4 pixels, covered by the tile's guard band.
        let span=3;let sum=4096;
        if gpu_launch_word(7) && step==1 {span=5;sum=9216;}
        let r=sum*(c&65535);let g=sum*((c>>16)&65535);let b=sum*(c>>32);
        let k=0;
        while k<span*span {
            let dx=k%span-span/2;let dy=k/span-span/2;
            let u=x+dx*step;let v=y+dy*step;
            if (dx || dy) && u>=0 && v>=0 && u<w && v<h {
                let pos=(v*w+u)*8;let q=guides+pos;
                let blend=span==5 && (load64(p+5*stride)<4096 || load64(q+5*stride)<4096);
                if blend || (load64(q+3*stride)==id && film_abs(load64(q)-depth)<24+((depth*step)>>5)) {
                    let n=load64(q+stride);
                    let dot=pv_signed(n)*pv_signed(normal)+pv_signed(n>>16)*pv_signed(normal>>16)+pv_signed(n>>32)*pv_signed(normal>>32);
                    let pigment=load64(q+2*stride);let diff=pv_distance(color,pigment);
                    if (blend || dot>234881024) && diff<4194304 {
                        let other=load64(input+pos);let near=pv_noise(pos);let noise=var+near;
                        if gpu_launch_word(7) && diff {other=pv_relight(other,color,pigment);}
                        let weight=0;
                        if blend {
                            weight=pv_edge_weight(c,other,diff,noise);
                        }else {
                            let coverage=4096;
                            if gpu_launch_word(7) {
                                coverage=pt_min(load64(p+5*stride),load64(q+5*stride));
                                coverage=pt_max(0,coverage*4-12288);
                            }
                            weight=(pv_weight(c,other,noise,step)*coverage)>>12;
                            weight=(weight*((dot-234881024)>>15))>>10;
                            weight=pt_ratio(weight*124000,124000+diff);
                        }
                        if span==5 {
                            weight=weight*(3-film_abs(dx))*(3-film_abs(dy));
                            let floor=gpu_launch_word(6);
                            // Inverse error weighting with a bounded
                            // ratio. Do not spread an isolated firefly
                            // around the rest of the same surface.
                            let confidence=pt_ratio(1024*((floor+var)>>5),(floor+near)>>5);
                            weight=(weight*pt_clamp(confidence,256,3072))>>10;
                        }else if !dx || !dy {weight=weight*2;}
                        r=r+weight*(other&65535);g=g+weight*((other>>16)&65535);b=b+weight*(other>>32);
                        sum=sum+weight;
                    }
                }
            }
            k=k+1;
        }
        let half=sum>>1;
        c=film_pack(pt_ratio(r+half,sum),pt_ratio(g+half,sum),pt_ratio(b+half,sum));
    }
    let add=gpu_launch_word(5);
    if add {c=film_sum(c,load64(add+off));}
    store64(output+off,c);return 0;
}
fn main(){return 78;}
