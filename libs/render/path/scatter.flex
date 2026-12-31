import "brdf.flex";
fn pt_dielectric(p,m,seed) {
    let n=p+80;let d=p+24;
    let ior=load64(m+40);
    let dispersion=load64(m+88)&65535;let band=pt_band(p);
    if dispersion && band {ior=ior+((load64(band+32)*dispersion)>>12);}
    let eta=pt_div16(4096,ior);
    if load64(p+120)>0 {eta=ior*16;}
    let c=pt_clamp(film_abs(load64(p+120)),0,65536);
    let sin2=pt_mul(pt_mul(eta,eta),65536-pt_mul(c,c));
    let k=pt_div16(ior-4096,ior+4096);
    let f=k*k>>20;
    f=f+((4096-f)*pt_fifth(4096-(c>>4))>>12);
    let sign=1;let add=2*c;
    if sin2<65536 && film_hash(seed+17)>=f {
        sign= -1;add=pt_mul(c,eta)-pt_sqrt((65536-sin2)<<16);
        if load64(m+88)>>16 {
            let medium=0;
            if load64(p+120)<=0 {medium=(m-load64(gpu_launch_word(2)+360))/96;}
            store64(p+152,(medium<<8)|(load64(p+152)&255));
        }else if load64(p+120)<=0 {store64(p+48,pt_product(load64(p+48),load64(p+112)));}
    }else {eta=65536;}
    pt_normalize(d,pt_mul(load64(d),eta)+pt_mul(load64(n),add),
        pt_mul(load64(d+8),eta)+pt_mul(load64(n+8),add),
        pt_mul(load64(d+16),eta)+pt_mul(load64(n+16),add));
    pt_spawn(p,p,sign);store64(p+144,0);
    return 0;
}
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+160*index;
    if !load64(p+48) || !load64(p+64) {return 0;}
    let m=load64(p+104);
    let seed=pt_scatter_seed(index);
    if pt_glass_event(p,seed) {return pt_dielectric(p,m,seed);}
    if (gpu_launch_word(7)&128) && film_hash(seed+587)<pt_mirror(p) {
        store64(p+32,-load64(p+32));store64(p+144,0);
        pt_spawn(p,p,1);return 0;
    }
    let q=output+index*64;
    let u=pt_rand(seed+1);let draw=film_hash(seed+2);
    let angle=seed;
    if (gpu_launch_word(7)&128) && !gpu_launch_word(4) {
        // A shifted R3 lattice integrates the hemisphere and BSDF draw.
        // Keep its dimensions independent from the camera's R2 sequence.
        let rotation=pt_hash(pt_pixel(index)+317933);let j=gpu_launch_word(3);
        u=(rotation+j*53685)&65535;
        angle=((rotation>>16)+j*43978)>>4;
        draw=((pt_rand(rotation+43)+j*36025)&65535)>>4;
    }
    let cosine=pt_sqrt((65536-u)<<16);
    if (gpu_launch_word(7)&128) && film_hash(seed+73)<load64(m+48) {
        // Thin diffuse transmission. The lobe selection probability
        // cancels the mixture weight in the throughput.
        pt_cone(p+24,-load64(p+80),-load64(p+88),-load64(p+96),cosine,angle);
        store64(p+48,pt_product(load64(p+48),load64(p+112)));
        store64(p+144,0);pt_spawn(p,p,-1);return 0;
    }
    let coat=0;
    if gpu_launch_word(7)&128 {coat=pt_coat_probability(p,load64(m+56)&65535);}
    let spec=draw<coat+((pt_probability(p)*(4096-coat))>>12);
    if spec {
        let a2=pt_alpha2(p);
        if draw<coat {a2=19;}
        cosine=pt_sqrt(pt_div16(65536-u,65536-u+pt_mul(a2,u))<<16);
    }
    pt_cone(q,load64(p+80),load64(p+88),load64(p+96),cosine,angle);
    let x=load64(q);let y=load64(q+8);let z=load64(q+16);
    if spec {
        let dot= -pt_dot(p+24,x,y,z);
        if dot<=0 {store64(p+48,0);return 0;}
        x=pt_mul(2*dot,x)+load64(p+24);y=pt_mul(2*dot,y)+load64(p+32);z=pt_mul(2*dot,z)+load64(p+40);
    }
    let brdf=pt_evaluate(p,x,y,z,1);let pdf=load64(p+136);
    if !brdf || !pdf {store64(p+48,0);return 0;}
    let throughput=pt_product(load64(p+48),brdf);
    if pt_occlusion(p)!=4096 {throughput=film_scale(throughput,pt_occlusion(p));}
    if gpu_launch_word(4)>=2 {
        let survive=pt_clamp(pt_max(throughput&65535,pt_max((throughput>>16)&65535,throughput>>32)),512,3891);
        if film_hash(seed+329)>survive {throughput=0;}
        else {throughput=film_scale(throughput,16777216/survive);}
    }
    store64(p+48,throughput);store64(p+144,pdf);
    pt_spawn(p,p,1);pt_normalize(p+24,x,y,z);return 0;
}
fn main(){return 78;}
