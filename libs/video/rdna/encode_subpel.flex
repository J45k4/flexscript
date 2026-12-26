// H.264 8.4.2.2.1. The three half-sample planes are horizontal, vertical,
// diagonal. For an odd phase, average the two adjacent integer / half
// samples. Both estimation and final prediction use these same addresses.
fn vgq_first(ref,half,area,s,fx,fy) {
    if !fx {if !fy {return ref;}return half+area;}
    if !fy {return half;}
    if fx==2 || fy==2 {return half+2*area;}
    return half+(fy>>1)*s;
}
fn vgq_second(ref,half,area,s,fx,fy) {
    if !((fx|fy)&1) {return 0;}
    if !fx {return ref+(fy>>1)*s;}
    if !fy {return ref+(fx>>1);}
    if fx==2 {return half+(fy>>1)*s;}
    return half+area+(fx>>1);
}
// Average each of eight byte pairs, rounding up. Drop both the sign
// extension and cross-byte carries from the shifted term.
fn vgq_average(a,b) {return (a|b)-(((a^b)>>1)&0x7f7f7f7f7f7f7f7f);}

// Same packed SAD as avce_me_sad8. The 16-bit lanes hold 256+d, so
// bit eight selects the positive differences before the horizontal sum.
fn vgq_pos(v) {return v&(((v>>8)&0x0001000100010001)*255);}
fn vgq_sad(a,b) {
    let m=0x00ff00ff00ff00ff;let h=0x0100010001000100;
    let even=((a&m)|h)-(b&m);let odd=(((a>>8)&m)|h)-((b>>8)&m);
    let pairs=2*(vgq_pos(even)+vgq_pos(odd)+h)-even-odd;
    return ((pairs*0x0001000100010001)>>48)&65535;
}
fn vgq_sum(sad) {
    let lane=gpu_lane();
    sad=sad+gpu_shuffle(sad,lane^1,4294967295);
    sad=sad+gpu_shuffle(sad,lane^2,4294967295);
    sad=sad+gpu_shuffle(sad,lane^4,4294967295);
    sad=sad+gpu_shuffle(sad,lane^8,4294967295);
    sad=sad+gpu_shuffle(sad,lane^16,4294967295);
    return sad;
}
