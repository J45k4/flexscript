import "restore.flex";

// Cache the two sets of weights separately so a denoise then upscale
// sequence only uploads them once per movie. Bit 8 marks the constant
// reconstruction weights, bits 0..7 hold the last denoise strength.
fn im_rdna_restore(g,out,key) {
    if !im_rdna_source(g) || !im_rdna_ready(out) {return 0;}
    let w=load64(g);let h=load64(g+8);let gx=(w+63)/64;let gy=512/gx;
    if gy>h {gy=h;}
    let count=gx*gy*64;
    let src=image_rdna_pixels(g);let dst=im_rdna_target(out);
    if src>dst-image_rdna_bytes(g) && src<dst+image_rdna_bytes(out) {return 0;}
    let workspace=load64(g+392);
    if !workspace {
        workspace=hsa_alloc_gpu(256*count+21600+1344);
        if !workspace {return 0;}
        store64(g+392,workspace);
    }
    let weights=workspace+256*count;let n=21600;
    let cached=load64(g+400);let keep=cached&255;let next=keep|256;
    if key>0 {
        weights=weights+21600;n=1344;keep=cached&256;next=keep|key;
    }
    if cached!=next {
        let data=alloc(n);if data<=0 {return 0;}
        if key<0 {imr_super_weights(data);}else {imr_denoise_weights(data,key);}
        store64(g+400,keep);
        let rc=hsa_upload(weights,data,n);
        syscall(11,data,n,0,0,0,0);if rc {return 0;}
        store64(g+400,next);
    }
    let variance=0;if key>0 {variance=imr_variance(key);}
    store64(g+16,workspace);store64(g+24,weights);store64(g+32,load64(g+72));
    store64(g+40,variance);store64(g+48,gy);
    if hsa_dispatch_3d(load64(g+152),gx,gy,1,64,1,1,0,src,dst,count,g,1) {return 0;}
    store64(out+64,dst);store64(out+72,load64(g+72));return 1;
}
fn image_rdna_denoise(g,strength) {
    if strength<0 || strength>100 {return 0;}
    if !strength {return im_rdna_source(g);}
    return im_rdna_restore(g,g,strength);
}
// The caller chooses a second processing session at 2x so both results
// stay valid, and either resolution can feed another filter immediately.
fn image_rdna_super_resolution(g,out) {
    if !im_rdna_source(g) || !im_rdna_ready(out) ||
       2*load64(g)!=load64(out) || 2*load64(g+8)!=load64(out+8) {return 0;}
    return im_rdna_restore(g,out,-1);
}
