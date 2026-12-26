import "display.flex";
import "../path/density.flex";

// Only visible effects enable this pass. Composite in linear light and use
// the nearest rasterized depth to stop the ray. Pick IDs stay on geometry.
fn rz_inside(p,x,y) {
    return x>=load64(p) && x<=load64(p+8) && y>=load64(p+16) && y<=load64(p+24);
}
fn rz_jet(w,e,dx,dy,dz,limit) {
    let x=load64(e)-load64(w);let y=load64(e+8)-load64(w+8);let z=load64(e+16)-load64(w+16);
    let l=load64(e+48);let r=load64(e+56);
    let a=(x*dx+y*dy+z*dz)>>16;let b=pt_dot(e+24,x,y,z);
    let cosine=pt_dot(e+24,dx,dy,dz);
    let s=pt_clamp(pt_div16(pt_mul(a,cosine)-b,pt_max(32,65536-pt_mul(cosine,cosine))),0,l);
    let t=a+pt_mul(cosine,s);
    if t<64 || t>=limit || s>=l {return 0;}
    x=x+pt_mul(s,load64(e+24))-pt_mul(t,dx);
    y=y+pt_mul(s,load64(e+32))-pt_mul(t,dy);
    z=z+pt_mul(s,load64(e+40))-pt_mul(t,dz);
    let square=x*x+y*y+z*z;
    if square>=r*r*16 {return 0;}
    let v=pt_div16(pt_sqrt(square),r)>>4;let f=v*v>>12;
    let taper=4096-(pt_div16(s,l)>>4);
    let core=pt_exp(f*5)*7+pt_exp(f*23)*7;
    let halo=pt_exp(f)*2;
    let pulse=3000+(pt_noise(s*2,1200)>>1);
    let weight=((core*pulse>>12)+halo)*taper*taper>>24;
    return film_scale(load64(e+64),weight);
}
fn rz_slab(length,start,d,range) {
    let end=start+length;
    if !d {if start>0 || end<0 {return 0;}return range;}
    let a=pt_div16(start,d);let b=pt_div16(end,d);
    let near=pt_max(range&4294967295,pt_min(a,b));
    let far=pt_min(range>>32,pt_max(a,b));
    if near>=far {return 0;}
    return rz_pair(near,far);
}
fn rz_gas(w,dx,dy,dz,limit,color) {
    let length=load64(w+312);let n=load64(w+320);
    let x=load64(w)-load64(w+288);let y=load64(w+8)-load64(w+296);let z=load64(w+16)-load64(w+304);
    let m=load64(w+120);
    if m {
        let a=pt_dot(m,x,y,z);let b=pt_dot(m+24,x,y,z);
        z=pt_dot(m+48,x,y,z);x=a;y=b;
        a=pt_dot(m,dx,dy,dz);b=pt_dot(m+24,dx,dy,dz);
        dz=pt_dot(m+48,dx,dy,dz);dx=a;dy=b;
    }
    let range=rz_slab(length,-x,dx,rz_pair(64,limit));if !range {return color;}
    range=rz_slab(length,-y,dy,range);if !range {return color;}
    range=rz_slab(length,-z,dz,range);if !range {return color;}
    let scale=pt_div16(n*4096,length);
    let near=range&4294967295;let far=range>>32;
    // Keep a midpoint rule for small grids. The cinematic volume can have
    // much finer detail, so sample up to 32 intervals on visible rays.
    let samples=pt_min(n,16);
    if load64(w+504) {samples=pt_clamp((pt_mul(far-near,scale)+3071)/3072,1,32);}
    let dt=pt_max(1,pt_ratio(far-near+samples-1,samples));
    let trans=4096;let sum=0;let t=near;let j=0;
    while t<far && trans>32 && j<samples {
        let interval=pt_min(far-t,dt);let d=t+(interval>>1);
        let u=pt_mul(x+pt_mul(dx,d),scale);let v=pt_mul(y+pt_mul(dy,d),scale);let k=pt_mul(z+pt_mul(dz,d),scale);
        let f=pt_gas(w,u,v,k);
        if f {
            f=pt_detail(w,f,u,v,k,n);
            let step=pt_mul(interval,scale);
            let opacity=pt_gas_opacity(f,load64(w+472),n,step);
            let gain=pt_ratio(load64(w+480)*step>>6,n);
            let c=pt_transfer(f,opacity,gain);
            sum=film_sum(sum,film_scale(c,trans));trans=trans*(4096-opacity)>>12;
        }
        t=t+dt;j=j+1;
    }
    return film_sum(sum,film_scale(color,trans));
}
fn rz_composite(w,x,y,hit,color) {
    let mask=0;let j=0;let jets=load64(w+496);
    while j<load64(w+488) {
        if rz_inside(jets+j*104+72,x,y) {mask=mask|(1<<j);}j=j+1;
    }
    let gas=load64(w+320) && rz_inside(w+576,x,y);
    if !mask && !gas {return color;}
    let uv=rz_film_pair(w,2*x+1-gpu_launch_word(0),gpu_launch_word(1)-2*y-1);let u=rz_x(uv);let v=rz_y(uv);
    let dx=pt_eye(w,u,v,0);let dy=pt_eye(w,u,v,8);let dz=pt_eye(w,u,v,16);
    let s=pt_norm(dx,dy,dz);dx=pt_unit(dx,s);dy=pt_unit(dy,s);dz=pt_unit(dz,s);
    let limit=536870912;
    if hit {limit=pt_min(limit,pt_int(gpu_f32_rcp_approx(gpu_f32_mul(hit>>32,s))));}
    while mask {
        if mask&1 {color=film_sum(color,rz_jet(w,jets,dx,dy,dz,limit));}
        jets=jets+104;mask=mask>>1;
    }
    if gas {color=rz_gas(w,dx,dy,dz,limit,color);}
    return color;
}
fn kernel(index,input,output,count) {
    let x=gpu_block_x()*8+(gpu_thread_x()&7);let y=gpu_block_y()*8+(gpu_thread_x()>>3);
    if x>=gpu_launch_word(0) || y>=gpu_launch_word(1) {return 0;}
    let w=gpu_launch_word(2);let i=y*gpu_launch_word(0)+x;
    let c=rz_composite(w,x,y,load64(input+i*8),load64(load64(w+568)+i*8));
    if gpu_launch_word(6) {store64(gpu_launch_word(6)+i*8,c);}
    gpu_store_u32(output+i*4,rz_rgba(c));return 0;
}
fn main(){return 78;}
