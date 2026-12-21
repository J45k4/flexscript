import "gas.flex";

// A pulsed central burner and three independently precessing jets. All
// motion after injection comes from the solver. No animation is baked into
// the download pass or applied to smoke after it leaves the source.
fn gas_demo_wave(t,period) {
    let a=(t%period)*16384/period;
    if a<8192 {return (a*(8192-a))>>12;}
    a=a-8192;return -((a*(8192-a))>>12);
}
fn gas_demo_new(n,dir) {
    let s=gas_new(n,dir);if !s {return 0;}
    gas_solver(s,20000,12,6656,1);
    // Coarser velocity grids diffuse more circulation. Increase the burner
    // lift there and keep each source footprint wider than a voxel centre.
    let lift=2480+gas_min(24,gas_max(0,48-n))*61;
    gas_forces(s,lift,240,740,52000);
    gas_diffusion(s,gas_max(512,n*n/3),4096);
    gas_combustion(s,650,11800,6912,3900,5340,580);
    if gas_vent(s,1) ||
       gas_splat(s,1980,578,2045,gas_max(617,6900/n),2600,4200,2500,-1900,8800,1500) ||
       gas_splat(s,2300,585,1925,gas_max(385,4400/n),1760,3960,1650,3600,9850,-1200) ||
       gas_splat(s,1650,621,2085,gas_max(342,4000/n),1600,3130,1340,-4100,10700,2500) ||
       gas_project(s) {gas_close(s);return 0;}
    return s;
}
fn gas_demo_emit(s,t,ms) {
    let x=2048+(gas_demo_wave(t+45,823)*95>>12);
    let z=2048+(gas_demo_wave(t+145,657)*91>>12);
    let pulse=4096+(gas_demo_wave(t,457)>>2)+(gas_demo_wave(t+85,291)>>3);
    let a=gas_velocity(1500*ms/1000,(6750*ms*pulse/1000)>>12,(9200*ms*pulse/1000)>>12);
    let kick=gas_velocity(gas_demo_wave(t,620)*ms/350,9500*ms/1000,gas_demo_wave(t+160,730)*ms/420);
    if gas_inject(s,x,465,z,gas_max(466,5500/gas_size(s)),a,kick,0) {return -1;}
    let i=0;
    while i<3 {
        let phase=t+377*i;
        let dx=gas_demo_wave(phase,1131);let dz=gas_demo_wave(phase+283,1131);
        let b=4096+(gas_demo_wave(t+i*179,419+i*81)*3>>2);
        let r=gas_max(247+((b*75)>>12),3072/gas_size(s));
        let h=485+(gas_demo_wave(phase+83,647)*102>>12);
        let amount=gas_velocity(1700*ms/1000,(8600*ms*b/1000)>>12,(10300*ms*b/1000)>>12);
        let impulse=gas_velocity((dx-2*dz)*ms/245,(35600*b*ms/1000)>>12,(dz+2*dx)*ms/245);
        if gas_inject(s,x+((dx*397)>>12),h,z+((dz*397)>>12),r,amount,impulse,i==2) {return -1;}
        i=i+1;
    }
    return 0;
}
fn gas_demo_step(s,ms) {
    if !s || ms<0 || ms>60000 {return -1;}
    while ms>0 {
        let step=gas_partition(ms,20);
        if gas_demo_emit(s,gas_time_us(s)/1000+step/2,step) || gas_step(s,step) {return -1;}
        ms=ms-step;
    }
    return gas_error(s);
}
fn gas_demo_download(s,dst) {return gas_download(s,dst);}
fn gas_demo_close(s) {return gas_close(s);}
