import "brdf.flex";
// One next-event sample on the subtended cone of the selected emitter.
// output holds an independent shadow segment for the traversal pass.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;let q=output+index*64;
    store64(q+56,0);
    if !load64(p+48) || !load64(p+64) {return 0;}
    let l=load64(gpu_launch_word(2)+384)+gpu_launch_word(5)*80;
    let x=load64(l+8);let y=load64(l+16);let z=load64(l+24);
    let radius=load64(l+48);let power=load64(l+40);
    let distance=536870912;
    if load64(l) {
        x=x-load64(p);y=y-load64(p+8);z=z-load64(p+16);
        let d=pt_len(x,y,z);
        if d<16 {return 0;}
        distance=pt_max(1,d-radius-20);
        radius=pt_min(65535,pt_div16(radius,d));
        let inv=pt_norm(x,y,z);x=pt_unit(x,inv);y=pt_unit(y,inv);z=pt_unit(z,inv);
        let square=d*d>>16;
        if square>2147483647 {return 0;}
        power=pt_div16(power,pt_max(square,64));
    }
    let seed=pt_hash(index+gpu_launch_word(3)*345913+gpu_launch_word(4)*92173+gpu_launch_word(5)*27011);
    let solid=0;
    if radius>0 {
        solid=pt_solid_angle(radius);
        pt_cone(q+24,x,y,z,65536-((solid*(seed&65535))>>17),seed>>16);
        x=load64(q+24);y=load64(q+32);z=load64(q+40);
    }else {pt_store(q+24,x,y,z);}
    let value=pt_brdf(p,x,y,z);if !value {return 0;}
    let k=4096-pt_transmission(p);
    if solid>0 && !(gpu_launch_word(7)&2) {
        k=(k*pt_power_weight(268435456/solid,load64(p+136)))>>12;
    }
    let weight=film_scale(pt_product(load64(p+48),value),k);
    let c=film_scale(pt_product(weight,pt_spectrum(p,load64(l+32))),power);
    if c {
        pt_spawn(q,p,1);store64(q+48,distance);store64(q+56,c);
    }
    return 0;
}
fn main(){return 78;}
