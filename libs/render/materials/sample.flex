import "../path/math.flex";
// Positive material widths select a simple repeat texture. Coverage is
// separate from RGB. Feeding it to pt_product would saturate the blue lane.
fn mt_texture(m,u,v) {
    let tex=load64(m+64);
    if !tex {return load64(m);}
    let w=load64(m+72);let h=load64(m+80);
    let x=((u&65535)*w)>>16;let y=((v&65535)*h)>>16;
    return pt_product(load64(m),load64(tex+(y*w+x)*8)&0xffffffffffff);
}

// Shared glTF sampler for ray hits, alpha tests and rasterized fragments.
// Interpolate two Q12 lanes at a time with a full 32-bit product per lane.
fn mt_lerp(a,b,t) {
    let mask=0xffff0000ffff;
    let lo=(a&mask)*(4096-t)+(b&mask)*t+0x80000000800;
    let hi=((a>>16)&mask)*(4096-t)+((b>>16)&mask)*t+0x80000000800;
    return ((lo>>12)&mask)|(((hi>>12)&mask)<<16);
}
fn mt_wrap(u,mode) {
    if mode==33071 {return pt_clamp(u,0,65535);}
    if mode==33648 && (u&65536) {return 65535-(u&65535);}
    return u&65535;
}
fn mt_pixel(i,n,mode) {
    if i<0 {if mode==10497 {return n-1;}return 0;}
    if i>=n {if mode==10497 {return 0;}return n-1;}
    return i;
}
fn mt_uv_component(p,u,v) {
    return load64(p+16)+((load64(p)*u+load64(p+8)*v+32768)>>16);
}
fn mt_fetch(s,u,v) {
    let config=load64(s+24);let ws=config&65535;let wt=(config>>16)&65535;
    let width=load64(s+8);let height=load64(s+16);let data=load64(s);
    let x=mt_wrap(mt_uv_component(s+48,u,v),ws)*width;
    let y=mt_wrap(mt_uv_component(s+72,u,v),wt)*height;
    if config>>32==9728 || (width==1 && height==1) {
        return load64(data+8*((y>>16)*width+(x>>16)));
    }
    x=x-32768;y=y-32768;
    let l=mt_pixel(x>>16,width,ws)*8;let r=mt_pixel((x>>16)+1,width,ws)*8;
    let a=data+mt_pixel(y>>16,height,wt)*width*8;let b=data+mt_pixel((y>>16)+1,height,wt)*width*8;
    let t=(x&65535)>>4;
    return mt_lerp(mt_lerp(load64(a+l),load64(a+r),t),mt_lerp(load64(b+l),load64(b+r),t),(y&65535)>>4);
}
fn mt_interp(p,stride,bary) {
    let u=bary&4294967295;let v=bary>>32;
    return (load64(p)*(65536-u-v)+load64(p+stride)*u+load64(p+stride*2)*v)>>16;
}
fn mt_extra_ptr(attr) {
    if !attr {return 0;}
    let offset=load64(attr+120)>>16;
    if !offset {return 0;}
    return attr+offset;
}
fn mt_keep(m,attr,bary,seed) {
    let info=load64(m+64);let a=load64(info+32);
    let s=info+64;
    // Retained constant-opacity surfaces explicitly ignore texture alpha.
    if load64(s) && !(load64(m+80)&8) {
        let p=attr+72;
        if load64(s+40) {p=mt_extra_ptr(attr);}
        let u=0;let v=0;
        if p {u=mt_interp(p,16,bary);v=mt_interp(p+8,16,bary);}
        a=(a*(mt_fetch(s,u,v)>>48)+2048)>>12;
    }
    if load64(m+80)&1 {return a>=load64(info+40);}
    // Stochastic coverage for BLEND. Path samples converge to alpha over
    // the background, and a single-sample viewport displays a stable dither.
    return a>film_hash(seed);
}
