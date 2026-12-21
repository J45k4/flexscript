import "atmosphere.flex";
// Beer-Lambert transport in a sampled gas volume. Trilinear reconstruction
// of smoke and sensible heat. Packed interpolation keeps the lanes separate.
fn pt_gas_lerp(a,b,k) {
    return (((a&65535)*(4096-k)+(b&65535)*k)>>12)|
        (((((a>>16)&65535)*(4096-k)+((b>>16)&65535)*k)>>12)<<16);
}
fn pt_gas_slice(p,stride,u,v) {
    return pt_gas_lerp(pt_gas_lerp(load64(p),load64(p+8),u),pt_gas_lerp(load64(p+stride),load64(p+stride+8),u),v);
}
fn pt_gas(w,x,y,z) {
    let n=load64(w+320);let ghost=load64(w+464);let width=n+2*ghost;
    let end=(n-1)*4096-1;
    x=pt_clamp(x-2048,0,end);y=pt_clamp(y-2048,0,end);z=pt_clamp(z-2048,0,end);
    let p=load64(w+328)+8*((x>>12)+ghost+width*((y>>12)+ghost+width*((z>>12)+ghost)));
    let u=x&4095;let v=y&4095;
    return pt_gas_lerp(pt_gas_slice(p,width*8,u,v),pt_gas_slice(p+width*width*8,width*8,u,v),z&4095);
}
fn pt_grid_position(w,p,k) {
    if !load64(w+120) {return load64(p+k)-load64(w+288+k);}
    return pt_dot(load64(w+120)+3*k,load64(p)-load64(w+288),load64(p+8)-load64(w+296),load64(p+16)-load64(w+304));
}
fn pt_grid_direction(w,p,k) {
    if !load64(w+120) {return load64(p+24+k);}
    return pt_dot(load64(w+120)+3*k,load64(p+24),load64(p+32),load64(p+40));
}
fn pt_vol_axis(w,p,k,d,scale) {
    return pt_mul(pt_grid_position(w,p,k)+pt_mul(pt_grid_direction(w,p,k),d),scale);
}
// A clipped interval packed as near | far<<32. Both light and
// camera paths use the same domain and Beer-Lambert coefficient.
fn pt_volume_segment(w,p,far) {
    let near=0;
    let length=load64(w+312);let k=0;
    while k<24 {
        let start= -pt_grid_position(w,p,k);let dir=pt_grid_direction(w,p,k);
        if !dir {if start>0 || start+length<0 {return 0;}}
        else {
            let a=pt_div16(start,dir);let b=pt_div16(start+length,dir);
            near=pt_max(near,pt_min(a,b));far=pt_min(far,pt_max(a,b));
        }
        k=k+8;
    }
    if near>=far {return 0;}
    return near|(far<<32);
}
fn pt_gas_opacity(f,density,n,step) {
    let tau=pt_ratio((f&65535)*density>>12,n);
    return 4096-pt_exp((tau*step)>>12);
}
