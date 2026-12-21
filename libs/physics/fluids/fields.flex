// Shared CPU/GPU field format. A cell holds three non-negative Q12
// concentrations and a material tag. Heat is enthalpy in the phase material.
fn gas_min(a,b) {if a<b {return a;}return b;}
fn gas_max(a,b) {if a>b {return a;}return b;}
fn gas_abs(a) {if a<0 {return -a;}return a;}
fn gas_sat(a) {return gas_max(0,gas_min(65535,a));}
fn gas_cell(smoke,heat,fuel,material) {
    return gas_sat(smoke)|(gas_sat(heat)<<16)|(gas_sat(fuel)<<32)|(material<<48);
}
fn gas_smoke(c) {return c&65535;}
fn gas_energy(c) {return (c>>16)&65535;}
fn gas_fuel(c) {return (c>>32)&65535;}
fn gas_material(c) {return (c>>48)&65535;}
fn gas_solid(c) {
    let m=gas_material(c);
    // 0 gas, 1 wall, 2 fusible wall, 3 insulating boundary, 4 vent
    return m!=0 && m!=4;
}
fn gas_temperature(c) {
    let h=gas_energy(c);
    if gas_material(c)!=2 {return h;}
    // Latent-heat plateaus at T=0.75 (fusion) and T=1.25 (boiling).
    if h<=3072 {return h;}
    if h<=4096 {return 3072;}
    if h<=6144 {return h-1024;}
    if h<=8192 {return 5120;}
    return h-3072;
}
fn gas_melt_fraction(c) {
    if gas_material(c)!=2 {return 0;}
    return gas_min(4096,gas_max(0,(gas_energy(c)-3072)*4));
}
// Signed 21-bit Q16 velocities in domain widths per second. Each component
// lives on its cell's positive face. The same layout carries signed impulses.
fn gas_component(v) {return gas_max(-1048575,gas_min(1048575,v))&2097151;}
fn gas_velocity(u,v,w) {
    return gas_component(u)|(gas_component(v)<<21)|(gas_component(w)<<42);
}
fn gas_u(v) {return (v<<43)>>43;}
fn gas_v(v) {return (v<<22)>>43;}
fn gas_w(v) {return (v<<1)>>43;}
fn gas_round16(v) {return (v+32768-(v<0))>>16;}
fn gas_linf(v) {return gas_max(gas_abs(gas_u(v)),gas_max(gas_abs(gas_v(v)),gas_abs(gas_w(v))));}
fn gas_xyz(x,y,z) {return x|(y<<16)|(z<<32);}
fn gas_offset(n,x,y,z) {
    let p=n+4;
    return (x+2+p*(y+2+p*(z+2)))*8;
}
