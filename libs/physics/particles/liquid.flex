import "grid.flex";

// Weakly compressible 3D SPH. At rest the particle spacing is 2r. The
// cubic B-spline kernel has support 2h, h = ri+rj for a symmetric pair.
fn part_kernel_norm(h) { return f64_div(0x3fd45f306dc9c883,part_cube(h)); }
fn part_kernel(d,h) {
    let q=f64_div(d,h);
    if q>=0x4000000000000000 { return 0; }
    let f=0;
    if q<part_one() {
        f=f64_add(part_one(),f64_mul(part_sq(q),f64_sub(f64_mul(0x3fe8000000000000,q),0x3ff8000000000000)));
    } else { f=f64_mul(0x3fd0000000000000,part_cube(f64_sub(0x4000000000000000,q))); }
    return f64_mul(part_kernel_norm(h),f);
}
// Positive value of -dW/dd.
fn part_kernel_slope(q,h) {
    if q>=0x4000000000000000 { return 0; }
    let f=0;
    if q<part_one() { f=f64_mul(q,f64_sub(0x4008000000000000,f64_mul(0x4002000000000000,q))); }
    else { f=f64_mul(0x3fe8000000000000,part_sq(f64_sub(0x4000000000000000,q))); }
    return f64_mul(f64_div(part_kernel_norm(h),h),f);
}
// Sampling one coarse centre as a single large mass at a fine interface
// can pressurise a motionless lattice. Integrate over virtual octants of
// the larger parcel instead. An early support test is conservative because
// a child adds sqrt(3)*R/2 of offset while support shrinks by R. Each
// level contributes the mean kernel, hence a single symmetric weight for
// both particles. With n supplied, return the projected radial derivative.
fn part_octant_kernel(x,y,z,r,big,level,n) {
    let h=f64_add(r,big);
    let d2=f64_add(f64_add(part_sq(x),part_sq(y)),part_sq(z));
    if d2>=part_sq(part_twice(h)) { return 0; }
    if level<6 && big>=part_twice(r) {
        let half=part_half(big); let total=0; let i=0;
        while i<8 {
            let a=half; let b=half; let c=half;
            if i&1 { a=part_neg(a); }
            if i&2 { b=part_neg(b); }
            if i&4 { c=part_neg(c); }
            total=f64_add(total,part_octant_kernel(f64_add(x,a),f64_add(y,b),f64_add(z,c),r,half,level+1,n));
            i=i+1;
        }
        return f64_mul(0x3fc0000000000000,total);
    }
    let d=f64_sqrt(d2);
    if !n { return part_kernel(d,h); }
    if !d { return 0; }
    let dot=f64_add(f64_add(f64_mul(load64(n),x),f64_mul(load64(n+8),y)),f64_mul(load64(n+16),z));
    return f64_mul(f64_div(dot,d),part_kernel_slope(f64_div(d,h),h));
}
fn part_kernel_pair(a,b,n,d,h) {
    let r=part_radius(a); let big=part_radius(b);
    if big<r { let tmp=big; big=r; r=tmp; }
    if big<part_twice(r) {
        if !n { return part_kernel(d,h); }
        return part_kernel_slope(f64_div(d,h),h);
    }
    let x=f64_sub(load64(a),load64(b)); let y=f64_sub(load64(a+8),load64(b+8));
    let z=f64_sub(load64(a+16),load64(b+16));
    return part_max(0,part_octant_kernel(x,y,z,r,big,0,n));
}
fn part_sample_density(w) {
    let count=part_neighbors(w,1);
    if count<0 { return 0; }
    let i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if part_kind(p)==2 { store64(p+208,f64_mul(part_mass(p),part_kernel_norm(part_twice(part_radius(p))))); }
        i=i+1;
    }
    i=0;
    while i<count {
        let edge=part_pair(w,i); let a=load64(edge); let b=load64(edge+8);
        let kernel=part_kernel_pair(a,b,0,f64_sqrt(part_dist2(a,b)),f64_add(part_radius(a),part_radius(b)));
        part_add(a+208,f64_mul(kernel,part_mass(b))); part_add(b+208,f64_mul(kernel,part_mass(a)));
        i=i+1;
    }
    // Gauge pressure vanishes at an under-supported free surface.
    let c2=part_sq(load64(w+248)); i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if part_kind(p)==2 {
            let rho=part_density(p);
            let pressure=f64_mul(c2,part_max(0,f64_sub(rho,load64(w+240))));
            if !part_positive(rho) || !part_nonneg(pressure) { return part_fail(w,4); }
            store64(p+216,pressure);
        }
        i=i+1;
    }
    return 1;
}

// Opposite central impulses preserve linear and angular momentum. The
// core removes the zero-gradient coincidence of two isolated samples.
// Optional cohesion attracts only across the outer half of the kernel.
fn part_liquid_pair(w,a,b,dt) {
    let n=part_diff(w+512,a,b); let d=part_unit(n);
    if !d {
        part_diff(n,b+24,a+24);
        if !part_unit(n) { part_vec(n,part_one(),0,0); }
    }
    let h=f64_add(part_radius(a),part_radius(b)); let q=f64_div(d,h);
    let slope=part_kernel_pair(a,b,n,d,h);
    let weight=f64_mul(f64_mul(part_mass(a),part_mass(b)),slope);
    let reduced=f64_div(part_one(),f64_add(load64(a+80),load64(b+80)));
    let pa=f64_div(part_pressure(a),part_sq(part_density(a)));
    let pb=f64_div(part_pressure(b),part_sq(part_density(b)));
    let force=f64_mul(weight,f64_add(pa,pb));
    if q<0x3fe0000000000000 {
        let core=f64_mul(part_sq(load64(w+248)),part_sq(f64_sub(part_one(),part_twice(q))));
        force=f64_add(force,f64_mul(reduced,f64_div(core,h)));
    } else if q>part_one() && load64(w+264) {
        let u=f64_sub(part_twice(q),0x4008000000000000);
        let attraction=f64_mul(f64_mul(load64(w+264),h),part_sq(f64_sub(part_one(),part_sq(u))));
        // Weight by the two represented volumes relative to h^6.
        let ratio=f64_div(f64_mul(part_twice(part_radius(a)),part_twice(part_radius(b))),part_sq(h));
        force=f64_sub(force,f64_mul(attraction,part_cube(ratio)));
    }
    let j=f64_mul(dt,force);
    if load64(w+256) && d {
        // Central projection of velocity diffusion in three dimensions.
        // Never exchange more than needed to cancel pairwise normal slip.
        let rho=part_half(f64_add(part_density(a),part_density(b)));
        let viscosity=f64_mul(0x4024000000000000,f64_mul(dt,load64(w+256)));
        let k=f64_div(f64_mul(viscosity,weight),f64_mul(d,rho));
        let vn=part_dot(n,part_diff(w+536,a+24,b+24));
        j=f64_sub(j,f64_mul(vn,part_min(reduced,k)));
    }
    part_axpy(a+24,f64_mul(load64(a+80),j),n);
    part_axpy(b+24,part_neg(f64_mul(load64(b+80),j)),n);
    return 0;
}
fn part_liquid_kick(w,dt) {
    if !part_sample_density(w) { return 0; }
    let i=0;
    while i<part_pairs(w) {
        let edge=part_pair(w,i);
        part_liquid_pair(w,load64(edge),load64(edge+8),dt);
        i=i+1;
    }
    return 1;
}
