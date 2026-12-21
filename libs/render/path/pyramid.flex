import "math.flex";
// Each level halves the resolution and conserves the average radiance.
// On the ascent a tent kernel reconstructs the broad optical scatter.
fn pt_texel(p,w,h,x,y) {
    return load64(p+(pt_clamp(x,0,w-1)+pt_clamp(y,0,h-1)*w)*8);
}
fn pt_up(p,w,h,x,y) {
    let a=(x-1)>>1;let b=(y-1)>>1;
    let u=3072-2048*(x&1);let v=3072-2048*(y&1);
    let c=pt_mix(pt_texel(p,w,h,a,b),pt_texel(p,w,h,a+1,b),u);
    let d=pt_mix(pt_texel(p,w,h,a,b+1),pt_texel(p,w,h,a+1,b+1),u);
    return pt_mix(c,d,v);
}
fn pt_extract(c) {
    let power=((c&65535)+((c>>16)&65535)*2+(c>>32))>>2;
    if power<820 {return 0;}
    return film_scale(c,4096-pt_ratio(3358720,power));
}
