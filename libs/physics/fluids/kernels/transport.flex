import "common.flex";

// Conservative 1-D MUSCL remap with a monotonized central slope. Both owners
// of a face evaluate the same flux, including integer rounding. The fractional
// swept width f is Q16 and bounded to 0.5 by the host.
fn gas_flux_component(up,c,down,f,bias) {
    let a=c-up;let b=down-c;
    let slope=0;
    if a*b>0 {
        slope=gas_min(gas_abs(a+b)>>1,gas_min(gas_abs(a),gas_abs(b))*2);
        if a<0 {slope= -slope;}
    }
    // Keep the reconstruction in Q17 until after multiplying by Q16 f.
    let face=(c<<17)+slope*(65536-f);
    return (face*f+bias)>>33;
}
fn gas_flux(p,s,f) {
    if !f {return 0;}
    // A temporal rounding sequence moves even single-count tracers. Opposite
    // outflows from one donor get complementary thresholds, so they cannot
    // both round up past the available mass.
    let bias=gpu_launch_word(6)<<17;
    if f<0 {p=p+s;s= -s;f= -f;bias=8589934591-bias;}
    let c=load64(p);let down=load64(p+s);
    if gas_solid(c) || gas_solid(down) {return 0;}
    let up=load64(p-s);if gas_solid(up) {up=c;}
    let d=gas_flux_component(gas_smoke(up),gas_smoke(c),gas_smoke(down),f,bias);
    let h=gas_flux_component(gas_energy(up),gas_energy(c),gas_energy(down),f,bias);
    let fuel=gas_flux_component(gas_fuel(up),gas_fuel(c),gas_fuel(down),f,bias);
    return d|(h<<16)|(fuel<<32);
}
fn gas_courant(p,shift,dt) {
    let v=((load64(p)>>shift)<<43)>>43;
    return (v*dt+8388608-(v<0))>>24;
}
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);
    if gas_dormant(n,gpu_launch_word(1)) {return 0;}
    let i=gas_at(n);if !i {return 0;}
    let p=input+i;let c=load64(p);
    if gas_solid(c) {store64(output+i,c);return 0;}
    let v=gpu_launch_word(2)+i;let s=gpu_launch_word(3);
    let shift=gpu_launch_word(4);let dt=gpu_launch_word(5);
    let a=gas_courant(v-s,shift,dt);let b=gas_courant(v,shift,dt);
    let left=gas_flux(p-s,s,a);let right=gas_flux(p,s,b);
    let l=1;if a<0 {l= -1;}
    let r=1;if b<0 {r= -1;}
    let d=gas_smoke(c)+l*gas_smoke(left)-r*gas_smoke(right);
    let h=gas_energy(c)+l*gas_energy(left)-r*gas_energy(right);
    let f=gas_fuel(c)+l*gas_fuel(left)-r*gas_fuel(right);
    store64(output+i,gas_cell(d,h,f,0));
    return 0;
}
fn main() {return 78;}
