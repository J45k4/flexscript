import "support.flex";

// Optional staged stepping allows gameplay to break a joint on contact,
// modify velocity in a force field or route impact sounds before the next
// solve. The convenience step in simulation.flex uses this same path.
// Slot order is independent of the broad phase's spatially sorted list.
// An optional reserved gap follows the first prefix live slots.
fn ds_id(arena,i){
    if i<load64(arena+192) {return i;}
    return i+load64(arena+200);
}
fn ds_body(arena,i){return ph_body(destruction_physics(arena),i+1);}

// Rebuild contact islands each tick. A stack can sleep only as a unit,
// and any new collision wakes it. A flying shard cannot sleep at its apex.
fn destruction_awake(s){return !load64(s+160) || load64(load64(s+160)+168)<DS_QUIET;}
fn ds_still(s,b,travel){
    // Measure the full half-second settling window. This tolerates tiny
    // solver oscillations, but a slowly sliding or rolling body stays live.
    if ph_lt(game_ph_metres(160),ph_vdot(b+64,b+64)) || ph_lt(game_ph_metres(90),ph_vdot(b+88,b+88)) {return 0;}
    let start=s+192;
    if !load64(s+56) || load64(s+56)==DS_QUIET {gr_copy(start,s,56);}
    if ds_distance(start,s)>travel {return 0;}
    let k=24;let change=0;
    while k<56 {
        let d=load64(start+k)-load64(s+k);change=change+d*d;
        k=k+8;
    }
    return change<400000000;
}
fn destruction_join(arena,a,b){
    let x=load64(a+160);let y=load64(b+160);
    if x==y {return 0;}
    store64(x+168,game_min(load64(x+168),load64(y+168)));
    store64(x+176,load64(x+176)|load64(y+176));
    let i=0;
    while i<load64(arena+112) {
        let id=ds_id(arena,i);let s=ds_state(arena,id);if load64(s+160)==y {store64(s+160,x);}
        i=i+1;
    }
}

// A fast landing needs 240 or 480 Hz. An unrelated pile or a body high
// in the air stays at 120 Hz.
fn ds_landing_rate(arena,id,s){
    if load64(s+88)>=1400 || !destruction_awake(s) {return 2;}
    let v=ds_body(arena,id)+64;let speed2=ph_vdot(v,v);
    if ph_lt(0x44440000,speed2) {return 8;} // 28 m/s
    if ph_lt(0x43440000,speed2) {return 4;} // 14 m/s
    return 2;
}
fn ds_swept(arena){
    let i=0;
    while i<load64(arena+112) {
        let v=ds_body(arena,ds_id(arena,i))+64;
        let speed=game_ph_mm(ph_sqrt(ph_vdot(v,v)));
        let spin=game_ph_mm(ph_sqrt(ph_vdot(v+24,v+24)));
        // A vertex moves at most the translation plus arc length. Add
        // skin for gravity, split correction and rounding.
        store64(ds_state(arena,ds_id(arena,i))+288,110+(speed+spin*load64(ds_shape(arena,ds_id(arena,i))+104)/1000)/60);
        i=i+1;
    }
}
fn ds_rate(arena,rate){
    let i=0;let head=0;let tail=0;
    while i<load64(arena+112) {
        let s=ds_state(arena,ds_id(arena,i));
        if load64(s+280)==rate {store64(destruction_queue(arena)+tail,s);tail=tail+8;}
        i=i+1;
    }
    while head<tail {
        let a=load64(destruction_queue(arena)+head);head=head+8;
        i=0;
        while i<load64(arena+112) {
            let b=ds_state(arena,ds_id(arena,i));
            if load64(b+280)<rate {
                let r=load64(a+288)+load64(b+288);
                if load64(a+80)<=load64(b+104)+r && load64(b+80)<=load64(a+104)+r &&
                   load64(a+96)<=load64(b+120)+r && load64(b+96)<=load64(a+120)+r &&
                   load64(a+88)<=load64(b+112)+r && load64(b+88)<=load64(a+112)+r {
                    store64(b+280,rate);store64(destruction_queue(arena)+tail,b);tail=tail+8;
                }
            }
            i=i+1;
        }
    }
    return tail;
}

// A broad plate can bridge a hole. Check the coarse nodes spanning its
// whole footprint, including those just beyond the supported corners.
fn ds_moving(arena,s){
    let g=destruction_surface(arena);let stride=load64(g)/8+1;let wavePixels=destruction_waves(g);
    let left=game_max(0,(load64(s+80)-load64(g+8))/1600);
    let right=game_min(stride-1,(load64(s+104)-load64(g+8)+1599)/1600);
    let row=game_max(0,(load64(s+96)-load64(g+16))/1600);
    let last=game_min(stride-1,(load64(s+120)-load64(g+16)+1599)/1600);
    while row<=last {
        let p=wavePixels+4*(stride*row+left);
        let end=wavePixels+4*(stride*row+right);
        while p<=end {
            if game_abs(sa_s16(p+2))>45 || game_abs(sa_s16(p))>20 {return 1;}
            p=p+4;
        }
        row=row+1;
    }
    return 0;
}

fn ds_wake_on_wave(arena){
    let i=0;
    while i<load64(arena+112) {
        let id=ds_id(arena,i);let s=ds_state(arena,id);
        if (id<load64(arena+192) || !load64(s+272)) && load64(s+56) && load64(s+88)<=681+destruction_peak(destruction_surface(arena)) && ds_moving(arena,s) {
            store64(load64(s+160)+168,0);
        }
        i=i+1;
    }
}

// Prepare a 60 Hz tick. The returned bit mask selects 2, 4 and/or 8
// substeps. Each body runs at just one rate. Connected groups always
// use the fastest rate needed for a potential collision.
fn destruction_begin_step(arena,n,prefix,gap){
    if !arena || n<1 || n>load64(arena) || prefix<0 || prefix>n || gap<0 ||
       (prefix<n && gap>load64(arena)-n) {return 0;}
    store64(arena+112,n);store64(arena+192,prefix);store64(arena+200,gap);
    let i=0;let fastest=2;
    while i<load64(arena+112) {
        let id=ds_id(arena,i);let s=ds_state(arena,id);
        if !ds_shape(arena,id) || id+1>=load64(destruction_physics(arena)+8) {return 0;}
        // Keep sleeping islands linked. Hitting a support must wake the
        // pieces it carries even if they do not touch the incoming shard.
        if load64(s+56)<DS_QUIET {store64(s+160,s);}
        store64(s+168,load64(s+56));store64(s+176,0);
        let rate=ds_landing_rate(arena,id,s);
        store64(s+280,rate);fastest=game_max(fastest,rate);
        i=i+1;
    }
    if destruction_peak(destruction_surface(arena)) {ds_wake_on_wave(arena);}
    let rates=2;
    if fastest>2 {
        ds_swept(arena);
        if fastest==8 {ds_rate(arena,8);rates=rates|8;}
        if ds_rate(arena,4) {rates=rates|4;}
    }
    return rates;
}

// Sort once per pass. Yield touching pairs so an application can release
// a supported assembly before the solver transfers the impulse.
fn destruction_begin_pairs(arena,rate){
    if !arena || (rate!=2 && rate!=4 && rate!=8) {return 0;}
    let w=destruction_physics(arena);store64(w+24,0);
    let wreckOrder=destruction_order(arena);
    let i=1;
    while i<load64(arena+112) {
        let id=load64(wreckOrder+i*8);let j=i;
        let lo=load64(ds_state(arena,id)+80);
        while j && load64(ds_state(arena,load64(wreckOrder+(j-1)*8))+80)>lo {
            store64(wreckOrder+j*8,load64(wreckOrder+(j-1)*8));j=j-1;
        }
        store64(wreckOrder+j*8,id);i=i+1;
    }
    store64(arena+152,0);store64(arena+160,1);store64(arena+184,rate);return 1;
}
fn destruction_next_pair(arena){
    let i=load64(arena+152);let j=load64(arena+160);let rate=load64(arena+184);
    let order=destruction_order(arena);let n=load64(arena+112);
    while i<n {
        let a=load64(order+i*8);let x=ds_state(arena,a);
        while load64(x+280)==rate && j<n && load64(ds_state(arena,load64(order+j*8))+80)<=load64(x+104) {
            let b=load64(order+j*8);let y=ds_state(arena,b);j=j+1;
            if load64(y+280)==rate && (!load64(x+272) || !load64(y+272)) &&
               load64(x+112)>=load64(y+88) && load64(y+112)>=load64(x+88) &&
               load64(x+120)>=load64(y+96) && load64(y+120)>=load64(x+96) &&
               (destruction_awake(x) || destruction_awake(y)) && destruction_touch(arena,a,b) {
                if load64(destruction_physics(arena)+192) {return 0;}
                store64(arena+152,i);store64(arena+160,j);
                store64(arena+168,a);store64(arena+176,b);return arena+168;
            }
        }
        i=i+1;j=i+1;
    }
    store64(arena+152,n);return 0;
}

// Commit sleep state after the final substep. The travel threshold is mm
// over a half-second. A negative result indicates an invalid threshold.
fn destruction_end_step(arena,travel){
    if !arena || travel<1 {return -1;}
    let i=0;
    while i<load64(arena+112) {
        let id=ds_id(arena,i);let s=ds_state(arena,id);let b=ds_body(arena,id);
        if destruction_awake(s) && (!load64(load64(s+160)+176) || !ds_still(s,b,travel)) {
            store64(load64(s+160)+168,-1);
        }
        i=i+1;
    }
    i=0;let resting=0;
    while i<load64(arena+112) {
        let id=ds_id(arena,i);let s=ds_state(arena,id);
        let quiet=load64(load64(s+160)+168)+1;
        store64(s+56,game_min(quiet,DS_QUIET));
        if quiet>=DS_QUIET {
            if quiet==DS_QUIET {gr_zero(ds_body(arena,id)+64,48);}
            resting=resting+1;
        }
        i=i+1;
    }
    store64(arena+144,resting);return resting;
}
