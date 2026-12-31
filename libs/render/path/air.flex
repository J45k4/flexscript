import "intersect.flex";
// Single scattering along the camera segment in the retained renderer.
// One stratified free-space sample per path, tested all the way to the
// sun against the same geometry and alpha masks as the surface lighting.
fn air_extinction(t) {
    // exp(-t) in Q16, via a short-range reciprocal and repeated squaring.
    let a=pt_div16(65536,65536+(pt_min(786432,t)>>8));let i=0;
    while i<8 {a=(a*a+32768)>>16;i=i+1;}
    return a;
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;
    if !load64(p+64) || !load64(p+48) {return 0;}
    let w=gpu_launch_word(2);let lens=load64(w+248);let l=load64(w+384);
    let density=load64(lens+184);let g=load64(lens+192);
    let distance=load64(p+72)&4294967295;let optical=pt_mul(distance,density);
    let trans=air_extinction(optical);
    store64(p+48,film_scale(load64(p+48),(trans+8)>>4));
    let t=(pt_rand(pt_pixel(index)+6151)+gpu_launch_word(3)*40503)&65535;
    let q=output+index*64;let d=pt_mul(distance,t);
    pt_store(q,load64(p)+pt_mul(load64(p+24),d),load64(p+8)+pt_mul(load64(p+32),d),
             load64(p+16)+pt_mul(load64(p+40),d));
    let x=load64(l+8);let y=load64(l+16);let z=load64(l+24);
    pt_store(q+24,x,y,z);store64(q+56,load64(l+32));
    if !pt_trace(q,536870912,1) {
        let v=pt_max(65,65536+pt_mul(g,g)-2*pt_mul(g,pt_dot(p+24,x,y,z)));
        let phase=pt_div16(65536-pt_mul(g,g),4*pt_mul(v,pt_sqrt(v<<16)));
        let weight=pt_mul(optical,air_extinction(pt_mul(t,optical)));
        store64(p+56,film_scale(load64(q+56),pt_mul(load64(l+40),pt_mul(weight,phase))));
    }
    return 0;
}
fn main(){return 78;}
