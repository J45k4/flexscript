import "../../../lib/gpu.flex";

// One work item per RGBA8 pixel. The host supplies width and height in
// launch words 0 and 1 and pads only the X grid to a multiple of 64.
fn imk_clamp(x,n) {
    if x<0 {return 0;}
    if x>=n {return n-1;}
    return x;
}
fn imk_luma(v) {
    return (77*(v&255)+150*((v>>8)&255)+29*((v>>16)&255)+128)>>8;
}
fn imk_pack(center,r,g,b) {
    return (center&0xff000000)|r|(g<<8)|(b<<16);
}
