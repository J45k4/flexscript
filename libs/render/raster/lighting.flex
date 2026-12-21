import "refraction.flex";
fn rz_factors() {return gpu_shared_load64(gpu_thread_x()*8+2560);}
fn rz_metal() {return rz_factors()&8191;}
fn rz_rough() {return (rz_factors()>>13)&8191;}
fn rz_transmission(m) {
    if load64(m+72)<0 {return (gpu_shared_load64(gpu_thread_x()*8+3072)>>48)&8191;}
    return load64(m+32);
}

// Pack a unit vector into three signed lanes to keep helper arguments small.
fn rz_direction(x,y,z) {return (x&2097151)|((y&2097151)<<21)|(z<<42);}
fn rz_reflectance(m,base) {
    let k=pt_dielectric_f0(load64(m+40));
    // A material can also specify HDR emission. Bound only its reflectance.
    let f=pt_min(base&65535,4096)|(pt_min((base>>16)&65535,4096)<<16)|(pt_min(base>>32,4096)<<32);
    return rz_mix(k*0x100010001,f,rz_metal());
}
fn rz_fresnel(f0,cosine) {
    let a=4096-(cosine>>4);let b=(a*a)>>12;
    return rz_mix(f0,0x100010001000,((b*b>>12)*a)>>12);
}
fn rz_unit_float(q) {return gpu_f32_mul(pt_small(q),0x37800000);}
fn rz_smith(n,a2,b) {
    let x=gpu_f32_fma(b,gpu_f32_mul(n,n),a2);
    return gpu_f32_add(n,gpu_f32_mul(x,gpu_f32_rsqrt_approx(x)));
}
// GGX distribution times the separable Smith visibility and N.L. The
// factors of 4 and N.V cancel. Keep the denominator in FP32 to avoid
// rounding the individual geometry and roughness terms to zero at grazing.
fn rz_spec(m,nl,nv,nh) {
    let r=rz_rough();let a=r*r>>8;
    let a2=rz_unit_float(pt_max(96,pt_mul(a,a)));
    let b=gpu_f32_sub(0x3f800000,a2);
    let l=rz_unit_float(nl);let v=rz_unit_float(nv);let h=rz_unit_float(nh);
    let d=gpu_f32_sub(0x3f800000,gpu_f32_mul(b,gpu_f32_mul(h,h)));
    let g=gpu_f32_mul(rz_smith(l,a2,b),rz_smith(v,a2,b));
    let den=gpu_f32_mul(g,gpu_f32_mul(d,d));
    let num=gpu_f32_mul(0x45800000,gpu_f32_mul(l,a2));
    return pt_round(pt_min(0x4a7ffffc,gpu_f32_mul(num,gpu_f32_rcp_approx(den))));
}
fn rz_light(l,m,base,f0,x,y,z,n,v,nv) {
    let nx=(n<<43)>>43;let ny=(n<<22)>>43;let nz=n>>42;
    let vx=(v<<43)>>43;let vy=(v<<22)>>43;let vz=v>>42;
    let a=load64(l+8);let b=load64(l+16);let c=load64(l+24);
    let power=load64(l+40);
    if load64(l) {
        a=a-x;b=b-y;c=c-z;
        if !(a|b|c) {return 0;}
        let d2=pt_sq3(a,b,c);
        let s=gpu_f32_mul(gpu_f32_rsqrt_approx(d2),0x47800000);
        a=pt_unit(a,s);b=pt_unit(b,s);c=pt_unit(c,s);
        let min2=pt_sq(pt_float(pt_max(2048,load64(l+48))));
        let inv=gpu_f32_rcp_approx(pt_max(min2,d2));
        power=pt_int(gpu_f32_mul(gpu_f32_mul(pt_float(power),0x4f800000),inv));
    }
    let nl=pt_clamp((nx*a+ny*b+nz*c)>>16,0,65536);
    if !nl || !power {return 0;}
    let hx=a+vx;let hy=b+vy;let hz=c+vz;
    let len2=gpu_f32_add(pt_sq(pt_small(hx)),gpu_f32_add(pt_sq(pt_small(hy)),pt_sq(pt_small(hz))));
    if !len2 {return 0;}
    let inv=gpu_f32_mul(gpu_f32_rsqrt_approx(len2),0x47800000);
    let nh=pt_clamp(pt_round(gpu_f32_mul(pt_small((nx*hx+ny*hy+nz*hz)>>16),inv)),0,65536);
    let vh=pt_clamp(pt_round(gpu_f32_mul(pt_small((vx*hx+vy*hy+vz*hz)>>16),inv)),0,65536);
    let f=rz_fresnel(f0,vh);
    if load64(m+40)==4096 && !rz_metal() {f=0;}
    let spec=film_scale(f,rz_spec(m,nl,nv,nh));
    let k=pt_mul(nl,4096-rz_metal())*(4096-rz_transmission(m))>>12;
    let diff=film_scale(pt_product(base,0x100010001000-f),k);
    return film_scale(pt_product(load64(l+32),film_sum(spec,diff)),power);
}
fn rz_glass(w,m,n,v,nv,layer) {
    // Refract through the visible surface and sample the opaque scene.
    if layer && load64(m+40)==4096 {
        let x=gpu_block_x()*8+(gpu_thread_x()&7);let y=gpu_block_y()*8+(gpu_thread_x()>>3);
        return load64(layer+((gpu_launch_word(1)+y)*gpu_launch_word(0)+x)*8);
    }
    let nx=(n<<43)>>43;let ny=(n<<22)>>43;let nz=n>>42;
    let vx=(v<<43)>>43;let vy=(v<<22)>>43;let vz=v>>42;
    let eta=pt_div16(4096,load64(m+40));
    let cos=pt_sqrt(4294967296-pt_mul(eta,eta)*(65536-pt_mul(nv,nv)));
    let k=pt_mul(eta,nv)-cos;
    return rz_through(w,layer,pt_mul(k,nx)-pt_mul(eta,vx),pt_mul(k,ny)-pt_mul(eta,vy),pt_mul(k,nz)-pt_mul(eta,vz));
}
fn rz_lighting(w,m,paint,x,y,z,vx,vy,vz,layer) {
    let base=paint&0xffffffffffff;let metal=rz_metal();let trans=rz_transmission(m);
    let p=gpu_thread_x()*8;
    let nx=gpu_shared_load64(p);let ny=gpu_shared_load64(p+512);let nz=gpu_shared_load64(p+1024);
    let nv=(nx*vx+ny*vy+nz*vz)>>16;
    if nv<0 {nx= -nx;ny= -ny;nz= -nz;nv= -nv;}
    nv=pt_clamp(nv,1,65536);
    let n=rz_direction(nx,ny,nz);let v=rz_direction(vx,vy,vz);
    let ambient=rz_environment(w,nx,ny,nz);
    let color=film_scale(pt_product(ambient,base),((4096-metal)*(4096-trans))>>12);
    let f0=rz_reflectance(m,base);let f=rz_fresnel(f0,nv);
    if load64(m+40)==4096 && !metal {f=0;}
    let rx=pt_mul(2*nv,nx)-vx;let ry=pt_mul(2*nv,ny)-vy;let rz=pt_mul(2*nv,nz)-vz;
    let refl=rz_environment(w,rx,ry,rz);
    color=film_sum(color,pt_product(f,rz_mix(refl,ambient,rz_rough())));
    if trans {
        let back=pt_product(base,rz_glass(w,m,n,v,nv,layer));
        color=film_sum(color,film_scale(pt_product(back,0x100010001000-f),trans));
    }
    color=film_scale(color,rz_factors()>>26);
    if paint>>48 {color=film_sum(color,0x09501ca03fe0);}
    if load64(m+72)<0 {color=film_sum(color,gpu_shared_load64(p+3072)&0xffffffffffff);}
    else if load64(m+24) {color=film_sum(color,film_scale(base,load64(m+24)));}
    let i=0;
    while i<load64(w+256) {
        let light=load64(w+384)+i*80;
        color=film_sum(color,rz_light(light,m,base,f0,x,y,z,n,v,nv));
        i=i+1;
    }
    return color;
}
