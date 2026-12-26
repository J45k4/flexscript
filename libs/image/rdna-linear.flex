// The game renderer and compositor use linear Q12 RGB in 16-bit lanes.
// Convert directly between their textures and the filter chain's sRGB8.
import "../compositor/color.flex";

fn im_rdna_linear_lut(g) {
    let lut=load64(g+424);
    if !lut {
        let host=alloc(2048);if host<=0 {return 0;}
        let j=0;
        while j<256 {store64(host+8*j,comp_srgb8_linear(j));j=j+1;}
        lut=hsa_alloc_gpu(2048+65536);
        if lut && hsa_upload(lut,host,2048) {hsa_free(lut);lut=0;}
        syscall(11,host,2048,0,0,0,0);store64(g+424,lut);
    }
    return lut;
}
fn im_rdna_display_lut(g,gain,curve) {
    if gain<0 || curve<0 || curve>2 {return 0;}
    if gain>(1<<46) {gain=1<<46;}
    let lut=im_rdna_linear_lut(g);if !lut {return 0;}
    let key=4*gain+curve+1;
    if load64(g+432)!=key {
        let host=alloc(65536);if host<=0 {return 0;}
        store64(g+432,0);
        let ok=comp_display_lut(host,gain,curve) && !hsa_upload(lut+2048,host,65536);
        syscall(11,host,65536,0,0,0,0);if !ok {return 0;}
        store64(g+432,key);
    }
    return lut+2048;
}
// The linear plane is supplied by the caller and must be disjoint from
// all session storage, including a borrowed current input.
fn im_rdna_linear_plane(g,p,n) {
    if !im_rdna_ready(g) || p<=0 || (p&7) {return 0;}
    let size=image_rdna_bytes(g);
    if n<2*size || p>0x7fffffffffffffff-2*size {return 0;}
    let j=64;
    while j<=88 {
        let q=load64(g+j);
        if q && p>q-2*size && p<q+size {return 0;}
        if j==64 {j=80;}else {j=j+8;}
    }
    let hist=load64(g+104);
    return !hist || p<=hist-2*size || p>=hist+65*2048;
}
// Write a stable caller-owned texture. The current RGBA8 plane stays live.
fn image_rdna_to_linear(g,dst,bytes) {
    if !im_rdna_source(g) || !im_rdna_linear_plane(g,dst,bytes) {return 0;}
    let lut=im_rdna_linear_lut(g);if !lut {return 0;}
    store64(g+16,0);store64(g+24,lut);
    return im_rdna_launch(g,load64(g+192),image_rdna_pixels(g),dst);
}
// The input is consumed synchronously. A beauty buffer has no alpha lane,
// so pass alpha=0 to force opaque coverage. Gain 4096 means unit exposure.
fn image_rdna_from_linear(g,src,bytes,alpha,gain,curve) {
    if !im_rdna_linear_plane(g,src,bytes) {return 0;}
    let lut=im_rdna_display_lut(g,gain,curve);if !lut {return 0;}
    let dst=im_rdna_target(g);
    store64(g+16,1);store64(g+24,lut);store64(g+32,alpha!=0);
    if !im_rdna_launch(g,load64(g+192),src,dst) {return 0;}
    store64(g+64,dst);store64(g+72,alpha!=0);return 1;
}
