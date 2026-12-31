import "math.flex";
// BSDF values include N.L and pi. Direction densities include pi as well,
// so their ratio remains unchanged. Colour and densities use 12 fraction bits.
fn pt_fifth(a) {let b=a*a>>12;return (b*b>>12)*a>>12;}
fn pt_fresnel(c,base,metal,ior) {
    let edge=pt_fifth(4096-pt_clamp(c>>4,0,4096));
    let reflect=film_pack(pt_min(4096,base&65535),pt_min(4096,(base>>16)&65535),pt_min(4096,base>>32));
    let f0=pt_mix(pt_dielectric_f0(ior)*0x100010001,reflect,metal);
    return pt_mix(f0,0x100010001000,edge);
}
fn pt_g1(c,a2) {
    let b=pt_mul(c,c);
    let s=pt_sqrt((b+pt_mul(65536-b,a2))<<16);
    return pt_div16(c*2,pt_max(1,c+s));
}
fn pt_probability(p) {return 1024+((pt_metal(p)*2816)>>12);}
// A glossy top layer can be much narrower than the substrate. Sample it
// directly, giving it more of the draw at grazing angles. The same mixture
// probability must enter the density even for a diffuse draw.
fn pt_coat_probability(p,coat) {
    let nv=pt_clamp(film_abs(load64(p+120))>>4,0,4096);
    return (coat*(400+(pt_fifth(4096-nv)>>1)))>>12;
}
// A designated planar reflector adds a smooth layer to the surface.
// Match the receiver and Fresnel weight of the viewport, tracing the
// reflected ray against the full scene instead of sampling a second view.
fn pt_mirror(p) {
    if !(gpu_launch_word(7)&128) || gpu_launch_word(4) || load64(p+88)<65470 {return 0;}
    let m=load64(p+104);let strength=load64(m+80)>>16;
    if !strength || film_abs(load64(p+8)-load64(load64(m+64)+56))>98 {return 0;}
    let f=pt_fresnel(film_abs(load64(p+120)),load64(p+112),pt_metal(p),load64(m+40))&65535;
    return (strength*(942+((3154*f)>>12)))>>12;
}
fn pt_alpha2(p) {
    let r=pt_rough(p);let a=r*r>>8;
    return pt_max(16,pt_mul(a,a));
}
fn pt_d(noh,a2) {
    let d=65536-pt_mul(pt_mul(noh,noh),65536-a2);
    return pt_min(16777216,pt_div16(a2*4096,pt_max(1,d*d)));
}
// Retained brushed finishes carry the mesh UV tangent in the mapped
// attribute extension. Keep the isotropic proposal PDF for the sampled
// half-vector, evaluating the elliptical distribution at that direction.
fn pt_brushed(p,code,x,y,z,nh,a2,plain) {
    let o=load64(p+64);
    let attr=load64(o+232)+((load64(p+72)>>48)&65535)*128;
    let offset=load64(attr+120)>>16;
    if !offset || !load64(attr+offset+72) {return plain;}
    let t=attr+offset+48;let a=load64(t);let b=load64(t+8);let c=load64(t+16);
    let u=pt_axis(o+64,a,b,c);let v=pt_axis(o+72,a,b,c);let w=pt_axis(o+80,a,b,c);
    let proj=pt_dot(p+80,u,v,w);
    u=u-pt_mul(proj,load64(p+80));v=v-pt_mul(proj,load64(p+88));w=w-pt_mul(proj,load64(p+96));
    if !(u|v|w) {return plain;}
    let inv=pt_norm(u,v,w);
    let du=(pt_unit(u,inv)*x+pt_unit(v,inv)*y+pt_unit(w,inv)*z)>>16;
    let radial=65536-pt_mul(nh,nh);let su=pt_min(radial,pt_mul(du,du));
    if code>1000 {code=code-1000;su=radial-su;}
    let aspect=65536-code*58982/1000;
    let den=pt_mul(a2,65536-radial)+pt_mul(su,aspect)+pt_div16(radial-su,aspect);
    return pt_min(16777216,pt_div16(a2*4096,pt_max(1,den*den)));
}
fn pt_evaluate(p,x,y,z,divide) {
    let n=p+80;let m=load64(p+104);let base=load64(p+112);
    let nl=pt_clamp(pt_dot(n,x,y,z),0,65536);
    store64(p+136,0);
    if !nl {return 0;}
    let nv=pt_clamp(film_abs(load64(p+120)),1,65536);
    let a=x-load64(p+24);let b=y-load64(p+32);let c=z-load64(p+40);
    if !(a|b|c) {return 0;}
    let inv=pt_norm(a,b,c);a=pt_unit(a,inv);b=pt_unit(b,inv);c=pt_unit(c,inv);
    let noh=pt_clamp(pt_dot(n,a,b,c),0,65536);
    let voh=pt_clamp((x*a+y*b+z*c)>>16,1,65536);
    let metal=pt_metal(p);
    let f=pt_fresnel(voh,base,metal,load64(m+40));
    let a2=pt_alpha2(p);let d=pt_d(noh,a2);
    let g=pt_mul(pt_g1(nv,a2),pt_g1(nl,a2));
    let distribution=d;let coat=0;
    if gpu_launch_word(7)&128 {
        let finish=load64(m+56);coat=finish&65535;
        if finish>>16 {distribution=pt_brushed(p,finish>>16,a,b,c,noh,a2,d);}
    }
    let spec=(distribution*pt_div16(g,nv))>>18;
    let lambert=(nl*(4096-metal))>>16;
    let prob=pt_probability(p);
    let jacobian=pt_div16(noh,voh);
    let reflection=pt_min(16777216,(d*jacobian)>>18);
    let pdf=(reflection*prob+((4096-prob)*nl>>4))>>12;
    let coat_d=0;
    if coat {
        let pick=pt_coat_probability(p,coat);
        coat_d=pt_d(noh,19);
        let glossy=pt_min(16777216,(coat_d*jacobian)>>18);
        pdf=(glossy*pick+pdf*(4096-pick))>>12;
    }
    store64(p+136,pdf);
    // A very narrow lobe can be much brighter than a packed channel.
    // Divide by the PDF while both quantities still have full range.
    if divide {
        if !pdf {return 0;}
        spec=pt_div16(spec,pdf)>>4;lambert=pt_div16(lambert,pdf)>>4;
    }
    let diff=film_scale(pt_product(0x100010001000-f,base),lambert);
    let result=film_sum(film_scale(f,spec),diff);
    if coat {
        let layer=coat_d*pt_div16(pt_mul(pt_g1(nv,19),pt_g1(nl,19)),nv)>>18;
        if divide {layer=pt_div16(layer,pdf)>>4;}
        let edge=164+((3932*pt_fifth(4096-(voh>>4)))>>12);
        let weight=(coat*edge)>>12;
        result=film_sum(film_scale(result,4096-weight),film_scale(0x100010001000,layer*weight>>12));
    }
    return result;
}
// Build a tangent frame around a unit vector using a stable pole choice.
// sin/cos pairs are stored once in the device lookup table.
fn pt_cone(dst,nx,ny,nz,cosine,angle) {
    let table=load64(gpu_launch_word(2)+400)+((angle&4095)*16);
    let sine=pt_sqrt(4294967296-cosine*cosine);
    let u=pt_mul(sine,load64(table));let v=pt_mul(sine,load64(table+8));
    let sign=1;if nz<0 {sign= -1;}
    let h=pt_div16(65536,65536+film_abs(nz));
    let k=pt_mul(h,pt_mul(u,nx)+pt_mul(v,ny));
    pt_normalize(dst,u-pt_mul(nx,k)+pt_mul(nx,cosine),
        v-pt_mul(ny,k)+pt_mul(ny,cosine),
        pt_mul(nz,cosine)-sign*(pt_mul(nx,u)+pt_mul(ny,v)));
    return 0;
}
fn pt_spawn(q,p,sign) {
    let step=sign*18;
    pt_store(q,load64(p)+pt_mul(load64(p+80),step),load64(p+8)+pt_mul(load64(p+88),step),load64(p+16)+pt_mul(load64(p+96),step));
    return 0;
}
fn pt_solid_angle(radius) {
    // Solid angle divided by pi. Use a rationalized difference near zero.
    let c=pt_sqrt(4294967296-radius*radius);
    return pt_max(1,pt_ratio(radius*radius>>1,(65536+c)>>2));
}
fn pt_power_weight(a,b) {
    let hi=pt_max(a,b);
    while hi>29000 {a=a>>1;b=b>>1;hi=hi>>1;}
    if !a {return 0;}
    return pt_div16(a*a,a*a+b*b)>>4;
}

fn pt_brdf(p,x,y,z) {return pt_evaluate(p,x,y,z,0);}
