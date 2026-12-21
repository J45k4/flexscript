import "sample.flex";
// The plane at lane*8 contains the geometric shading normal (0..1024),
// UV0 (1536,2048), metal/roughness/occlusion (2560), emission RGB and
// transmission in the high lane (3072).
// Each lane owns its seven words. No barrier or workgroup order required.
fn mt_bump(o,extra,bary,c,scale) {
    if !extra || !load64(extra+72) {return 0;}
    let p=gpu_thread_x()*8;
    let nx=gpu_shared_load64(p);let ny=gpu_shared_load64(p+512);let nz=gpu_shared_load64(p+1024);
    let u=mt_interp(extra+48,32,bary);let v=mt_interp(extra+56,32,bary);let w=mt_interp(extra+64,32,bary);
    let x=pt_axis(o+64,u,v,w);let y=pt_axis(o+72,u,v,w);let z=pt_axis(o+80,u,v,w);
    let dot=(x*nx+y*ny+z*nz)>>16;
    x=x-pt_mul(nx,dot);y=y-pt_mul(ny,dot);z=z-pt_mul(nz,dot);
    if !(x|y|z) {return 0;}
    let len=pt_norm(x,y,z);x=pt_unit(x,len);y=pt_unit(y,len);z=pt_unit(z,len);
    let ax=(((c&65535)-2048)*scale)>>12;
    let ay=((((c>>16)&65535)-2048)*scale)>>12;
    let az=((c>>32)&65535)-2048;
    if load64(extra+72)<0 {ay= -ay;}
    u=(x*ax+((ny*z-nz*y)>>16)*ay+nx*az)>>12;
    v=(y*ax+((nz*x-nx*z)>>16)*ay+ny*az)>>12;
    w=(z*ax+((nx*y-ny*x)>>16)*ay+nz*az)>>12;
    if !(u|v|w) {return 0;}
    len=pt_norm(u,v,w);
    gpu_shared_store64(p,pt_unit(u,len));gpu_shared_store64(p+512,pt_unit(v,len));
    gpu_shared_store64(p+1024,pt_unit(w,len));return 1;
}
fn mt_emit(info,k,level) {
    let peak=load64(info+24);
    if !peak {return 0;}
    return pt_min(65535,(load64(info+k)*level+peak/2)/peak);
}
fn mt_material(m,o,attr,bary) {
    let p=gpu_thread_x()*8;let info=load64(m+64);
    let metal=load64(m+8);let rough=load64(m+16);let ambient=4096;
    let base=load64(m);let level=load64(m+24);let transmission=load64(m+32);
    let light=film_pack(mt_emit(info,0,level),mt_emit(info,8,level),mt_emit(info,16,level));
    if !load64(info+24) {light=film_scale(base,level);}
    let extra=mt_extra_ptr(attr);
    let i=0;
    while i<6 {
        let s=info+64+96*i;
        if load64(s) {
            let u=gpu_shared_load64(p+1536);let v=gpu_shared_load64(p+2048);
            if load64(s+40) {
                u=0;v=0;
                if extra {u=mt_interp(extra,16,bary);v=mt_interp(extra+8,16,bary);}
            }
            let tex=mt_fetch(s,u,v)&0xffffffffffff;
            if !i {base=pt_product(base,tex);}
            else if i==1 {
                rough=(rough*((tex>>16)&65535)+2048)>>12;
                metal=(metal*(tex>>32)+2048)>>12;
            }else if i==2 {mt_bump(o,extra,bary,tex,load64(s+32));}
            else if i==3 {ambient=4096-((load64(s+32)*(4096-(tex&65535))+2048)>>12);}
            else if i==4 {light=pt_product(light,tex);}
            else {transmission=(transmission*(tex&65535)+2048)>>12;}
        }
        i=i+1;
    }
    gpu_shared_store64(p+2560,metal|(rough<<13)|(ambient<<26));
    gpu_shared_store64(p+3072,light|(transmission<<48));
    return base;
}
