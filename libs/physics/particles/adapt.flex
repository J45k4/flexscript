import "base.flex";

// A moving spherical focus. Hysteresis keeps the tree unchanged in the band.
// Depth zero requests coarsening everywhere. Frozen trees still simulate.
fn part_focus(w,x,y,z,inner,outer,depth) {
    if !part_finite3(x,y,z) || depth<0 || depth>6 || !part_nonneg(inner) ||
       !part_nonneg(outer) || f64_lt(outer,inner) { return 0; }
    part_vec(w+272,x,y,z); store64(w+296,inner); store64(w+304,outer);
    store64(w+312,depth); store64(w+328,1); store64(w+400,0); return w;
}
// Rigid roots cannot split or be recycled. Sample the centre on every
// adaptive tick so a moving collider carries its refinement zone with it.
fn part_follow(w,p,inner,outer,depth) {
    let base=load64(w+24);
    if p<base || p>=base+320*load64(w+32) || (p-base)%320 || part_kind(p)!=4 { return 0; }
    if !part_focus(w,load64(p),load64(p+8),load64(p+16),inner,outer,depth) { return 0; }
    store64(w+400,p); return w;
}
fn part_freeze(w) { store64(w+328,0); return w; }
fn part_merge_speed(w,speed) {
    if !part_nonneg(speed) { return 0; }
    store64(w+320,speed); return w;
}
fn part_spin_energy(p) {
    if !load64(p+96) { return 0; }
    return part_half(f64_div(part_dot(p+48,p+48),load64(p+96)));
}
fn part_inherit(a,b) {
    part_copy(a+280,b+280); store64(a+304,load64(b+304)); store64(a+312,part_material(b));
    return a;
}
fn part_same_material(a,b) {
    let i=280;
    while i<320 {
        if load64(a+i)!=load64(b+i) { return 0; }
        i=i+8;
    }
    return 1;
}

// Octet centres are at (+/-R/2,+/-R/2,+/-R/2). Each child has M/8
// and R/2. The octet's inertia including orbital motion is 3/2 of the
// parent inertia, so 2/3 spin preserves L. Store the missing kinetic
// energy in a passive reservoir to make the round trip conservative.
fn part_split_leaf(w,p) {
    let m=f64_mul(part_mass(p),0x3fc0000000000000);
    let r=part_half(part_radius(p));
    if part_count(w)+7>load64(w) || !part_valid_size(m,r) {
        store64(w+352,part_deferred(w)+1); return 0;
    }
    let eighth=0x3fc0000000000000;
    let spin=part_scale(w+512,p+48,part_ratio(2,3));
    let reserve=f64_mul(eighth,f64_add(load64(p+272),f64_div(part_spin_energy(p),part_i(3))));
    let i=0;
    while i<8 {
        let q=part_size(part_take(w),m,r);
        store64(p+136+8*i,q); store64(q+128,p);
        store64(q+104,part_kind(p)); store64(q+112,part_level(p)+1);
        part_inherit(q,p);
        let x=r; let y=r; let z=r;
        if !(i&1) { x=part_neg(r); }
        if !(i&2) { y=part_neg(r); }
        if !(i&4) { z=part_neg(r); }
        let arm=part_vec(w+536,x,y,z);
        part_copy(q,p); part_axpy(q,part_one(),arm);
        part_cross(q+24,spin,arm); part_axpy(q+24,part_one(),p+24);
        part_copy(q+48,spin); store64(q+272,reserve);
        store64(q+208,part_density(p)); store64(q+216,part_pressure(p));
        part_scale(q+224,p+224,eighth); part_scale(q+248,p+248,eighth);
        i=i+1;
    }
    store64(w+72,part_count(w)+7); store64(w+336,part_splits(w)+1);
    return 1;
}
fn part_refine(w,p) {
    if part_kind(p)==4 || part_level(p)>=load64(w+312) { return 0; }
    if !part_child(p,0) {
        if part_dist2(p,w+272)>part_sq(load64(w+296)) || !part_split_leaf(w,p) { return 0; }
    }
    let i=0;
    while i<8 { part_refine(w,part_child(p,i)); i=i+1; }
    return 0;
}

// Only sibling leaves may merge. Keep dispersed spray and energetic
// rotating groups resolved if a parent could not carry their momentum
// without creating kinetic energy. The scratch trial is committed at once.
fn part_try_merge(w,p) {
    let outside=part_level(p)<load64(w+312);
    let bound=part_sq(load64(w+304));
    let centre=part_zero(w+512,120); let v=centre+24; let spin=v+24;
    let j=spin+24; let torque=j+24; let arm=torque+24; let dv=arm+24; let tmp=dv+24;
    let a=part_child(p,0);
    let i=0;
    while i<8 {
        let q=part_child(p,i);
        if part_child(q,0) || !part_same_material(a,q) || (outside && part_dist2(q,w+272)<=bound) { return 0; }
        part_axpy(centre,0x3fc0000000000000,part_diff(arm,q,a));
        part_axpy(v,0x3fc0000000000000,part_diff(dv,q+24,a+24));
        i=i+1;
    }
    part_axpy(centre,part_one(),a); part_axpy(v,part_one(),a+24);
    if outside && part_dist2(centre,w+272)<=bound { return 0; }
    let energy=0; let maxD2=part_sq(f64_mul(0x3ff4000000000000,part_radius(p)));
    let maxV2=part_sq(load64(w+320));
    let rho=0; let pressure=0;
    i=0;
    while i<8 {
        let q=part_child(p,i);
        part_diff(arm,q,centre); part_diff(dv,q+24,v);
        let v2=part_dot(dv,dv);
        if part_dot(arm,arm)>maxD2 || (maxV2 && v2>maxV2) { return 0; }
        part_axpy(spin,part_mass(q),part_cross(tmp,arm,dv));
        part_axpy(spin,f64_div(part_one(),load64(q+96)),q+48);
        part_axpy(j,part_one(),q+224); part_axpy(torque,part_one(),q+248);
        part_axpy(torque,part_one(),part_cross(tmp,arm,q+224));
        energy=f64_add(energy,f64_add(part_half(f64_mul(part_mass(q),v2)),f64_add(part_spin_energy(q),load64(q+272))));
        rho=f64_add(rho,part_density(q)); pressure=f64_add(pressure,part_pressure(q));
        i=i+1;
    }
    part_scale(spin,spin,load64(p+96));
    let required=part_half(f64_div(part_dot(spin,spin),load64(p+96)));
    let reserve=f64_sub(energy,required);
    if f64_lt(reserve,part_neg(f64_mul(required,0x3db0000000000000))) { return 0; }
    part_copy(p,centre); part_copy(p+24,v); part_copy(p+48,spin); part_inherit(p,a);
    part_copy(p+224,j); part_copy(p+248,torque);
    store64(p+272,part_max(0,reserve));
    store64(p+208,f64_mul(rho,0x3fc0000000000000)); store64(p+216,f64_mul(pressure,0x3fc0000000000000));
    i=0;
    while i<8 {
        part_release(w,part_child(p,i)); store64(p+136+8*i,0); i=i+1;
    }
    store64(w+72,part_count(w)-7); store64(w+344,part_merges(w)+1);
    return 1;
}
fn part_restrict(w,p) {
    if !part_child(p,0) { return 0; }
    let i=0;
    while i<8 { part_restrict(w,part_child(p,i)); i=i+1; }
    return part_try_merge(w,p);
}
fn part_collect(w,p,k) {
    if !part_child(p,0) { store64(load64(w+64)+k*8,p); return k+1; }
    let i=0;
    while i<8 { k=part_collect(w,part_child(p,i),k); i=i+1; }
    return k;
}
fn part_adapt(w) {
    if part_fault(w) { return -1; }
    if !load64(w+328) { return 0; }
    if load64(w+400) { part_copy(w+272,load64(w+400)); }
    let old=part_merges(w)+part_splits(w); let i=0;
    while i<part_root_count(w) { part_restrict(w,part_root(w,i)); i=i+1; }
    i=0;
    while i<part_root_count(w) { part_refine(w,part_root(w,i)); i=i+1; }
    let events=part_merges(w)+part_splits(w)-old;
    if events {
        let k=0; i=0;
        while i<part_root_count(w) { k=part_collect(w,part_root(w,i),k); i=i+1; }
        store64(w+120,0);
    }
    return events;
}
