import "brdf.flex";
// One photon per work item. Stratify the squared radial coordinate of a
// disk for a sun, or solid angle for a point emitter outside the target.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let w=gpu_launch_word(2);let cfg=load64(w+248);
    let p=output+160*index;
    let light=load64(w+384)+load64(cfg+104)*80;
    let x=load64(cfg+48);let y=load64(cfg+56);let z=load64(cfg+64);
    let lx=load64(light+8);let ly=load64(light+16);let lz=load64(light+24);
    let extent=load64(cfg+72);
    let seed=pt_hash(index+6579);
    let u=((index*2+1)*32768)/count;
    if load64(light) {
        let v=pt_norm(x-lx,y-ly,z-lz);
        let edge=gpu_launch_word(5);
        let cosine=65536-pt_mul(u,65536-edge);
        pt_store(p,lx,ly,lz);
        if edge<0 {pt_cone(p+24,0,0,65536,cosine,seed);}
        else {pt_cone(p+24,pt_unit(x-lx,v),pt_unit(y-ly,v),pt_unit(z-lz,v),cosine,seed);}
    }else {
        let cone=pt_solid_angle(load64(light+48));
        let polar=65536-((cone*pt_rand(seed+124))>>17);
        pt_cone(p+24,-lx,-ly,-lz,polar,seed>>16);
        let a=load64(p+24);let b=load64(p+32);let c=load64(p+40);
        pt_cone(p,a,b,c,0,seed);
        let r=pt_mul(extent,pt_sqrt(u<<16));
        pt_store(p,x+pt_mul(load64(p),r)-pt_mul(a,extent+64),
                   y+pt_mul(load64(p+8),r)-pt_mul(b,extent+64),
                   z+pt_mul(load64(p+16),r)-pt_mul(c,extent+64));
    }
    let band=0;
    if load64(cfg+32) {band=1+((index*7)&15);}
    store64(p+152,band);store64(p+48,pt_spectrum(p,load64(light+32)));
    store64(p+56,0);store64(p+64,0);store64(p+104,0);store64(p+144,0);
    store64(input+64*index+8,0);return 0;
}
fn main(){return 78;}
