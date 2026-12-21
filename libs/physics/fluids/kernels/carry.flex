import "common.flex";

// Backtrace at the actual MAC face, not the cell centre. The two transverse
// advectors are interpolated from the four faces which straddle the sample.
// The host bounds each backtrace to one cell by reducing max |u| on-device.
fn gas_face(v,shift) {return ((v>>shift)<<43)>>43;}
fn gas_lerp(a,b,f) {return a+gas_round16((b-a)*f);}
fn gas_line(p,d,fx,shift) {
    return gas_lerp(gas_face(load64(p),shift),gas_face(load64(p+d),shift),fx);
}
fn gas_corner(p,a,b,x,y,shift) {
    return gas_lerp(gas_line(p,a,x,shift),gas_line(p+b,a,x,shift),y);
}
fn gas_backtrace(p,dy,dz,x,y,z,shift) {
    let dx=8;
    if x>0 {dx= -dx;}
    if y>0 {dy= -dy;}
    if z>0 {dz= -dz;}
    x=gas_min(65536,gas_abs(x));y=gas_min(65536,gas_abs(y));
    let a=gas_corner(p,dx,dy,x,y,shift);
    let b=gas_corner(p+dz,dx,dy,x,y,shift);
    return gas_lerp(a,b,gas_min(65536,gas_abs(z)));
}
fn gas_transverse(p,a,b,shift) {
    let u=gas_face(load64(p),shift)+gas_face(load64(p+a),shift);
    let v=gas_face(load64(p-b),shift)+gas_face(load64(p+a-b),shift);
    return (u+v+2)>>2;
}
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let i=gas_at(n);
    if !i {return 0;}
    let dt=gpu_launch_word(1);let dy=(n+4)*8;let dz=(n+4)*dy;
    let p=input+i;let v=load64(p);
    let x=(gas_u(v)*dt)>>24;
    let y=(gas_transverse(p,8,dy,21)*dt)>>24;
    let z=(gas_transverse(p,8,dz,42)*dt)>>24;
    let u=gas_backtrace(p,dy,dz,x,y,z,0);
    x=(gas_transverse(p,dy,8,0)*dt)>>24;
    y=(gas_v(v)*dt)>>24;
    z=(gas_transverse(p,dy,dz,42)*dt)>>24;
    let b=gas_backtrace(p,dy,dz,x,y,z,21);
    x=(gas_transverse(p,dz,8,0)*dt)>>24;
    y=(gas_transverse(p,dz,dy,21)*dt)>>24;
    z=(gas_w(v)*dt)>>24;
    let w=gas_backtrace(p,dy,dz,x,y,z,42);
    store64(output+i,gas_velocity(u,b,w));
    return 0;
}
fn main() {return 78;}
