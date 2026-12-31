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
    let pixel=pt_pixel(index);
    let domain=pixel+gpu_launch_word(4)*92173+gpu_launch_word(5)*27011;
    let seed=pt_hash(domain+gpu_launch_word(3)*345913);
    if (gpu_launch_word(7)&128) && !gpu_launch_word(4) {
        let table=load64(gpu_launch_word(2)+400)+65536;
        seed=pt_hash(domain+483023)^load64(table+gpu_launch_word(3)*8);
    }
    let panel=0;
    if (gpu_launch_word(7)&128) && load64(l)==2 {
        // Uniform sample on a one-sided rectangle. The two axes include
        // the half extents. Power is total power, as in engine_softbox.
        panel=load64(l+56);
        let u=((seed&65535)*2)-65535;let v=((seed>>16)*2)-65535;
        x=x+pt_mul(load64(panel),u)+pt_mul(load64(panel+24),v);
        y=y+pt_mul(load64(panel+8),u)+pt_mul(load64(panel+32),v);
        z=z+pt_mul(load64(panel+16),u)+pt_mul(load64(panel+40),v);
        radius=0;
    }
    let distance=536870912;
    if load64(l) {
        x=x-load64(p);y=y-load64(p+8);z=z-load64(p+16);
        let d=pt_len(x,y,z);
        if d<16 {return 0;}
        distance=pt_max(1,d-radius-20);
        radius=pt_min(65535,pt_div16(radius,d));
        let inv=pt_norm(x,y,z);x=pt_unit(x,inv);y=pt_unit(y,inv);z=pt_unit(z,inv);
        if gpu_launch_word(7)&128 {
            let range=load64(l+64);if d>=range {return 0;}
            let t=pt_div16(d,range);let square=pt_mul(t,t);let a=65536-square;
            power=pt_mul(power,pt_div16(pt_mul(a,a),3932+square));
            if panel {
                // The stored normal points from the emitter at the
                // target. The shadow segment runs in the other direction.
                let facing= -pt_dot(panel+48,x,y,z);if facing<=0 {return 0;}
                power=pt_mul(power,facing);
            }
        }else {
            let square=d*d>>16;
            if square>2147483647 {return 0;}
            power=pt_div16(power,pt_max(square,64));
        }
    }
    let solid=0;
    if radius>0 {
        solid=pt_solid_angle(radius);
        pt_cone(q+24,x,y,z,65536-((solid*(seed&65535))>>17),seed>>16);
        x=load64(q+24);y=load64(q+32);z=load64(q+40);
    }else {pt_store(q+24,x,y,z);}
    let side=1;let value=0;let thin=0;
    if gpu_launch_word(7)&128 {thin=load64(load64(p+104)+48);}
    let nl=pt_dot(p+80,x,y,z);
    if thin && nl<0 {
        side= -1;value=film_scale(load64(p+112),pt_mul(thin,-nl));
    }else {
        value=pt_brdf(p,x,y,z);if thin {value=film_scale(value,4096-thin);}
    }
    if !value {return 0;}
    let k=4096-pt_transmission(p);
    if gpu_launch_word(7)&128 {k=k*(4096-pt_mirror(p))>>12;}
    if solid>0 && !(gpu_launch_word(7)&130) {
        k=(k*pt_power_weight(268435456/solid,load64(p+136)))>>12;
    }
    let weight=film_scale(pt_product(load64(p+48),value),k);
    let c=film_scale(pt_product(weight,pt_spectrum(p,load64(l+32))),power);
    if c {
        pt_spawn(q,p,side);store64(q+48,distance);store64(q+56,c);
    }
    return 0;
}
fn main(){return 78;}
