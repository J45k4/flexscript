import "common.flex";

// A coupling sample is six words. Keep pressure reactions full-width, even
// when the pressure drop exceeds the representable range of a face speed.
fn kernel(index,input,output,count) {
    if index>=gpu_launch_word(4) {return 0;}
    let n=gpu_launch_word(0);let q=load64(input+8*index);
    let at=gas_offset(n,q&65535,(q>>16)&65535,q>>32);
    let dy=(n+4)*8;let dz=(n+4)*dy;
    let c=load64(gpu_launch_word(1)+at);
    let v=gpu_launch_word(2)+at;let p=gpu_launch_word(3)+at;
    let here=load64(v);
    let vx=(gas_u(here)+gas_u(load64(v-8)))>>1;
    let vy=(gas_v(here)+gas_v(load64(v-dy)))>>1;
    let vz=(gas_w(here)+gas_w(load64(v-dz)))>>1;
    let rx=0;let ry=0;let rz=0;
    if gas_solid(c) {
        rx=load64(p-8)-load64(p+8);
        ry=load64(p-dy)-load64(p+dy);
        rz=load64(p-dz)-load64(p+dz);
    }
    let dst=output+48*index;
    store64(dst,c);store64(dst+8,gas_velocity(vx,vy,vz));store64(dst+16,load64(p));
    store64(dst+24,rx);store64(dst+32,ry);store64(dst+40,rz);
    return 0;
}
fn main() {return 78;}
