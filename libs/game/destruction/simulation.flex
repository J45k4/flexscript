import "fracture.flex";
import "solve.flex";

// High-level simulation for a contiguous set of free fragments. Applications
// with supported attachments can instead use the stages in steps and solve.
// A slot is zero-based. The solver's body zero is reserved for the ground.
fn destruction_bodies(arena){return load64(arena+112);}
fn destruction_resting(arena){return load64(arena+144);}
fn destruction_tick(arena){return load64(arena+128);}
fn destruction_events(arena){return load64(arena+120);}
fn destruction_event(arena,i){
    if !arena || i<0 || i>=destruction_events(arena) {return 0;}
    return load64(arena+104)+i*destruction_impact_bytes();
}
fn destruction_spawn(arena,p,x,y,z,kg){
    if !arena || !p || game_abs(x)>100000000 || game_abs(y)>100000000 || game_abs(z)>100000000 {return -1;}
    let i=destruction_bodies(arena);let w=destruction_physics(arena);
    if i>=load64(arena) || load64(w+8)!=i+1 || destruction_body(w,p,x,y,z,kg)!=i+1 {return -1;}
    let s=ds_state(arena,i);store64(s+64,-1);store64(s+72,-100);store64(s+160,s);
    store64(destruction_order(arena)+i*8,i);
    destruction_pose(w,i+1,p,s);destruction_cache(arena,i,p);
    store64(arena+112,i+1);return i;
}
// Distribute a whole object's mass by measured volume. Reserve at least
// one kg per piece, and assign rounding residue to the remaining pieces.
fn destruction_spawn_all(arena,job,x,y,z,kg){
    if !arena || !destruction_ready(job) {return -1;}
    let first=destruction_bodies(arena);let n=destruction_count(job);
    if n>load64(arena)-first || kg<n || kg>100000000 {return -1;}
    let volume=destruction_total_volume6(job);let i=0;
    while i<n {
        let p=destruction_piece(job,i);let part=destruction_volume6(p);
        // Keep the product in range for very large solids.
        let divisor=1+volume/90000000000;
        let mass=1+(kg-(n-i))*(part/divisor)/(volume/divisor);
        if destruction_spawn(arena,p,x,y,z,mass)<0 {return -1;}
        volume=volume-part;kg=kg-mass;i=i+1;
    }
    return first;
}
fn ds_wake(s){
    let island=load64(s+160);
    if island {store64(island+168,0);store64(island+56,0);}
    store64(s+56,0);
}
fn destruction_push(arena,i,rx,ry,rz,jx,jy,jz){
    if !arena || i<0 || i>=destruction_bodies(arena) {return 0;}
    if !destruction_impulse(destruction_physics(arena),i+1,rx,ry,rz,jx,jy,jz) {return 0;}
    ds_wake(ds_state(arena,i));store64(arena+144,0);return 1;
}
// Push away from a world point. Reach is mm. Impulse is kg mm/s at
// the centre, decreasing to zero at the boundary. An off-centre application
// point chosen from the hull gives the piece angular momentum.
fn destruction_blast(arena,x,y,z,reach,impulse){
    if !arena || reach<1 || reach>100000000 || impulse<1 || impulse>50000000000 ||
       game_abs(x)>100000000 || game_abs(y)>100000000 || game_abs(z)>100000000 {return 0;}
    let i=0;let hit=0;
    while i<destruction_bodies(arena){
        let s=ds_state(arena,i);let p=ds_shape(arena,i);
        let dx=game_x(s)-x;let dy=game_y(s)-y;let dz=game_z(s)-z;
        let dist=fixed3_root(dx*dx+dy*dy+dz*dz);
        if dist<reach {
            let force=impulse*(reach-dist)/reach;
            if !dist {dy=1;dist=1;}
            let point=destruction_point(p,i%destruction_vertices(p));let centre=destruction_center(p);
            let arm=ph_scratch(destruction_physics(arena));
            destruction_rotate(arm,s+24,(game_x(point)-game_x(centre))/8,
                (game_y(point)-game_y(centre))/8,(game_z(point)-game_z(centre))/8,1);
            hit=hit+destruction_push(arena,i,game_x(arm),game_y(arm),game_z(arm),
                dx*force/dist,dy*force/dist,dz*force/dist);
        }
        i=i+1;
    }
    return hit;
}
fn ds_events(arena,first,n){
    let w=destruction_physics(arena);let tick=destruction_tick(arena);
    let g=destruction_surface(arena);let i=first;
    while i<n {
        let s=ds_state(arena,load64(ph_contact(w,i)+8)-1);
        if load64(s+64)<0 {store64(s+64,tick);}
        destruction_collect(arena,i,tick);i=i+1;
    }
    i=0;
    while i<destruction_bodies(arena){
        let s=ds_state(arena,i);let work=destruction_work(arena,i);
        if work>=500 {
            let count=destruction_events(arena);let serial=load64(arena+136);
            // After a successful dent the same body has a 24-tick cooldown.
            // At most one event per body can be emitted in a tick.
            if count>=load64(arena) {return 0;}
            let mark=load64(arena+104)+count*destruction_impact_bytes();
            if destruction_impact(g,mark,tick,game_x(s+128),game_z(s+128),work,
                destruction_radius(ds_shape(arena,i)),load64(s+256),load64(s+264),serial){
                store64(s+72,tick);store64(arena+120,count+1);store64(arena+136,serial+1);
                let reach=destruction_impact_radius(mark)*3+220;let k=0;
                while k<destruction_bodies(arena){
                    let b=ds_state(arena,k);
                    if load64(b+80)<=game_x(mark)+reach && load64(b+104)>=game_x(mark)-reach &&
                       load64(b+96)<=game_z(mark)+reach && load64(b+120)>=game_z(mark)-reach {ds_wake(b);}
                    k=k+1;
                }
            }
        }
        i=i+1;
    }
    return 1;
}
fn ds_pass(arena,rate){
    if !destruction_begin_pairs(arena,rate) {return 0;}
    let pair=destruction_next_pair(arena);
    while pair {
        destruction_join(arena,ds_state(arena,load64(pair)),ds_state(arena,load64(pair+8)));
        pair=destruction_next_pair(arena);
    }
    let first=destruction_solve(arena);if first<0 {return 0;}
    let n=load64(destruction_physics(arena)+24);
    if n>first && !ds_events(arena,first,n) {return 0;}
    let i=0;
    while i<destruction_bodies(arena){
        if destruction_moving(arena,i) && !destruction_integrate(arena,i) {return 0;}
        i=i+1;
    }
    return 1;
}
// One 60 Hz tick. The impact list is borrowed until the next step or reset.
fn destruction_step(arena){
    if !arena {return 0;}
    let g=destruction_surface(arena);let n=destruction_bodies(arena);
    store64(arena+120,0);store64(arena+128,destruction_tick(arena)+1);
    destruction_step_ground(g);
    if !n {return 1;}
    // An external cut may have removed the ground supporting a pile.
    if destruction_ground_version(g)!=load64(arena+208) {
        let i=0;while i<n {ds_wake(ds_state(arena,i));i=i+1;}
        store64(arena+144,0);
    }
    if destruction_resting(arena)==n && !destruction_peak(g) {return 1;}
    let rates=destruction_begin_step(arena,n,n,0);if !rates {return 0;}
    let rate=2;
    while rate<=8 {
        if rates&rate {
            let remaining=rate;
            while remaining {if !ds_pass(arena,rate) {return 0;}remaining=remaining-1;}
        }
        rate=rate*2;
    }
    store64(arena+208,destruction_ground_version(g));
    return destruction_end_step(arena,36)>=0;
}
