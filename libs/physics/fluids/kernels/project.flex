import "common.flex";

fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let i=gas_at(n);
    if !i {return 0;}
    let dy=(n+4)*8;let dz=(n+4)*dy;
    let mask=load64(gpu_launch_word(1)+i)>>28;
    let p=input+i;let here=load64(p);let v=load64(output+i);
    let x=0;let y=0;let z=0;
    if mask&1 {x=gas_u(v)+here-load64(p+8);}
    if mask&2 {y=gas_v(v)+here-load64(p+dy);}
    if mask&4 {z=gas_w(v)+here-load64(p+dz);}
    store64(output+i,gas_velocity(x,y,z));
    return 0;
}
fn main() {return 78;}
