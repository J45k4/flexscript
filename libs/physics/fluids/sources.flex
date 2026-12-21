import "device.flex";

// Half-open integer voxel box. Contents may be replaced to move or erase an
// obstacle. The next projection enforces all adjacent normal velocities.
fn gas_box(s,x0,y0,z0,x1,y1,z1,cell,velocity) {
    if !s {return -1;}
    let n=gas_size(s);
    if x0<0 || y0<0 || z0<0 || x1>n || y1>n || z1>n ||
       x1<=x0 || y1<=y0 || z1<=z0 || gas_material(cell)>2 {return -1;}
    if gas_solid(cell) {velocity=0;cell=gas_cell(0,gas_energy(cell),0,gas_material(cell));}
    store64(s+328,gas_xyz(x0,y0,z0));store64(s+336,gas_xyz(x1,y1,z1));
    store64(s+360,cell);store64(s+368,velocity);store64(s+376,1);
    store64(s+24,-1);
    return gas_launch(s,1,gas_cells_gpu(s),gas_velocity_gpu(s),x1-x0,y1-y0,z1-z0,8,4,4,1);
}

// A one-shot spherical source or sink. Centres and radii are Q12 fractions
// of one domain width. Quantities are per impulse, not per second.
fn gas_inject(s,x,y,z,r,amount,kick,sync) {
    if !s || x<0 || y<0 || z<0 || x>4096 || y>4096 || z>4096 || r<1 || r>8192 {return -1;}
    let n=gas_size(s);
    let x0=gas_max(0,((x-r)*n)>>12);let x1=gas_min(n,((x+r)*n+4095)>>12);
    let y0=gas_max(0,((y-r)*n)>>12);let y1=gas_min(n,((y+r)*n+4095)>>12);
    let z0=gas_max(0,((z-r)*n)>>12);let z1=gas_min(n,((z+r)*n+4095)>>12);
    store64(s+328,gas_xyz(x0,y0,z0));store64(s+336,gas_xyz(x1,y1,z1));
    store64(s+344,gas_xyz(x,y,z));store64(s+352,((1<<36)+r*n/2)/(r*n));
    store64(s+360,amount);store64(s+368,kick);store64(s+376,0);
    if kick {store64(s+24,-1);}
    return gas_launch(s,1,gas_cells_gpu(s),gas_velocity_gpu(s),x1-x0,y1-y0,z1-z0,8,4,4,sync);
}
fn gas_splat(s,x,y,z,r,smoke,heat,fuel,vx,vy,vz) {
    return gas_inject(s,x,y,z,r,gas_velocity(smoke,heat,fuel),gas_velocity(vx,vy,vz),1);
}

// Host points are integer voxel indices packed with gas_xyz(). Each 48-byte
// result contains the raw cell, reconstructed centre velocity, last pressure,
// and x/y/z pressure reactions on the obstacle. No whole-volume readback.
fn gas_probe_many(s,points,count,dst) {
    if !s || count<0 || (count && (!points || !dst)) {return -1;}
    let n=gas_size(s);let i=0;
    if count>n*n*n {return -1;}
    while i<count {
        let q=load64(points+i*8);
        if q<0 || (q&65535)>=n || ((q>>16)&65535)>=n || (q>>32)>=n {return -1;}
        i=i+1;
    }
    let src=load64(s+80);let capacity=load64(s+8)/56;
    let out=src+capacity*8;
    store64(s+328,gas_cells_gpu(s));store64(s+336,gas_velocity_gpu(s));
    store64(s+344,gas_pressure_gpu(s));
    i=0;
    while i<count {
        let batch=gas_min(capacity,count-i);
        if hsa_upload(src,points+i*8,batch*8) {return -1;}
        store64(s+352,batch);
        if gas_launch(s,13,src,out,batch,1,1,64,1,1,1) {return -1;}
        if hsa_download(dst+i*48,out,batch*48) {return -1;}
        i=i+batch;
    }
    return 0;
}
