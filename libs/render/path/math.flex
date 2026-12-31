import "../rdna_film/common.flex";
// Retained stills can render a crop of a larger sensor. Use full sensor
// coordinates for every random sequence, including denoiser guard pixels.
fn pt_pixel(index) {
    if !(gpu_launch_word(7)&128) {return index;}
    let crop=load64(gpu_launch_word(2)+248)+112;let stride=gpu_launch_word(0);
    return index%stride+load64(crop+16)+(index/stride+load64(crop+24))*load64(crop);
}
// GPU geometry is Q16. Small signed integers convert exactly using the
// mantissa at 1.5*2^23. Split world coordinates before conversion.
fn pt_small(x) {return gpu_f32_sub(0x4b400000+x,0x4b400000);}
fn pt_float(x) {return gpu_f32_add(gpu_f32_mul(pt_small(x>>16),0x47800000),pt_small(x&65535));}
fn pt_round(f) {return gpu_f32_add(f,0x4b400000)-0x4b400000;}
fn pt_int(f) {
    let e=((f>>23)&255)-127;
    if e<0 {return 0;}
    let v=(f&8388607)|8388608;
    if e>31 {v=4294967295;}
    else if e>=23 {v=v<<(e-23);}
    else {v=v>>(23-e);}
    if f&2147483648 {return -v;}return v;
}
fn pt_min(a,b) {if a<b {return a;}return b;}
fn pt_max(a,b) {if a>b {return a;}return b;}
fn pt_clamp(x,lo,hi) {return pt_max(lo,pt_min(hi,x));}
fn pt_ratio(x,y) {
    if !y {return 0;}
    return pt_int(gpu_f32_mul(pt_float(x),gpu_f32_rcp_approx(pt_float(y))));
}
fn pt_div16(x,y) {
    if !y {return 0;}
    return pt_int(gpu_f32_mul(gpu_f32_mul(pt_float(x),0x47800000),gpu_f32_rcp_approx(pt_float(y))));
}
fn pt_mul(a,b) {return (a*b)>>16;}
fn pt_dot(p,x,y,z) {return (load64(p)*x+load64(p+8)*y+load64(p+16)*z)>>16;}
fn pt_axis(p,x,y,z) {return (load64(p)*x+load64(p+24)*y+load64(p+48)*z)>>16;}
fn pt_sq(f) {return gpu_f32_mul(f,f);}
fn pt_sq3(x,y,z) {return gpu_f32_add(pt_sq(pt_float(x)),gpu_f32_add(pt_sq(pt_float(y)),pt_sq(pt_float(z))));}
fn pt_len(x,y,z) {
    if !(x|y|z) {return 0;}
    return pt_int(gpu_f32_rcp_approx(gpu_f32_rsqrt_approx(pt_sq3(x,y,z))));
}
fn pt_norm(x,y,z) {return gpu_f32_mul(gpu_f32_rsqrt_approx(pt_sq3(x,y,z)),0x47800000);}
fn pt_unit(x,s) {return pt_round(gpu_f32_mul(pt_float(x),s));}
fn pt_store(p,x,y,z) {store64(p,x);store64(p+8,y);store64(p+16,z);return 0;}
fn pt_normalize(p,x,y,z) {
    if !(x|y|z) {return pt_store(p,0,65536,0);}
    let s=pt_norm(x,y,z);
    return pt_store(p,pt_unit(x,s),pt_unit(y,s),pt_unit(z,s));
}
fn pt_sqrt(v) {
    if v<=0 {return 0;}
    let k=0;
    while v>2147483647 {v=v>>2;k=k+1;}
    return pt_int(gpu_f32_rcp_approx(gpu_f32_rsqrt_approx(pt_float(v))))<<k;
}
fn pt_product(a,b) {
    return film_pack(((a&65535)*(b&65535))>>12,(((a>>16)&65535)*((b>>16)&65535))>>12,((a>>32)*(b>>32))>>12);
}
fn pt_mix(a,b,k) {return film_sum(film_scale(a,4096-k),film_scale(b,k));}
fn pt_hash(x) {
    let v=(x*747796405+2891336453)&4294967295;
    v=((v^(v>>16))*277803737)&4294967295;
    return (v^(v>>15))&4294967295;
}
fn pt_rand(x) {return pt_hash(x)&65535;}
fn pt_local(o,ray,k) {
    return pt_dot(o+64+3*k,load64(ray)-load64(o+40),load64(ray+8)-load64(o+48),load64(ray+16)-load64(o+56));
}
fn pt_direction(o,ray,k) {return pt_dot(o+64+3*k,load64(ray+24),load64(ray+32),load64(ray+40));}
fn pt_eye(cam,u,v,k) {return load64(cam+72+k)+((load64(cam+24+k)*u+load64(cam+48+k)*v)>>16);}
// The low byte identifies the path's wavelength (0 means RGB), and
// bits 8..23 hold the current subsurface medium, if any.
fn pt_band(p) {
    let id=load64(p+152)&255;
    if !id {return 0;}
    return load64(gpu_launch_word(2)+400)+65536+(id-1)*40;
}
fn pt_spectrum(p,c) {
    let band=pt_band(p);
    if !band {return c;}
    let b=load64(band);
    let value=((b&65535)*(c&65535)+((b>>16)&65535)*((c>>16)&65535)+(b>>32)*(c>>32)+2048)>>12;
    return value*4295032833;
}

// The current hit's material factors share the upper 39 bits of the
// wavelength/medium word. They never alter the scene material itself.
fn pt_metal(p) {return (load64(p+152)>>24)&8191;}
fn pt_transmission(p) {return (load64(p+128)>>48)&8191;}
// Share the lobe draw between photon deposition and scattering. In
// particular, the photon has to continue through tinted and mapped glass
// whenever the following scatter pass samples its dielectric branch.
fn pt_scatter_seed(index) {return pt_hash(pt_pixel(index)+gpu_launch_word(3)*349673+gpu_launch_word(4)*159733);}
fn pt_glass_event(p,seed) {return film_hash(seed+21)<pt_transmission(p);}
fn pt_dielectric_f0(ior) {
    if ior==6144 {return 164;}
    let ratio=pt_div16(ior-4096,ior+4096);
    return (ratio*ratio+524288)>>20;
}
fn pt_rough(p) {return (load64(p+152)>>37)&8191;}
fn pt_occlusion(p) {return (load64(p+152)>>50)&8191;}
