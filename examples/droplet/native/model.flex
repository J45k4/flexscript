import "../../../libs/render/rdna_mesh/builder.flex";
import "../../../libs/render/rdna_mesh/leaves.flex";
fn shell_vertex(p,i,j) {
    // Smoothstep spacing resolves both the tapered tail and rounded nose.
    let u=i*1024;u=u*u*(196608-2*u)/4294967296;
    let r=169083*u/65536*isqrt_host(u*(65536-u))/65536;
    let a=(j%96)*6283185/96;
    store64(p,u*314/100-108134);
    store64(p+8,r*cosine(a)/65536);store64(p+16,r*sine(a)/65536);
    return 0;
}
fn shell_model() {
    let n=96*126;let src=alloc(n*80);let p=src;let i=0;
    while i<64 {
        let j=0;
        while j<96 {
            if i>0 {
                shell_vertex(p,i,j);shell_vertex(p+24,i,j+1);shell_vertex(p+48,i+1,j+1);
                store64(p+72,1);p=p+80;
            }
            if i<63 {
                shell_vertex(p,i,j);shell_vertex(p+24,i+1,j+1);shell_vertex(p+48,i+1,j);
                store64(p+72,1);p=p+80;
            }
            j=j+1;
        }
        i=i+1;
    }
    h_assert(p==src+n*80,"triangle count");
    let tree=mesh_build(src,n);let leaves=mesh_leaves(src,n);
    h_assert(tree && leaves,"probe mesh");
    let gpu=film_upload(tree,mesh_bytes(tree));let leaf=film_upload(leaves,n*64);
    h_assert(!(leaf&63),"unaligned GPU BVH leaves");
    let model=alloc(16);store64(model,gpu);store64(model+8,leaf);
    return model;
}
fn ramp(t,lo,hi) {
    if t<lo {return 0;}if t>=hi {return 4096;}
    let v=(t-lo)*4096/(hi-lo);
    return v*v*(12288-2*v)/16777216;
}
fn inspection_pose(p,t) {
    let u=t-9000;let a=280000-24*u;let yaw=1220000-87*u;
    let scale=84541+20*ramp(u,0,12000)-4*ramp(u,13000,20000);
    let launch=t-28350;
    if t>=80000 {
        u=t-80000;
        a=170000+18*u+1570796*ramp(u,8920,9210)/4096;
        yaw=750000-105*u;scale=173670-109*sine(u*250)/100+32*ramp(u,8100,10900);
        launch=t-91550;
    }
    if launch<0 {launch=0;}
    store64(p,scale);store64(p+8,cosine(a));store64(p+16,sine(a));
    store64(p+24,cosine(yaw));store64(p+32,sine(yaw));
    store64(p+40,launch*launch*2294/1000);store64(p+48,ramp(t,21900,22640));
    let flash=0;
    if launch>0 {flash=ramp(launch,0,120)*1600/(1600+(launch-170)*(launch-170));}
    store64(p+56,flash);return 0;
}
fn horizon_pose(p,t) {
    let d=t*19;let a=290000;let h=90000;let x=610000;let y=220000;
    if t>=9000 {d=100000+9*(t-9000);a= -370000;h=10000;x=1230000;y=400000;}
    if t>=29000 {d=360000-85*(t-29000);a=250000;h=160000;x=640000;y=290000;}
    if t>=48000 {d=60*(t-48000);a= -240000;h= -320000;x=1500000;y=50000;}
    if t>=57000 {d=70*(t-57000);a=180000;h= -340000;}
    if t>=68000 {d=170000-26*(t-68000);a=160000;h= -50000;}
    if t>=80000 {d=320000-18*(t-80000);a= -330000;h=30000;}
    if t>=92000 {d= -40*(t-92000);a= -290000;h= -320000;}
    if t>=98000 {d=280000-14*(t-98000);a= -240000;h=40000;}
    store64(p,d*65536/1000000);store64(p+8,cosine(a));store64(p+16,sine(a));
    store64(p+24,h*65536/1000000);store64(p+32,x*65536/1000000);store64(p+40,y*65536/1000000);
    return 0;
}

// Aim the flash along the nozzle. The first ring forms in three frames,
// then the probe accelerates through the frame in another three.
fn ignition_pose(p,t,edit) {
    inspection_pose(p,t);
    let elapsed=edit-7820;
    if edit<8000 {
        store64(p+48,ramp(edit,7560,7685));
    }else {
        elapsed=edit-46820;
    }
    if elapsed<0 {elapsed=0;}
    store64(p+40,elapsed*elapsed*25);
    let delta=elapsed-92;
    store64(p+56,ramp(elapsed,0,85)*180/(360+delta*delta));
    return 0;
}
