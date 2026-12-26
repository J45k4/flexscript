// One complete RGBA8 chroma footprint. Shared verbatim by the native
// encoder and the RDNA capture kernel. Alpha never enters the sums.
fn avce_y(rgb) {
    return 16+((11966*(rgb&255)+40254*((rgb>>8)&255)+4064*((rgb>>16)&255)+32768)>>16);
}
fn avce_quad(a,b,d,e,y,stride,u,v) {
    store8(y,avce_y(a));store8(y+1,avce_y(b));
    store8(y+stride,avce_y(d));store8(y+stride+1,avce_y(e));
    let rb=(a&0xff00ff)+(b&0xff00ff)+(d&0xff00ff)+(e&0xff00ff);
    let r=rb&65535;let blue=rb>>16;
    let g=((a&0xff00)+(b&0xff00)+(d&0xff00)+(e&0xff00))>>8;
    store8(u,128+((28784*blue-6596*r-22188*g+131072)>>18));
    store8(v,128+((28784*r-26145*g-2639*blue+131072)>>18));
    return 1;
}
