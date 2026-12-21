import "../../../lib/gpu.flex";
import "lattice.flex";
// Three strata of 64 samples: sun, planet disk, cosine hemisphere.
// Store R,G,A and incident irradiance (Q12) for the next gather.
fn kernel(index,input,output,count) {
    let cell=index>>12;let uv=index&4095;
    let i=0;let sun=0;let planet=0;let ambient=0;
    while i<64 {
        let p=input+(i*4096+uv)*8;
        if rt_target(cell,load64(p))<0 {sun=sun+1;}
        if rt_target(cell,load64(p+2097152))<0 {planet=planet+1;}
        if rt_target(cell,load64(p+4194304))<0 {ambient=ambient+1;}
        i=i+1;
    }
    let cosine=load64(gpu_launch_word(0)+uv*8);
    let energy=(sun*(cosine&65535)+planet*(cosine>>16)+32)>>6;
    store64(output+index*8,sun|(ambient<<8)|(planet<<16)|(energy<<24));
    return 0;
}
fn main(){return 78;}
