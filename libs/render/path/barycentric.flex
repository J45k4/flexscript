import "math.flex";
fn pt_vert(q,i) {return pt_int(gpu_load_u32(q+i));}
fn pt_bary(q,a,b,u,v) {
    let x=pt_vert(q,a);let y=pt_vert(q,b);
    let ax=pt_vert(q,a+12)-x;let ay=pt_vert(q,b+12)-y;
    let bx=pt_vert(q,a+24)-x;let by=pt_vert(q,b+24)-y;
    let det=ax*by-ay*bx;
    if !det {return 0;}
    let s=(u-x)*by-(v-y)*bx;let t=ax*(v-y)-ay*(u-x);
    let mag=film_abs(det);
    if mag<16 {return 0;}
    while mag>536870911 {s=s>>1;t=t>>1;det=det>>1;mag=mag>>1;}
    let w=pt_clamp(pt_div16(s,det),0,65536);
    let z=pt_clamp(pt_div16(t,det),0,65536-w);
    return w|(z<<32);
}
fn pt_interp(q,u,v) {return (load64(q)*(65536-u-v)+load64(q+24)*u+load64(q+48)*v)>>16;}
fn pt_uv(q,u,v) {return (load64(q)*(65536-u-v)+load64(q+16)*u+load64(q+32)*v)>>16;}
fn pt_weights(leaf,px,py,pz) {
    let x=pt_vert(leaf,0);let y=pt_vert(leaf,4);let z=pt_vert(leaf,8);
    let a=pt_vert(leaf,12)-x;let b=pt_vert(leaf,16)-y;let c=pt_vert(leaf,20)-z;
    let d=pt_vert(leaf,24)-x;let e=pt_vert(leaf,28)-y;let f=pt_vert(leaf,32)-z;
    let i=film_abs(b*f-c*e);let j=film_abs(c*d-a*f);let k=film_abs(a*e-d*b);
    if i>=j && i>=k {return pt_bary(leaf,4,8,py,pz);}
    if j>k {return pt_bary(leaf,0,8,px,pz);}
    return pt_bary(leaf,0,4,px,py);
}
