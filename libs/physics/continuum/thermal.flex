import "mesh.flex";

// Optional, caller-owned transition records for debris, sparks and plumes.
// Each 104-byte event snapshots kind, tick, seconds, element index,
// XYZ, linear velocity, affected mass, temperature and thermal energy.
fn fem_event_bytes(slots) {
    if slots<1 || slots>0x7fffffffffffffff/104 { return 0; }
    return slots*104;
}
fn fem_events_clear(w) { store64(w+456,0); store64(w+472,0); return 1; }
fn fem_events_bind(w,dst,slots) {
    if slots && (dst<=0 || !fem_event_bytes(slots)) { return 0; }
    store64(w+448,dst); store64(w+464,slots);
    return fem_events_clear(w);
}
fn fem_event_count(w) { return load64(w+456); }
fn fem_events_dropped(w) { return load64(w+472); }
fn fem_event(w,i) {
    if i<0 || i>=fem_event_count(w) { return 0; }
    return load64(w+448)+i*104;
}
fn fem_record(w,e,kind,mass,energy) {
    let slots=load64(w+464);
    if !slots { return 0; }
    let count=fem_event_count(w);
    if count==slots { store64(w+472,fem_events_dropped(w)+1); return 0; }
    let event=load64(w+448)+104*count; let body=fem_fragment(e);
    store64(event,kind); store64(event+8,load64(w+224));
    store64(event+16,f64_add(load64(w+376),load64(w+480)));
    store64(event+24,(e-load64(w+24))/416);
    fem_copy(event+32,body); fem_copy(event+56,body+24);
    store64(event+80,mass); store64(event+88,fem_temperature(e)); store64(event+96,energy);
    store64(w+456,count+1); return event;
}

fn fem_cuberoot(x) {
    if !fem_positive(x) { return 0; }
    let y=(((x>>52)-1023)/3+1023)<<52;
    let i=0;
    while i<8 {
        y=f64_div(f64_add(fem_twice(y),f64_div(x,fem_sq(y))),0x4008000000000000);
        i=i+1;
    }
    return y;
}
fn fem_bead_radius(e) {
    let v=f64_div(fem_remaining(e),load64(load64(e+32)));
    return fem_cuberoot(f64_mul(v,0x3fce8ec8a4aeacc4)); // 3 V / (4 pi)
}

// Project the element's lumped masses onto one moving, spinning fragment.
// I = sum(m_i |r_i|^2) bounds each principal inertia from above. Using this
// scalar conserves angular momentum without creating rotational energy.
// Translation and the full local corner geometry are retained exactly.
fn fem_detach(w,e,kind) {
    let n=fem_arity(e); let mass=fem_remaining(e);
    let b=fem_body_new(w);
    if !b { store64(w+232,1); return 0; }
    let per=f64_div(mass,fem_i(n));
    let invN=f64_div(fem_one(),fem_i(n));
    let i=0;
    while i<n {
        let p=load64(e+i*8);
        fem_axpy(b,invN,p); fem_axpy(b+24,invN,p+24);
        i=i+1;
    }
    let s=load64(w+104)+1152;
    let inertia=0; let internal=0; let sumGrad=0;
    i=0;
    while i<n {
        let p=load64(e+i*8);
        let r=fem_diff(b+176+i*24,p,b);
        let dv=fem_diff(s,p+24,b+24);
        fem_axpy(b+48,per,fem_cross(s+24,r,dv));
        inertia=f64_add(inertia,f64_mul(per,fem_dot(r,r)));
        internal=f64_add(internal,f64_mul(per,fem_dot(dv,dv)));
        sumGrad=f64_add(sumGrad,fem_length(e+224+i*24));
        i=i+1;
    }
    // Reference inradius for chips. Melt uses the volume-equivalent sphere.
    let radius=f64_div(fem_one(),sumGrad);
    if kind==2 { radius=fem_bead_radius(e); }
    inertia=fem_max(inertia,f64_mul(0x3fd999999999999a,f64_mul(mass,fem_sq(radius))));
    fem_body_inertia(b,mass,radius,inertia);
    fem_scale(b+48,b+48,load64(b+128));
    let rot=f64_mul(inertia,fem_dot(b+48,b+48));
    fem_acc(w+400,fem_half(fem_max(0,f64_sub(internal,rot))));
    store64(b+136,e); store64(b+168,f64_mul(load64(load64(e+32)+80),radius));
    store64(e+352,b); store64(e+72,kind);
    fem_zero(e+176,48); store64(e+384,0);
    fem_lump(e,-1);
    i=0;
    while i<n {
        let neighbor=fem_neighbor(e,i);
        if neighbor && !fem_state(neighbor) { fem_update_area(neighbor); }
        i=i+1;
    }
    if kind==1 {
        store64(e+120,fem_one()); store64(w+240,load64(w+240)+1);
        fem_record(w,e,1,mass,fem_energy(e));
    }
    return b;
}
fn fem_break(w,e) {
    if !fem_element_valid(w,e) || fem_state(e) || !fem_prepare(w) { return 0; }
    return fem_detach(w,e,1);
}
fn fem_melt(w,e) {
    if fem_state(e)==0 { fem_detach(w,e,2); }
    else {
        let b=fem_fragment(e);
        let radius=fem_bead_radius(e);
        store64(b+120,radius); store64(b+168,f64_mul(load64(load64(e+32)+80),radius));
        store64(e+72,2);
    }
    store64(w+248,load64(w+248)+1);
    fem_record(w,e,2,fem_remaining(e),fem_energy(e));
    return 0;
}

// Specific enthalpy uses h=0 at 0 K. Fusion is reversible. Boiling ejects
// mass irreversibly at h_b + L_v. Any superheat follows the last vapor.
fn fem_temperature_at(m,h) {
    let cp=load64(m+88); let melt=load64(m+104); let fusion=load64(m+120);
    let onset=f64_mul(cp,melt);
    if f64_lt(h,onset) { return f64_div(h,cp); }
    if f64_le(h,f64_add(onset,fusion)) { return melt; }
    return fem_min(load64(m+112),f64_div(f64_sub(h,fusion),cp));
}
fn fem_ablate(w,e,h,hb) {
    let b=fem_fragment(e); let m=load64(e+32); let mass=fem_remaining(e);
    let fraction=fem_sat(f64_div(f64_sub(h,hb),load64(m+128)));
    let lost=f64_mul(mass,fraction);
    let remaining=f64_sub(mass,lost);
    fem_acc(w+256,lost);
    let energy=f64_add(f64_mul(mass,f64_sub(h,hb)),f64_mul(lost,hb));
    fem_acc(w+264,energy);
    fem_axpy(w+272,lost,b+24);
    fem_record(w,e,3,lost,energy);
    store64(e+64,remaining);
    if !remaining {
        store64(b+144,0); store64(b+104,0); store64(b+112,0); store64(b+128,0);
        store64(e+72,3); store64(e+80,0); store64(e+96,0);
        return 0;
    }
    let radius=fem_bead_radius(e);
    let scale=f64_div(radius,load64(b+120));
    let inertia=f64_div(f64_mul(f64_div(remaining,mass),fem_sq(scale)),load64(b+128));
    fem_body_inertia(b,remaining,radius,inertia); store64(b+168,f64_mul(load64(m+80),radius));
    store64(e+80,hb); return 1;
}
fn fem_deposit(w,e,joules) {
    let m=load64(e+32); let mass=fem_remaining(e);
    let h=f64_add(load64(e+80),f64_div(joules,mass));
    if !f64_is_finite(h) { store64(w+232,2); return 0; }
    h=fem_max(0,h);
    let cp=load64(m+88); let onset=f64_mul(cp,load64(m+104));
    let melt=fem_sat(f64_div(f64_sub(h,onset),load64(m+120)));
    store64(e+80,h); store64(e+88,fem_temperature_at(m,h)); store64(e+96,melt);
    if melt==fem_one() && fem_state(e)<2 { fem_melt(w,e); }
    let hb=f64_add(f64_mul(cp,load64(m+112)),load64(m+120));
    if h>hb { fem_ablate(w,e,h,hb); }
    return 1;
}
fn fem_heat(w,e,joules) {
    if !fem_element_valid(w,e) || !fem_remaining(e) || !f64_is_finite(joules) ||
       f64_lt(joules,fem_neg(fem_energy(e))) || !fem_prepare(w) { return 0; }
    return fem_deposit(w,e,joules);
}
fn fem_plastic_heat(w,e,work) {
    fem_acc(w+296,work);
    return fem_acc(e+104,f64_mul(load64(load64(e+32)+144),work));
}
fn fem_pending_temperature(e) {
    let q=load64(e+104);
    if !q { return fem_temperature(e); }
    return fem_temperature_at(load64(e+32),f64_add(load64(e+80),f64_div(q,fem_remaining(e))));
}
fn fem_heat_capacity(e) { return f64_mul(fem_remaining(e),load64(load64(e+32)+88)); }
fn fem_thermal_apply(w) {
    let i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i); let q=load64(e+104);
        if q {
            store64(e+104,0);
            if fem_remaining(e) { fem_deposit(w,e,q); }
        }
        i=i+1;
    }
    return !fem_fault(w);
}

// Cell-centred, conservative two-point flux. Both sides see the *same*
// old temperatures for a complete substep, including at a phase boundary.
fn fem_flux(w,dt) {
    let i=0;
    while i<load64(w+56) {
        let h=load64(w+48)+112*i;
        let a=load64(h); let b=load64(h+8); let g=load64(h+32);
        if g && !fem_state(a) && !fem_state(b) {
            let dT=f64_sub(fem_temperature(b),fem_temperature(a));
            let q=f64_mul(f64_mul(dt,g),dT);
            fem_acc(a+104,q); fem_acc(b+104,fem_neg(q));
        }
        i=i+1;
    }
    return 0;
}
fn fem_exposed_area(e) {
    if !fem_state(e) { return load64(e+408); }
    if fem_state(e)==2 { return f64_mul(0x402921fb54442d18,fem_sq(load64(fem_fragment(e)+120))); }
    if fem_state(e)==1 { return load64(e+392); }
    return 0;
}
fn fem_cool(w,dt) {
    let i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);
        if fem_remaining(e) {
            let hA=f64_mul(load64(w+408),fem_exposed_area(e));
            let dT=f64_sub(fem_pending_temperature(e),load64(w+416));
            let q=f64_mul(dT,fem_min(fem_heat_capacity(e),f64_mul(dt,hA)));
            fem_acc(e+104,fem_neg(q)); fem_acc(w+424,q);
        }
        i=i+1;
    }
    return 0;
}
fn fem_thermal_step(w,dt) {
    if !fem_positive(dt) || fem_fault(w) || !fem_prepare(w) { return 0; }
    let limit=fem_half(fem_heat_limit(w));
    let ticks=1;
    if limit && dt>limit {
        let ratio=f64_div(dt,limit);
        if ratio>0x4130000000000000 { return 0; }
        ticks=f64_to_i64_trunc(ratio)+1;
        dt=f64_div(dt,fem_i(ticks));
    }
    // Finish contact and mechanical heat first. Otherwise a hot cell
    // drained by contact could also conduct from its old temperature.
    if !fem_thermal_apply(w) { return 0; }
    if !limit && !load64(w+408) { return 1; }
    while ticks>0 {
        if limit { fem_flux(w,dt); }
        if load64(w+408) { fem_cool(w,dt); }
        if !fem_thermal_apply(w) { return 0; }
        ticks=ticks-1;
    }
    return 1;
}
