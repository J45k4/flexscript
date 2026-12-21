import "mechanics.flex";
import "contact.flex";

// Quaternion is body-to-world. Spin is in world coordinates, so qdot is
// (omega,0) q / 2. Renormalization bounds long flight orientation drift.
fn fem_spin(b,dt,s) {
    let q=b+72; let omega=b+48; let qw=load64(q+24);
    let half=fem_half(dt);
    fem_cross(s,omega,q); fem_axpy(s,qw,omega);
    qw=f64_sub(qw,f64_mul(half,fem_dot(omega,q)));
    fem_axpy(q,half,s);
    let inv=f64_div(fem_one(),f64_sqrt(f64_add(fem_dot(q,q),fem_sq(qw))));
    fem_scale(q,q,inv); store64(q+24,f64_mul(qw,inv));
    return q;
}
fn fem_transform(b,local,out,s) {
    let q=b+72;
    let t=fem_cross(s,q,local);
    fem_scale(t,t,0x4000000000000000);
    fem_copy(out,b); fem_axpy(out,fem_one(),local);
    fem_axpy(out,load64(q+24),t); fem_axpy(out,fem_one(),fem_cross(s+24,q,t));
    return out;
}
fn fem_vertex(w,e,i,out) {
    if i<0 || i>=fem_arity(e) || fem_state(e)>1 { return 0; }
    if !fem_state(e) { return fem_copy(out,load64(e+i*8)); }
    let b=fem_fragment(e);
    return fem_transform(b,b+176+i*24,out,load64(w+104)+1280);
}
fn fem_integrate(w,dt) {
    let drag=f64_div(fem_one(),f64_add(fem_one(),f64_mul(dt,load64(w+208))));
    let i=0;
    while i<fem_node_count(w) {
        let p=fem_node(w,i); let inv=load64(p+104);
        if inv {
            let k=f64_mul(dt,inv);
            fem_axpy(p+24,k,p+48); fem_axpy(p+24,k,p+120);
            fem_axpy(p+24,dt,w+128);
            if drag!=fem_one() { fem_scale(p+24,p+24,drag); }
            fem_axpy(p,dt,p+24);
        }
        i=i+1;
    }
    i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);
        if load64(b+144) {
            if load64(b+112) {
                fem_axpy(b+24,dt,w+128);
                if drag!=fem_one() { fem_scale(b+24,b+24,drag); }
            }
            fem_axpy(b,dt,b+24);
            fem_spin(b,dt,load64(w+104));
        }
        i=i+1;
    }
    return 0;
}
fn fem_check(w) {
    let i=0;
    while i<fem_node_count(w) {
        let p=fem_node(w,i);
        if !fem_finite3(p) || !fem_finite3(p+24) || !fem_nonnegative(fem_mass(p)) { return 0; }
        i=i+1;
    }
    i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);
        if !fem_finite3(b) || !fem_finite3(b+24) || !fem_finite3(b+48) || !fem_finite3(b+72) ||
           !f64_is_finite(load64(b+96)) || !fem_nonnegative(load64(b+160)) { return 0; }
        i=i+1;
    }
    i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);
        if !fem_nonnegative(fem_temperature(e)) || !fem_nonnegative(fem_remaining(e)) ||
           !fem_nonnegative(fem_mises(e)) || !fem_nonnegative(fem_plastic_strain(e)) { return 0; }
        i=i+1;
    }
    return !fem_fault(w);
}

// One explicit kick/drift, ordered impulses, split position correction and
// conservative thermal update. Callers driving a fixed clock choose dt.
fn fem_step(w,dt) {
    if !w || !fem_positive(dt) || fem_fault(w) || !fem_prepare(w) { return 0; }
    if !fem_assemble(w,dt) { return 0; }
    fem_integrate(w,dt);
    fem_collide(w,dt);
    store64(w+480,dt);
    let thermalOK=fem_thermal_step(w,dt);
    store64(w+480,0);
    if !thermalOK {
        if !fem_fault(w) { store64(w+232,5); }
        return 0;
    }
    if !fem_check(w) { store64(w+232,2); return 0; }
    store64(w+224,load64(w+224)+1); fem_acc(w+376,dt);
    return 1;
}

// Optional substepping for a caller without its own clock. Restrict a
// sphere's free flight per tick to a quarter radius, in addition to the
// element wave estimate. Contact remains discrete.
fn fem_suggest_dt(w,remaining) {
    let dt=remaining; let limit=fem_step_limit(w);
    if limit && limit<dt { dt=limit; }
    let gravity=fem_length(w+128);
    let i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);
        if load64(b+144) {
            let speed=fem_length(b+24);
            let g=0;
            if load64(b+112) { g=gravity; }
            if speed || g {
                // Bound the kick-drift displacement dt * (|v| + dt |g|).
                let r=load64(b+120);
                let den=f64_add(speed,f64_sqrt(f64_add(fem_sq(speed),f64_mul(g,r))));
                let t=f64_div(fem_half(r),den);
                if t<dt { dt=t; }
            }
        }
        i=i+1;
    }
    return dt;
}
fn fem_advance(w,duration) {
    if !w || !fem_nonnegative(duration) || fem_fault(w) || !fem_prepare(w) { return -1; }
    let count=0;
    while duration>0 {
        let dt=fem_suggest_dt(w,duration);
        let next=f64_sub(duration,dt);
        if next==duration || !fem_step(w,dt) { return -1; }
        duration=next; count=count+1;
    }
    return count;
}

fn fem_total_mass(w) {
    let total=0; let i=0;
    while i<fem_node_count(w) { total=f64_add(total,fem_mass(fem_node(w,i))); i=i+1; }
    i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);
        if load64(b+144) { total=f64_add(total,load64(b+104)); }
        i=i+1;
    }
    return total;
}
fn fem_momentum(w,out) {
    fem_vec(out,0,0,0); let i=0;
    while i<fem_node_count(w) {
        let p=fem_node(w,i); fem_axpy(out,fem_mass(p),p+24); i=i+1;
    }
    i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);
        if load64(b+144) { fem_axpy(out,load64(b+104),b+24); }
        i=i+1;
    }
    return out;
}
fn fem_kinetic(w) {
    let total=0; let i=0;
    while i<fem_node_count(w) {
        let p=fem_node(w,i);
        total=f64_add(total,f64_mul(fem_mass(p),fem_dot(p+24,p+24)));
        i=i+1;
    }
    i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);
        if load64(b+144) && load64(b+112) {
            total=f64_add(total,f64_mul(load64(b+104),fem_dot(b+24,b+24)));
            total=f64_add(total,f64_div(fem_dot(b+48,b+48),load64(b+128)));
        }
        i=i+1;
    }
    return fem_half(total);
}
fn fem_total_heat(w) {
    let total=0; let i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);
        total=f64_add(total,f64_add(fem_energy(e),load64(e+104))); i=i+1;
    }
    i=0;
    while i<fem_body_count(w) {
        let b=fem_body(w,i);
        if !load64(b+136) { total=f64_add(total,f64_mul(load64(b+152),load64(b+160))); }
        i=i+1;
    }
    return total;
}
