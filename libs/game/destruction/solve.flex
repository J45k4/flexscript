import "steps.flex";

// Sample relative speed at the contact, including the rotating fragment
// and the vertical velocity of the ground, before the solver changes it.
fn ds_prepare_soil(arena,c,strike){
    store64(strike,0);
    if !destruction_peak(destruction_surface(arena)) && !ph_lt(0x3eb33333,load64(c+176)) {return 0;}
    let v=ph_scratch(destruction_physics(arena));let b=ph_body(destruction_physics(arena),load64(c+8));
    ph_point_velocity(v,b,c+128,v+24);
    let floorSpeed=game_ph_metres(destruction_velocity(destruction_surface(arena),game_ph_mm(load64(c+16)),game_ph_mm(load64(c+32))));
    store64(v+8,ph_sub(load64(v+8),floorSpeed));
    let approach=ph_neg(ph_vdot(v,c+40));
    let bounce=0;
    if ph_lt(0x3f000000,approach) {bounce=ph_mul(approach,load64(destruction_physics(arena)+160));}
    store64(c+176,ph_add(bounce,ph_mul(floorSpeed,load64(c+48))));
    // Static support, rolling and the small rocking of a pile do no work
    // on the permanent surface. A fresh hard bounce can make another dent.
    if !ph_lt(0x4019999a,approach) {return 0;}
    store64(strike,ph_mul(0x3f000000,ph_sub(approach,bounce)));
    ph_mad(v,v,c+40,approach);
    store64(strike+8,game_ph_mm(game_x(v)));
    store64(strike+16,game_ph_mm(game_z(v)));
}

// Set the rate before generating contacts. Halving the time step also
// halves the exponent of air drag. Use the same binary32 factors on all
// platforms. The returned index separates pair contacts from ground hits.
fn destruction_solve(arena){
    let w=destruction_physics(arena);let rate=load64(arena+184);
    if !rate || load64(w+192) {return -1;}
    let dt=0x3c088889;let linear=0x3f7fc000;let angular=0x3f7f4000;
    let r=2;
    while r<rate {
        r=r*2;dt=ph_mul(dt,0x3f000000);
        linear=ph_sqrt(linear);angular=ph_sqrt(angular);
    }
    store64(w+120,dt);
    let first=load64(w+24);let i=0;
    while i<load64(arena+112) {
        let id=ds_id(arena,i);let s=ds_state(arena,id);
        if load64(s+280)==rate && !load64(s+272) && destruction_awake(s) {
            let b=ds_body(arena,id);
            ph_forces(w,b);
            ph_scale(b+64,b+64,linear);
            let spin=ph_vdot(b+88,b+88);let drag=angular;
            if ph_lt(0x42440000,spin) {drag=ph_mul(0x40e00000,ph_rsqrt(spin));}
            ph_scale(b+88,b+88,drag);
            destruction_ground_contacts(arena,id);
        }
        i=i+1;
    }
    let n=load64(w+24);
    if load64(w+192) {return -1;}
    i=0;while i<n {
        let c=ph_contact(w,i);
        ph_contact_prepare(w,c);
        if i>=first {ds_prepare_soil(arena,c,destruction_strikes(arena)+i*24);}
        i=i+1;
    }
    // A large plate can be resting on a much lighter aircraft panel.
    // Converge these mixed stacks further without slowing flight or the
    // high-rate landing substeps.
    let passes=load64(w+168);
    if load64(arena+192) && rate==2 && first && n>first {passes=passes*2;}
    let pass=0;
    while n && pass<passes {
        i=0;while i<n {ph_contact_solve(w,ph_contact(w,i));i=i+1;}
        pass=pass+1;
    }
    return first;
}
// Sum the work done over a contact patch. The point that took the
// largest impulse determines the origin and direction of the furrow.
fn destruction_collect(arena,i,now){
    let c=ph_contact(destruction_physics(arena),i);
    let s=ds_state(arena,load64(c+8)-1);
    store64(s+184,ph_add(load64(s+184),load64(c+72)));
    let strike=destruction_strikes(arena)+i*24;
    if load64(strike) && now-load64(s+72)>23 {
        // Jn * (incoming - rebound speed) / 2 is the work dissipated.
        let work=game_ph_round(ph_mul(load64(strike),load64(c+72)));
        store64(s+248,load64(s+248)+work);
        if work>load64(s+152) {
            let k=0;
            while k<24 {store64(s+128+k,game_ph_mm(load64(c+16+k)));k=k+8;}
            store64(s+152,work);
            gr_copy(s+256,strike+8,16);
        }
    }
}
// Apply ground drag and consume the accumulated work once per body.
fn destruction_work(arena,i){
    let s=ds_state(arena,i);let work=load64(s+248);
    // Wet soil resists rolling and lateral slip in proportion to the
    // load it carried. Sum the impulses first so extra contact points
    // and shorter substeps do not make a piece stickier.
    if load64(s+184) {
        let b=ds_body(arena,i);
        let dv=ph_min(0x3f800000,ph_mul(load64(s+184),load64(b+112)));
        let drag=ph_rcp(ph_add(0x3f800000,ph_mul(dv,0x3da3d70a)));
        store64(b+64,ph_mul(load64(b+64),drag));
        store64(b+80,ph_mul(load64(b+80),drag));
        ph_scale(b+88,b+88,ph_rcp(ph_add(0x3f800000,ph_mul(dv,0x3e4ccccd))));
        store64(s+184,0);
    }
    if work {store64(s+152,0);store64(s+248,0);}
    return work;
}
fn destruction_moving(arena,id){
    let s=ds_state(arena,id);
    if load64(s+280)!=load64(arena+184) || !destruction_awake(s) {return 0;}
    let b=ds_body(arena,id);
    // A neighbouring fragment can knock a supported piece loose.
    if load64(s+272) && ph_vdot(b+64,b+64) {store64(s+272,0);}
    return !load64(s+272);
}
fn destruction_integrate(arena,id){
    let w=destruction_physics(arena);let b=ds_body(arena,id);
    if !ph_integrate(w,b) {return 0;}
    ph_cache_body(b);
    let p=ds_shape(arena,id);
    if !destruction_pose(w,id+1,p,ds_state(arena,id)) {return 0;}
    return destruction_cache(arena,id,p);
}
