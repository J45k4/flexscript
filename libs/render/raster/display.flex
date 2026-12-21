import "common.flex";
fn rz_rgba(c) {
    let curve=gpu_launch_word(7);
    return load8(curve+(c&65535))|(load8(curve+((c>>16)&65535))<<8)|(load8(curve+(c>>32))<<16)|0xff000000;
}
fn rz_angle(y,x) {
    let a=film_abs(x);let b=film_abs(y);
    let t=pt_div16(pt_min(a,b),pt_max(a,b))>>4;
    let r=(t*(8192+((2848*(4096-t))>>12)))>>12;
    if b>a {r=16384-r;}if x<0 {r=32768-r;}if y<0 {r= -r;}return r;
}
// Convex Q12 interpolation cannot overflow the input channel range.
fn rz_mix(a,b,t) {
    let s=4096-t;
    let r=((a&65535)*s+(b&65535)*t)>>12;
    let g=(((a>>16)&65535)*s+((b>>16)&65535)*t)>>12;
    let blue=((a>>32)*s+(b>>32)*t)>>12;
    return r|(g<<16)|(blue<<32);
}
fn rz_environment(w,x,y,z) {
    let base=load64(w+264);
    if load64(w+336) {
        let u=(rz_angle(z,x)+32768)&65535;
        let v=pt_clamp(32768-rz_angle(y,pt_len(x,0,z))*2,0,65535);
        let width=load64(w+344);let height=load64(w+352);
        let k=(u*width>>16)+(v*height>>16)*width;
        return pt_product(base,load64(load64(w+336)+k*8));
    }
    if load64(w+272)==1 {
        let a=pt_clamp((y+12000)>>4,0,4096);
        let c=rz_mix(0x0d200df01000,0x0e8007300370,a);
        if y< -12000 {c=rz_mix(c,0x00b000d00100,pt_clamp((-12000-y)>>3,0,4096));}
        return pt_product(c,base);
    }
    if load64(w+272)==2 {return pt_product(base,0x0190010000a0);}
    return base;
}
fn rz_output(dst,i,c) {
    let w=gpu_launch_word(2);let layer=load64(w+680);
    if load64(w+568) || (layer && dst==layer+gpu_launch_word(0)*gpu_launch_word(1)*8) {store64(dst+i*8,c);}
    else {gpu_store_u32(dst+i*4,rz_rgba(c));}
    return 0;
}
