// Shared by the CPU and RDNA paths. Linear Rec.709 D65 to BT.2020 NCL.
// Work in Q16 cd/m² through the primary conversion, then Q16 PQ. A
// chroma code is rounded only after averaging all four nonlinear pixels.
fn vh_lookup(table,x) {
    let i=x;
    if x>=16777216 {i=16388+((x+8192)>>14);}
    else if x>=1048576 {i=12291+((x+2048)>>12);}
    else if x>=65536 {i=8194+((x+128)>>8);}
    else if x>=4096 {i=4097+((x+8)>>4);}
    return load64(table+i*8);
}
fn vh_bt2020(table,r,g,b) {
    let red=vh_lookup(table,(657881*r+345278*g+45417*b+524288)>>20);
    let green=vh_lookup(table,(72454*r+964208*g+11914*b+524288)>>20);
    let blue=vh_lookup(table,(17188*r+92289*g+939099*b+524288)>>20);
    return red|(green<<16)|(blue<<32);
}
// The renderer stores Q12 linear RGB with nearly four stops of headroom.
// Map 1.0 to 203 nits and 16.0 to 1000. A common gain per pixel preserves
// hue and has a continuous slope at the diffuse-white knee.
fn vh_scene(table,c) {
    let r=c&65535;let g=(c>>16)&65535;let b=(c>>32)&65535;
    let peak=r;if g>peak {peak=g;}if b>peak {peak=b;}
    let gain=203<<12;
    if peak>4096 {
        let t=peak-4096;
        let nits=(203<<16)+((797*203*15*t)<<16)/(797*15*4096+(203*15-797)*t);
        gain=((nits<<8)+peak/2)/peak;
    }
    return vh_bt2020(table,(r*gain+128)>>8,(g*gain+128)>>8,(b*gain+128)>>8);
}
fn vh_luma(p) {
    let y=15081485*(p&65535)+38923666*((p>>16)&65535)+3404385*((p>>32)&65535);
    return 64+((y+2147483648)>>32);
}
fn vh_pair(p,v) {store8(p,v);store8(p+1,v>>8);return 1;}
fn vh_chroma(a,b,c,d) {
    let r=(a&65535)+(b&65535)+(c&65535)+(d&65535);
    let g=((a>>16)&65535)+((b>>16)&65535)+((c>>16)&65535)+((d>>16)&65535);
    let blue=(a>>32)+(b>>32)+(c>>32)+(d>>32);
    let cb=512+((29360128*blue-8199113*r-21161015*g+8589934592)>>34);
    let cr=512+((29360128*r-26998734*g-2361394*blue+8589934592)>>34);
    return cb|(cr<<16);
}
fn vh_quad(a,b,c,d,p,stride,u,v) {
    vh_pair(p,vh_luma(a));vh_pair(p+2,vh_luma(b));
    vh_pair(p+stride,vh_luma(c));vh_pair(p+stride+2,vh_luma(d));
    let chroma=vh_chroma(a,b,c,d);vh_pair(u,chroma&65535);vh_pair(v,chroma>>16);
    return 1;
}
