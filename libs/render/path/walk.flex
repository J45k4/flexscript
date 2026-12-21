import "brdf.flex";
import "intersect.flex";
// -ln(u) in Q16. After range reduction |t| <= 1/3 and the remaining
// odd terms of 2*atanh(t) contribute less than one unit in Q16.
fn pt_free_path(u) {
    let v=0;
    while u<32768 {u=u*2;v=v+45426;}
    let t=pt_div16(65536-u,65536+u);
    let b=pt_mul(t,t);let c=pt_mul(b,t);let d=pt_mul(c,b);
    return v+2*(t+c/3+d/5+pt_mul(d,b)/7);
}
// Homogeneous, isotropic random walk inside a closed dielectric. Each
// collision competes with the next actual ray intersection. The ordinary
// dielectric sampler resolves the boundary, including internal reflection.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;
    let medium=(load64(p+152)>>8)&65535;
    if !medium || !load64(p+48) {return 0;}
    let m=load64(gpu_launch_word(2)+360)+medium*96;
    let mean=load64(m+88)>>16;let albedo=pt_spectrum(p,load64(m));
    let seed=pt_hash(index+gpu_launch_word(3)*179293+gpu_launch_word(4)*91273);
    let k=0;
    while load64(p+64) && k<48 {
        seed=pt_hash(seed+9173);
        let dist=pt_max(1,pt_mul(mean,pt_free_path(1+(seed&65535))));
        if dist>=(load64(p+72)&4294967295) {return 0;}
        let power=pt_product(load64(p+48),albedo);
        if k>=5 {
            let peak=pt_max(power&65535,pt_max((power>>16)&65535,power>>32));
            let prob=pt_clamp(peak,820,3891);
            if film_hash(seed+56)>=prob {power=0;}
            else {power=film_scale(power,16777216/prob);}
        }
        store64(p+48,power);
        if !power {store64(p+64,0);return 0;}
        pt_store(p,load64(p)+pt_mul(load64(p+24),dist),load64(p+8)+pt_mul(load64(p+32),dist),
                 load64(p+16)+pt_mul(load64(p+40),dist));
        pt_cone(p+24,0,0,65536,2*(seed>>16)-65535,film_hash(seed+1183));
        pt_trace(p,536870912,0);k=k+1;
    }
    // A missing exit indicates an open surface. Bound the total work
    // without leaking illumination from the environment through it.
    store64(p+48,0);store64(p+64,0);return 0;
}
fn main(){return 78;}
