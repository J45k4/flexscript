import "sources.flex";

// All rates are Q12 per second. Thermal diffusivities use grid cells squared
// per second. Forces are domain widths per second squared at unit scalar.
// 128..152 step bound, SOR sweeps and relaxation, sparse flag
// 160..168 diffusivities, 176..200 lift/weight/drag/confinement
// 208..232 burn rate, packed ignition and yields, cooling and smoke decay
// 240 clock, 248 coupled step count, 256 transport and 264 heat counters
fn gas_solver(s,maxStepUs,sweeps,omegaQ12,sparse) {
    if !s || maxStepUs<1 || maxStepUs>100000 || sweeps<1 || sweeps>256 ||
       omegaQ12<2048 || omegaQ12>8064 || (sparse!=0 && sparse!=1) {return -1;}
    store64(s+128,maxStepUs);store64(s+136,sweeps);
    store64(s+144,omegaQ12*16);store64(s+152,sparse);
    return 0;
}
fn gas_diffusion(s,air,solid) {
    if !s || air<0 || solid<0 || air>4194304 || solid>4194304 {return -1;}
    store64(s+160,air);store64(s+168,solid);return 0;
}
fn gas_forces(s,lift,weight,drag,confinement) {
    if !s || lift< -262144 || lift>262144 || weight< -262144 || weight>262144 ||
       drag<0 || drag>262144 || confinement<0 || confinement>262144 {return -1;}
    store64(s+176,lift);store64(s+184,weight);
    store64(s+192,drag);store64(s+200,confinement);return 0;
}
fn gas_combustion(s,ignition,burn,heatYield,smokeYield,cooling,decay) {
    if !s || ignition<0 || ignition>65535 || burn<0 || burn>1048576 ||
       heatYield<0 || heatYield>65535 || smokeYield<0 || smokeYield>65535 ||
       cooling<0 || cooling>1048576 || decay<0 || decay>1048576 {return -1;}
    store64(s+208,burn);store64(s+216,gas_xyz(ignition,heatYield,smokeYield));
    store64(s+224,cooling);store64(s+232,decay);return 0;
}

// A pressure solve also works independently on imported/externally driven
// MAC velocities. Isolated cells have zero stencil degree and zero velocity.
fn gas_projection(s,sync) {
    let v=gas_velocity_gpu(s);let rhs=load64(s+72);let p=gas_pressure_gpu(s);
    store64(s+328,gas_cells_gpu(s));store64(s+336,p);
    gas_volume(s,5,v,rhs,0);
    let n=gas_size(s);let k=0;
    store64(s+336,load64(s+144));
    while k<2*load64(s+136) {
        store64(s+328,k&1);
        gas_launch(s,6,rhs,p,(n+1)/2,n,n,8,4,4,0);
        k=k+1;
    }
    store64(s+328,rhs);store64(s+24,-1);
    return gas_volume(s,7,p,v,sync);
}
fn gas_project(s) {
    if !s {return -1;}
    return gas_projection(s,1);
}

fn gas_activity(s) {
    if !load64(s+152) {return 0;}
    let n=gas_size(s);let nx=(n+7)/8;let ny=(n+3)/4;
    store64(s+328,load64(s+56));
    gas_launch(s,9,gas_cells_gpu(s),load64(s+88),n,n,ny,8,4,1,0);
    let flags=load64(s+96);
    gas_launch(s,10,load64(s+88),flags,nx,ny,ny,8,4,4,0);
    return flags;
}
fn gas_tile_count(s) {
    let n=gas_size(s);return ((n+7)/8)*((n+3)/4)*((n+3)/4);
}
// Diagnostic count for the last transport or thermal pass.
fn gas_active_tiles(s) {
    if !s {return -1;}
    let count=gas_tile_count(s);
    if !load64(s+152) {return count;}
    let data=alloc(count*8);if data<=0 {return -1;}
    let sum=0;
    if hsa_download(data,load64(s+96),count*8) {sum= -1;}
    else {
        let i=0;
        while i<count {sum=sum+load64(data+i*8);i=i+1;}
    }
    syscall(11,data,count*8,0,0,0,0);return sum;
}

fn gas_dt_rate(rate,us) {
    if rate<0 {return -((-rate*us*16+500000)/1000000);}
    return (rate*us*16+500000)/1000000;
}
fn gas_dt_grid(n,us) {return (us*n*16777216+500000)/1000000;}
fn gas_thermal_limit(s) {
    let k=gas_max(load64(s+160),load64(s+168));
    let dt=load64(s+128);
    // Six symmetric face exchanges. Leave margin below the 1/6 limit.
    if k {dt=gas_min(dt,614400000/k);}
    return dt;
}
fn gas_cfl_limit(s,peak) {
    if !peak {return 100000;}
    // 0.48 cells, including headroom for fixed-point rounding.
    return 31457280000/(peak*gas_size(s));
}
// A trilinear velocity backtrace can span almost one cell. Conserved
// scalars are separately subcycled at the stricter two-outflow-face limit.
fn gas_carry_limit(s,peak) {
    if !peak {return 100000;}
    return 56360960000/(peak*gas_size(s));
}
fn gas_partition(left,limit) {
    // Avoid tiny final steps that round all source terms to zero.
    return left/(1+(left-1)/limit);
}
fn gas_heat_pass(s,us,flags) {
    let a=gas_dt_rate(load64(s+160),us);
    let b=gas_dt_rate(load64(s+168),us);
    let contact=0;
    if a+b {contact=2*a*b/(a+b);}
    let burn=gas_min(65536,gas_dt_rate(load64(s+208),us));
    let cool=gas_sat(gas_dt_rate(load64(s+224),us));
    let decay=gas_sat(gas_dt_rate(load64(s+232),us));
    store64(s+328,flags);store64(s+336,gas_xyz(a,b,contact));
    store64(s+344,burn);store64(s+352,load64(s+216));store64(s+360,cool|(decay<<16));
    store64(s+368,(32768+load64(s+264)*40503)&65535);
    store64(s+376,(32768+load64(s+264)*28103)&65535);
    gas_volume(s,12,gas_cells_gpu(s),load64(s+56),1);
    store64(s+264,load64(s+264)+1);
    gas_swap(s+48);return gas_error(s);
}
fn gas_thermal(s,ms) {
    if !s || ms<0 || ms>60000 {return -1;}
    let left=ms*1000;
    while left>0 {
        let us=gas_partition(left,gas_thermal_limit(s));
        if gas_heat_pass(s,us,gas_activity(s)) {return gas_error(s);}
        left=left-us;
    }
    return gas_error(s);
}

fn gas_transport_us(s,left,react) {
    let peak=gas_peak_velocity(s);
    if peak<0 {return -1;}
    if !peak && !react {return gas_error(s);}
    let dt=gas_cfl_limit(s,peak);
    let n=gas_size(s);let p=n+4;
    while left>0 {
        let us=gas_partition(left,dt);let flags=gas_activity(s);
        if peak {
            store64(s+328,flags);store64(s+336,gas_velocity_gpu(s));
            store64(s+360,gas_dt_grid(n,us));
            // Alternate XYZ / ZYX to cancel the leading splitting bias.
            let i=0;
            while i<3 {
                let axis=i;if load64(s+256)&1 {axis=2-i;}
                let stride=8;
                if axis==1 {stride=8*p;}
                if axis==2 {stride=8*p*p;}
                store64(s+344,stride);store64(s+352,axis*21);
                store64(s+368,(32768+load64(s+256)*40503+axis*21503)&65535);
                gas_volume(s,11,gas_cells_gpu(s),load64(s+56),i==2 && !react);
                gas_swap(s+48);i=i+1;
            }
            store64(s+256,load64(s+256)+1);
        }
        if react {gas_heat_pass(s,us,flags);}
        if gas_error(s) {return gas_error(s);}
        left=left-us;
    }
    return 0;
}
fn gas_transport(s,ms) {
    if !s || ms<0 || ms>60000 {return -1;}
    if !ms {return 0;}
    return gas_transport_us(s,ms*1000,0);
}

fn gas_carry_pass(s,us,sync) {
    store64(s+328,gas_dt_grid(gas_size(s),us));
    gas_volume(s,2,gas_velocity_gpu(s),load64(s+40),sync);
    gas_swap(s+32);store64(s+24,-1);
    return gas_error(s);
}
// Velocity advection alone, for split integrations. Project before using
// these velocities to transport scalars in a closed domain.
fn gas_advect_velocity(s,ms) {
    if !s || ms<0 || ms>60000 {return -1;}
    let left=ms*1000;
    while left>0 {
        let peak=gas_peak_velocity(s);
        if peak<=0 {return peak;}
        let dt=gas_partition(left,gas_carry_limit(s,peak));
        if gas_carry_pass(s,dt,1) {return gas_error(s);}
        left=left-dt;
    }
    return gas_error(s);
}
fn gas_velocity_pass(s,us,peak) {
    if peak {gas_carry_pass(s,us,0);}
    let v=gas_velocity_gpu(s);let curl=load64(s+72);
    let swirl=gas_dt_rate(load64(s+200),us);
    if swirl {gas_volume(s,3,v,curl,0);}
    store64(s+328,65536-gas_sat(gas_dt_rate(load64(s+192),us)));
    store64(s+336,swirl);store64(s+344,curl);
    store64(s+352,gas_dt_rate(load64(s+176),us));
    store64(s+360,gas_dt_rate(load64(s+184),us));
    gas_volume(s,4,gas_cells_gpu(s),v,0);
    return gas_projection(s,0);
}

// Advance at most the requested microseconds and return the time consumed.
// Measure again after forces and projection so a strong impulse can split
// scalar transport further without discarding any simulation time.
fn gas_tick(s,remainingUs) {
    if !s || remainingUs<=0 || gas_error(s) {return -1;}
    let peak=gas_peak_velocity(s);
    if peak<0 {return -1;}
    let dt=gas_partition(remainingUs,gas_min(gas_thermal_limit(s),gas_carry_limit(s,peak)));
    if gas_velocity_pass(s,dt,peak) || gas_transport_us(s,dt,1) {return -1;}
    store64(s+240,gas_time_us(s)+dt);store64(s+248,gas_substeps(s)+1);
    return dt;
}
fn gas_step(s,ms) {
    if !s || ms<0 || ms>60000 {return -1;}
    let left=ms*1000;
    while left>0 {
        let dt=gas_tick(s,left);
        if dt<=0 {return -1;}
        left=left-dt;
    }
    return gas_error(s);
}
