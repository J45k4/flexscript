import "common.flex";

// Central difference of the cell-centred reconstruction. Store h*curl(u),
// so the force strength can be specified in inverse seconds.
fn gas_partial(p,face,axis,shift) {
    let a=(load64(p+axis)>>shift)<<43;
    let b=(load64(p+axis-face)>>shift)<<43;
    let c=(load64(p-axis)>>shift)<<43;
    let d=(load64(p-axis-face)>>shift)<<43;
    return ((a>>43)+(b>>43)-(c>>43)-(d>>43)+2)>>2;
}
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let i=gas_at(n);
    if !i {return 0;}
    let dy=(n+4)*8;let dz=(n+4)*dy;let p=input+i;
    let x=gas_partial(p,dz,dy,42)-gas_partial(p,dy,dz,21);
    let y=gas_partial(p,8,dz,0)-gas_partial(p,dz,8,42);
    let z=gas_partial(p,dy,8,21)-gas_partial(p,8,dy,0);
    store64(output+i,gas_velocity(x,y,z));
    return 0;
}
fn main() {return 78;}
