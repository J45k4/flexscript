import "measure.flex";
import "contact.flex";
import "liquid.flex";

fn part_finite_vec(p) { return part_finite3(load64(p),load64(p+8),load64(p+16)); }
fn part_check(w) {
    let i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if !part_finite_vec(p) || !part_finite_vec(p+24) || !part_finite_vec(p+48) ||
           !part_finite_vec(p+224) || !part_finite_vec(p+248) || !part_nonneg(load64(p+272)) { return 0; }
        i=i+1;
    }
    i=0;
    while i<load64(w+368) {
        let wall=w+1536+i*320;
        if !part_finite_vec(wall) || !part_finite_vec(wall+224) || !part_finite_vec(wall+248) { return 0; }
        i=i+1;
    }
    return !part_fault(w);
}
// A conservative flight and acoustic CFL estimate evaluated on active
// leaves, plus viscosity and capillary time scales. Recompute after adaption.
fn part_suggest_dt(w,remaining) {
    if !part_positive(remaining) || part_fault(w) { return 0; }
    let dt=part_min(remaining,load64(w+232));
    if !part_count(w) { return dt; }
    let radius=part_radius(part_at(w,0)); let vmax=0; let i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if part_radius(p)<radius { radius=part_radius(p); }
        let v2=part_dot(p+24,p+24);
        if v2>vmax { vmax=v2; }
        i=i+1;
    }
    i=0;
    while i<load64(w+368) {
        let v=w+1536+i*320+24; let v2=part_dot(v,v);
        if v2>vmax { vmax=v2; }
        i=i+1;
    }
    let speed=f64_add(f64_sqrt(vmax),f64_sqrt(f64_mul(radius,part_len(w+192))));
    if load64(w+376) {
        speed=f64_add(speed,load64(w+248));
        if load64(w+256) {
            dt=part_min(dt,f64_div(f64_mul(0x3fd999999999999a,part_sq(radius)),load64(w+256)));
        }
        if load64(w+264) {
            let capillary=f64_div(f64_mul(load64(w+240),part_cube(radius)),load64(w+264));
            dt=part_min(dt,part_half(f64_sqrt(capillary)));
        }
    }
    if speed { dt=part_min(dt,f64_div(f64_mul(0x3fd999999999999a,radius),speed)); }
    return dt;
}
fn part_integrate(w,dt) {
    if load64(w+376) && !part_liquid_kick(w,dt) { return 0; }
    let i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if load64(p+80) { part_axpy(p+24,dt,w+192); }
        part_axpy(p,dt,p+24); i=i+1;
    }
    i=0;
    while i<load64(w+368) {
        let p=w+1536+i*320; part_axpy(p,dt,p+24); i=i+1;
    }
    if part_collide(w)<0 { return 0; }
    if !part_check(w) || !f64_is_finite(f64_add(part_time(w),dt)) { return part_fail(w,4); }
    part_add(w+168,dt); store64(w+176,part_ticks(w)+1);
    return 1;
}
// One caller-sized step, or a single automatically sized tick returning
// seconds consumed. Reactions accumulate until explicitly cleared.
fn part_step(w,dt) {
    if !w || !part_positive(dt) || part_adapt(w)<0 { return 0; }
    return part_integrate(w,dt);
}
fn part_tick(w,remaining) {
    if !w || !part_positive(remaining) || part_adapt(w)<0 { return 0; }
    let dt=part_suggest_dt(w,remaining);
    if !part_positive(dt) || f64_sub(remaining,dt)==remaining { return part_fail(w,4); }
    if !part_integrate(w,dt) { return 0; }
    return dt;
}
fn part_advance(w,seconds) {
    if !w || !part_nonneg(seconds) || part_fault(w) { return -1; }
    let n=0;
    while seconds>0 {
        let dt=part_tick(w,seconds);
        if !dt { return -1; }
        seconds=f64_sub(seconds,dt); n=n+1;
    }
    return n;
}
