import "brdf.flex";
// Analytic lights are visible to camera and scattered rays. The power
// heuristic complements the light samples in light.flex.
fn kernel(index,input,output,count) {
    if index>=count {return 0;}
    let p=input+index*160;
    if !load64(p+48) {return 0;}
    let w=gpu_launch_word(2);let i=0;let best=536870912;
    if load64(p+64) {best=load64(p+72)&4294967295;}
    let color=0;
    while i<load64(w+256) {
        let q=load64(w+384)+i*80;let r=load64(q+48);
        if r>0 {
            let x=load64(q+8);let y=load64(q+16);let z=load64(q+24);
            let d=536870911;let radius=r;
            if load64(q) {
                x=x-load64(p);y=y-load64(p+8);z=z-load64(p+16);
                d=pt_len(x,y,z);
                let inv=pt_norm(x,y,z);
                x=pt_unit(x,inv);y=pt_unit(y,inv);z=pt_unit(z,inv);
                radius=pt_min(65535,pt_div16(r,d));
            }
            if d<best && pt_dot(p+24,x,y,z)>0 {
                let a=load64(p+24)-x;let b=load64(p+32)-y;let c=load64(p+40)-z;
                let solid=pt_solid_angle(radius);
                if a*a+b*b+c*c<=solid*65536 {
                    let k=4096;
                    if load64(p+144) {k=pt_power_weight(load64(p+144),268435456/solid);}
                    let power=pt_div16(load64(q+40),pt_max(1,r*r>>16));
                    color=film_scale(pt_product(load64(p+48),pt_spectrum(p,load64(q+32))),power*k>>12);
                    best=d;
                }
            }
        }
        i=i+1;
    }
    if color {
        store64(p+56,film_sum(load64(p+56),color));
        store64(p+48,0);store64(p+64,0);
    }
    return 0;
}
fn main(){return 78;}
