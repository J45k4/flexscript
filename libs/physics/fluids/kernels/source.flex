import "common.flex";

fn gas_distance(i,c,n,scale) {return (((2*i+1)*2048-c*n)*scale)>>24;}
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);
    let lo=gpu_launch_word(1);let hi=gpu_launch_word(2);
    let x=gas_kx()+(lo&65535);let y=gas_ky()+((lo>>16)&65535);let z=gas_kz()+(lo>>32);
    if x>=(hi&65535) || y>=((hi>>16)&65535) || z>=(hi>>32) {return 0;}
    let at=gas_offset(n,x,y,z);
    let amount=gpu_launch_word(5);let kick=gpu_launch_word(6);
    if gpu_launch_word(7)==1 {
        store64(input+at,amount);store64(output+at,kick);
        return 0;
    }
    let center=gpu_launch_word(3);let scale=gpu_launch_word(4);
    let dx=gas_distance(x,center&65535,n,scale);
    let dy=gas_distance(y,(center>>16)&65535,n,scale);
    let dz=gas_distance(z,center>>32,n,scale);
    let t=4096-((dx*dx+dy*dy+dz*dz)>>12);
    if t<=0 {return 0;}
    // Compact C1 radial basis. Solids exchange heat but reject gas and momentum.
    let weight=(t*t)>>8;
    let c=load64(input+at);
    let h=gas_energy(c)+gas_round16(gas_v(amount)*weight);
    if gas_solid(c) {
        store64(input+at,gas_cell(0,h,0,gas_material(c)));
        return 0;
    }
    let d=gas_smoke(c)+gas_round16(gas_u(amount)*weight);
    let f=gas_fuel(c)+gas_round16(gas_w(amount)*weight);
    store64(input+at,gas_cell(d,h,f,0));
    let v=load64(output+at);
    let vx=gas_u(v)+gas_round16(gas_u(kick)*weight);
    let vy=gas_v(v)+gas_round16(gas_v(kick)*weight);
    let vz=gas_w(v)+gas_round16(gas_w(kick)*weight);
    store64(output+at,gas_velocity(vx,vy,vz));
    return 0;
}
fn main() {return 78;}
