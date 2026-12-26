import "resize.flex";

// Keep the CPU's exact area/linear sample footprints and Q16 weights.
// Relocate each entry's weight pointer into the single device allocation.
fn im_rdna_axis(plan,n,dst) {
    let at=plan+48;let end=at+24*n;
    while at<end {store64(at,dst+(load64(at)-plan));at=at+24;}
    return !hsa_upload(dst,plan,load64(plan));
}
fn im_rdna_plans(g,w,h) {
    if load64(g+448)==w && load64(g+456)==h {return 1;}
    let x=im_plan(0,load64(g),w);if !x {return 0;}
    let y=im_plan(0,load64(g+8),h);
    if !y {syscall(11,x,load64(x),0,0,0,0);return 0;}
    let dst=hsa_alloc_gpu(load64(x)+load64(y));let vertical=dst+load64(x);
    let ok=dst && im_rdna_axis(x,w,dst) && im_rdna_axis(y,h,vertical);
    syscall(11,x,load64(x),0,0,0,0);syscall(11,y,load64(y),0,0,0,0);
    if !ok {hsa_free(dst);return 0;}
    hsa_free(load64(g+440));store64(g+440,dst);store64(g+448,w);
    store64(g+456,h);store64(g+464,vertical);return 1;
}
fn im_rdna_geometry_pass(g,stage,src,dst,w,h,x,plan) {
    let gx=(w+63)/64;
    store64(g+16,stage);store64(g+24,w);store64(g+32,x);store64(g+40,plan+32);
    store64(g+48,load64(g+72));
    return !hsa_dispatch_3d(load64(g+200),gx,h,1,64,1,1,0,src,dst,gx*64*h,g,1);
}
fn im_rdna_geometry(g,out,o) {
    if !im_rdna_source(g) || !im_rdna_ready(out) {return 0;}
    let sw=load64(g);let sh=load64(g+8);let w=load64(out);let h=load64(out+8);
    let src=image_rdna_pixels(g);let dst=im_rdna_target(out);
    if !o && sw==w && sh==h {o=1;}
    if o {
        if o<5 && (sw!=w || sh!=h) {return 0;}
        if o>=5 && (sw!=h || sh!=w) {return 0;}
        if o==1 && g==out {return 1;}
    }
    if src>dst-image_rdna_bytes(g) && src<dst+image_rdna_bytes(out) {return 0;}
    if o {
        if !im_rdna_geometry_pass(g,o,src,dst,w,h,0,0) {return 0;}
    }else {
        if !im_rdna_plans(g,w,h) {return 0;}
        // Tile the intermediate along x. A tall portrait feeding a wide
        // texture must never require their full cross-product in VRAM.
        let tile=4194304/sh;if tile>w {tile=w;}
        let tmp=im_rdna_scratch(g,4*tile*sh);if !tmp {return 0;}
        store64(g+56,w);
        let x=0;
        while x<w {
            let width=w-x;if width>tile {width=tile;}
            if !im_rdna_geometry_pass(g,9,src,tmp,width,sh,x,load64(g+440)) ||
               !im_rdna_geometry_pass(g,10,tmp,dst,width,h,x,load64(g+464)) {return 0;}
            x=x+width;
        }
    }
    store64(out+64,dst);store64(out+72,load64(g+72));return 1;
}
fn image_rdna_resize(g,out) {return im_rdna_geometry(g,out,0);}
fn image_rdna_orient(g,out,o) {
    if o<1 || o>8 {return 0;}
    return im_rdna_geometry(g,out,o);
}
