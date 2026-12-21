import "common.flex";

// Both owners of the face use identical conductance and rounding. A rotating
// threshold lets repeated sub-quantum exchanges eventually move heat. Limit
// each transfer to one sixth of the temperature jump so six rounded outward
// transfers cannot overdraw a nearly empty cell.
fn gas_exchange(other,t,solid,conductance) {
    let m=gas_material(other);
    if m>=3 {return 0;}
    let k=conductance&65535;
    if solid && m {k=(conductance>>16)&65535;}
    else if solid || m {k=conductance>>32;}
    let delta=gas_temperature(other)-t;
    let mag=gas_abs(delta);
    let transfer=(mag*k+gpu_launch_word(6))>>16;
    // 10923/65536 gives floor(mag/6) exactly at small integer jumps.
    // For large jumps the stricter 0.15 stability limit dominates.
    transfer=gas_min(transfer,(mag*10923)>>16);
    if delta<0 {return -transfer;}
    return transfer;
}
fn gas_heat_flux(p,s,t,solid,k) {
    return gas_exchange(load64(p-s),t,solid,k)+gas_exchange(load64(p+s),t,solid,k);
}
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);
    if gas_dormant(n,gpu_launch_word(1)) {return 0;}
    let i=gas_at(n);if !i {return 0;}
    let p=input+i;let c=load64(p);
    let d=gas_smoke(c);let h=gas_energy(c);let f=gas_fuel(c);
    let m=gas_material(c);let k=gpu_launch_word(2);
    if k {
        let dy=(n+4)*8;let dz=(n+4)*dy;
        let t=gas_temperature(c);
        h=h+gas_heat_flux(p,8,t,m,k)+gas_heat_flux(p,dy,t,m,k)+gas_heat_flux(p,dz,t,m,k);
    }
    if m==2 && h>=8192 {
        // Exhaust the two latent heats before releasing hot vapour.
        h=h-3072;d=2048;f=1024;m=0;
    }
    if !m {
        let rate=gpu_launch_word(3);let yield=gpu_launch_word(4);
        let bias=gpu_launch_word(7);
        if f && h>=(yield&65535) {
            let burn=(f*rate+bias)>>16;
            f=f-burn;
            h=h+((burn*((yield>>16)&65535)+2048)>>12);
            d=d+((burn*(yield>>32)+2048)>>12);
        }
        let loss=gpu_launch_word(5);
        h=h-((h*(loss&65535)+bias)>>16);
        d=d-((d*(loss>>16)+bias)>>16);
    }
    store64(output+i,gas_cell(d,h,f,m));
    return 0;
}
fn main() {return 78;}
