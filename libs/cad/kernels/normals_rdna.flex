import "../../../lib/gpu.flex";

// cm_normal includes the small nonzero triangles that ordinary polygon
// construction rejects. Match cg_cross's metre-scale overflow guard, then
// cg_normal's axis shortcuts, scaling and floor square root exactly.
fn magnitude(x) {if x<0 {return -x;}return x;}
fn largest(x,y,z) {
    let n=magnitude(x);
    if magnitude(y)>n {n=magnitude(y);}
    if magnitude(z)>n {n=magnitude(z);}
    return n;
}
fn normal_root(sum) {
    // All scaled components have magnitude <= 10^9. The root fits in
    // 31 bits, and testing candidate squares cannot overflow an i64.
    let bit=1073741824;let root=0;
    while bit {
        let q=root|bit;
        if q*q<=sum {root=q;}
        bit=bit>>1;
    }
    return root;
}
fn kernel(index,input,output,count) {
    if index>=gpu_launch_word(0) {return 0;}
    let p=input+index*48;let out=output+index*24;
    let ux=load64(p);let uy=load64(p+8);let uz=load64(p+16);
    let vx=load64(p+24);let vy=load64(p+32);let vz=load64(p+40);
    let a=largest(ux,uy,uz);let b=largest(vx,vy,vz);
    if a>1000000000 {let da=a/1000000000+1;ux=ux/da;uy=uy/da;uz=uz/da;}
    if b>1000000000 {let db=b/1000000000+1;vx=vx/db;vy=vy/db;vz=vz/db;}
    let x=uy*vz-uz*vy;let y=uz*vx-ux*vz;let z=ux*vy-uy*vx;
    let n=largest(x,y,z);
    if n {
        if (!x && !y) || (!y && !z) || (!x && !z) {
            x=x/n*1000000000;y=y/n*1000000000;z=z/n*1000000000;
        }else {
            let divisor=n/1000000000+1;
            x=x/divisor;y=y/divisor;z=z/divisor;
            let length=normal_root(x*x+y*y+z*z);
            x=x*1000000000/length;y=y*1000000000/length;z=z*1000000000/length;
        }
    }
    store64(out,x);store64(out+8,y);store64(out+16,z);return 0;
}
