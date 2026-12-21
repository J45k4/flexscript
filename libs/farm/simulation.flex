// Fixed-tick, independent lattice impacts. The sample index, not its shard
// number or scheduling order, selects the initial conditions.
import "../physics/structure.flex";

// Reuse one six-node world per shard. The first five nodes form a beam.
// The sixth strikes it off-centre. Positions and speeds use solver units.
fn farm_impact_world() {return st_world(6,4);}
fn farm_sample(x) {return (1103515245*x+12345)&2147483647;}
fn farm_impact_header() {
    return "run,speed,y,z,yield_per_mille,failure_per_mille,contacts,broken,first_break_tick,tip_dx,tip_vx,momentum_x\n";
}
// Caller supplies a farm_impact_world() and a 12-word row. The same API
// works for a single replay or an ensemble outside the job scheduler.
fn farm_impact(world,seed,run,steps,row) {
    if !world || !row || run<0 || run>=1000000 || seed<0 || seed>2147483647 || steps<1 || steps>10000 {return 0;}
    let x=farm_sample(seed+run*7919);
    let speed=350+x%2251;
    x=farm_sample(x);let y=x%3201-1600;
    x=farm_sample(x);let z=x%1201-600;
    x=farm_sample(x);let yield=40+x%50;
    x=farm_sample(x);let failure=160+x%260;
    store64(world+24,0);store64(world+48,0);store64(world+56,0);
    let i=0;
    while i<5 {
        st_init(world,i,i*10000,0,0,2000);
        if i && !st_link(world,i-1,i,yield,failure,110,24) {return 0;}
        i=i+1;
    }
    let striker=st_init(world,5,-9000,y,z,2000);
    store64(striker+24,speed);
    let broken=0;let first=0;i=0;
    while i<steps {
        let count=st_step(world);
        if count && !first {first=i+1;}
        broken=broken+count;i=i+1;
    }
    let momentum=0;i=0;
    while i<6 {momentum=momentum+load64(st_node(world,i)+24);i=i+1;}
    let tip=st_node(world,4);
    store64(row,run);store64(row+8,speed);store64(row+16,y);store64(row+24,z);
    store64(row+32,yield);store64(row+40,failure);store64(row+48,load64(world+56));
    store64(row+56,broken);store64(row+64,first);store64(row+72,load64(tip)-40000);
    store64(row+80,load64(tip+24));store64(row+88,momentum);
    return momentum==speed;
}
