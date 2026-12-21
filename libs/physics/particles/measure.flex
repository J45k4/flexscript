import "adapt.flex";

// Domain integrals over dynamic leaves, including finite-mass rigid spheres.
fn part_total_mass(w) {
    let total=0; let i=0;
    while i<part_count(w) { total=f64_add(total,part_mass(part_at(w,i))); i=i+1; }
    return total;
}
fn part_volume(w) {
    let total=0; let i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if part_kind(p)==2 { total=f64_add(total,f64_div(part_mass(p),load64(w+240))); }
        else if load64(p+80) { total=f64_add(total,f64_mul(0x4010c152382d7366,part_cube(part_radius(p)))); }
        i=i+1;
    }
    return total;
}
fn part_mass_sum(w,out,offset) {
    part_zero(out,24); let i=0;
    while i<part_count(w) {
        let p=part_at(w,i); part_axpy(out,part_mass(p),p+offset);
        i=i+1;
    }
    return out;
}
fn part_center(w,out) {
    let m=part_total_mass(w);
    if !m { return 0; }
    return part_scale(out,part_mass_sum(w,out,0),f64_div(part_one(),m));
}
fn part_momentum(w,out) { return part_mass_sum(w,out,24); }
fn part_angular(w,out) {
    part_zero(out,24); let i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if load64(p+96) {
            part_axpy(out,part_mass(p),part_cross(w+512,p,p+24));
            part_axpy(out,f64_div(part_one(),load64(p+96)),p+48);
        }
        i=i+1;
    }
    return out;
}
fn part_kinetic(w) {
    let total=0; let i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        total=f64_add(total,f64_add(part_half(f64_mul(part_mass(p),part_dot(p+24,p+24))),part_spin_energy(p)));
        i=i+1;
    }
    return total;
}
fn part_unresolved(w) {
    let total=0; let i=0;
    while i<part_count(w) { total=f64_add(total,load64(part_at(w,i)+272)); i=i+1; }
    return total;
}
