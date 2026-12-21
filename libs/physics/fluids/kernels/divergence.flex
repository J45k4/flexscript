import "common.flex";

fn gas_inverse(degree) {
    if degree==6 {return 699051;}
    if degree==5 {return 838861;}
    if degree==4 {return 1048576;}
    if degree==3 {return 1398101;}
    if degree==2 {return 2097152;}
    if degree==1 {return 4194304;}
    return 0;
}
// div*dx in signed low 28 bits, positive-face mask in bits 28..30 and
// reciprocal of the open stencil degree in Q22. A solid never contributes
// velocity or pressure. This also sanitizes externally supplied velocities.
fn kernel(index,input,output,count) {
    let n=gpu_launch_word(0);let i=gas_at(n);
    if !i {return 0;}
    let c=gpu_launch_word(1)+i;
    store64(gpu_launch_word(2)+i,0);
    if gas_solid(load64(c)) {store64(output+i,0);return 0;}
    let dy=(n+4)*8;let dz=(n+4)*dy;
    let a=!gas_solid(load64(c+8));let b=!gas_solid(load64(c+dy));
    let d=!gas_solid(load64(c+dz));
    let e=!gas_solid(load64(c-8));let f=!gas_solid(load64(c-dy));
    let g=!gas_solid(load64(c-dz));
    let p=input+i;let v=load64(p);
    let div=a*gas_u(v)+b*gas_v(v)+d*gas_w(v);
    div=div-e*gas_u(load64(p-8))-f*gas_v(load64(p-dy))-g*gas_w(load64(p-dz));
    let inv=gas_inverse(a+b+d+e+f+g);
    store64(output+i,(div&268435455)|(a<<28)|(b<<29)|(d<<30)|(inv<<32));
    return 0;
}
fn main() {return 78;}
