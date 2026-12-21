import "common.flex";

// Approximate vector length without a square root. Vorticity confinement
// uses the gradient of this scalar, never the gradient of signed components.
fn gas_length(v) {
    let x=gas_abs(gas_u(v));let y=gas_abs(gas_v(v));let z=gas_abs(gas_w(v));
    let m=gas_max(x,gas_max(y,z));
    return m+(((x+y+z-m)*3)>>3);
}
fn gas_gradient(p,s) {return gas_length(load64(p+s))-gas_length(load64(p-s));}
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let i=gas_at(n);
    if !i {return 0;}
    let c=input+i;let q=load64(c);
    if gas_solid(q) {store64(output+i,0);return 0;}
    let dy=(n+4)*8;let dz=(n+4)*dy;
    let speed=load64(output+i);let decay=gpu_launch_word(1);
    let vx=gas_round16(gas_u(speed)*decay);
    let vy=gas_round16(gas_v(speed)*decay);
    let vz=gas_round16(gas_w(speed)*decay);
    let strength=gpu_launch_word(2);
    if strength {
        let w=gpu_launch_word(3)+i;
        let omega=load64(w);
        if omega {
            let gx=gas_gradient(w,8);let gy=gas_gradient(w,dy);let gz=gas_gradient(w,dz);
            let scale=(strength<<14)/(gas_abs(gx)+gas_abs(gy)+gas_abs(gz)+32);
            vx=vx+((scale*(gy*gas_w(omega)-gz*gas_v(omega)))>>30);
            vy=vy+((scale*(gz*gas_u(omega)-gx*gas_w(omega)))>>30);
            vz=vz+((scale*(gx*gas_v(omega)-gy*gas_u(omega)))>>30);
        }
    }
    let top=load64(c+dy);
    let lift=(gas_energy(q)+gas_energy(top))*gpu_launch_word(4);
    let weight=(gas_smoke(q)+gas_smoke(top))*gpu_launch_word(5);
    vy=vy+((lift-weight+4096)>>13);
    if gas_solid(load64(c+8)) {vx=0;}
    if gas_solid(top) {vy=0;}
    if gas_solid(load64(c+dz)) {vz=0;}
    store64(output+i,gas_velocity(vx,vy,vz));
    return 0;
}
fn main() {return 78;}
