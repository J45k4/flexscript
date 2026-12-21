import "grid.flex";

// Geometric mixing makes a slip or zero-restitution boundary effective
// regardless of pair order. Rolling resistance is a bounded angular impulse
// opposing relative rolling in the tangent plane, with no twist friction.
fn part_mix(a,b,offset) { return f64_sqrt(f64_mul(load64(a+offset),load64(b+offset))); }
fn part_roll(w,a,b,n,jn) {
    if !load64(a+296) || !load64(b+296) { return 0; }
    let roll=part_diff(w+704,a+48,b+48);
    part_axpy(roll,part_neg(part_dot(roll,n)),n);
    let speed=part_len(roll);
    if !speed { return 0; }
    let r=part_radius(a);
    if part_kind(b)!=8 { r=f64_div(f64_mul(r,part_radius(b)),f64_add(r,part_radius(b))); }
    let cap=f64_mul(f64_mul(part_mix(a,b,296),jn),r);
    let amount=part_min(cap,f64_div(speed,f64_add(load64(a+96),load64(b+96))));
    part_scale(roll,roll,part_neg(f64_div(amount,speed)));
    part_axpy(a+48,load64(a+96),roll); part_axpy(b+48,part_neg(load64(b+96)),roll);
    part_axpy(a+248,part_one(),roll); part_axpy(b+248,part_neg(part_one()),roll);
    return 1;
}

// n points from B to A. Positions have already been separated, so the two
// arms meet at the same world point. The normal and tangential effective
// masses differ because the Coulomb impulse also acts on both spins.
fn part_impulse(w,a,b,n) {
    let ra=part_radius(a); let rb=part_radius(b);
    let invA=load64(a+80); let invB=load64(b+80);
    let inv=f64_add(invA,invB);
    if !inv { return 0; }
    let rel=part_diff(w+536,a+24,b+24);
    let vn=part_dot(rel,n);
    if !f64_lt(vn,0) { return 0; }
    let e=0;
    if f64_magnitude(vn)>load64(w+224) { e=part_mix(a,b,304); }
    let jn=f64_div(f64_mul(part_neg(vn),f64_add(part_one(),e)),inv);
    let impulse=part_scale(w+560,n,jn);
    let tmp=w+584;
    if load64(a+280) && load64(b+280) {
        part_axpy(rel,part_neg(vn),n);
        part_axpy(rel,part_neg(ra),part_cross(tmp,a+48,n));
        part_axpy(rel,part_neg(rb),part_cross(tmp,b+48,n));
        let slip=part_len(rel);
        if slip {
            let kt=f64_add(inv,f64_add(f64_mul(part_sq(ra),load64(a+96)),f64_mul(part_sq(rb),load64(b+96))));
            let jt=f64_div(slip,kt);
            if jt>f64_mul(jn,part_mix(a,b,280)) { jt=f64_mul(jn,part_mix(a,b,288)); }
            part_axpy(impulse,part_neg(f64_div(jt,slip)),rel);
        }
    }
    part_axpy(a+24,invA,impulse); part_axpy(b+24,part_neg(invB),impulse);
    part_axpy(a+224,part_one(),impulse); part_axpy(b+224,part_neg(part_one()),impulse);
    let moment=part_cross(tmp,n,impulse);
    part_axpy(a+48,part_neg(f64_mul(ra,load64(a+96))),moment);
    part_axpy(a+248,part_neg(ra),moment);
    if part_kind(b)==8 {
        let arm=part_diff(w+608,a,b); part_axpy(arm,part_neg(ra),n);
        part_axpy(b+248,part_neg(part_one()),part_cross(tmp,arm,impulse));
    } else {
        part_axpy(b+48,part_neg(f64_mul(rb,load64(b+96))),moment);
        part_axpy(b+248,part_neg(rb),moment);
    }
    part_roll(w,a,b,n,jn);
    return 1;
}
fn part_sphere_contact(w,a,b) {
    let r=f64_add(part_radius(a),part_radius(b));
    let n=part_diff(w+512,a,b); let d2=part_dot(n,n);
    if d2>part_sq(r) { return 0; }
    let d=f64_sqrt(d2);
    if d { part_scale(n,n,f64_div(part_one(),d)); }
    else {
        part_diff(n,b+24,a+24);
        if !part_unit(n) { part_vec(n,part_one(),0,0); }
    }
    // Position projection has no velocity bias. Its mass weighting
    // preserves the centre of mass even for mixed resolution contacts.
    let inv=f64_add(load64(a+80),load64(b+80));
    if !inv { return 0; }
    let push=f64_div(f64_sub(r,d),inv);
    part_axpy(a,f64_mul(push,load64(a+80)),n);
    part_axpy(b,part_neg(f64_mul(push,load64(b+80))),n);
    part_impulse(w,a,b,n);
    return 1;
}
fn part_wall_contact(w,a,b) {
    let n=b+136;
    let d=part_dot(n,part_diff(w+512,a,b));
    if f64_gt(d,part_radius(a)) { return 0; }
    part_axpy(a,f64_sub(part_radius(a),d),n);
    part_impulse(w,a,b,n); return 1;
}
fn part_collide(w) {
    if part_fault(w) { return -1; }
    let contacts=0; let pass=0;
    while pass<load64(w+216) {
        let found=0; let i=0;
        if part_root_count(w)>load64(w+376) && part_count(w)>1 {
            let count=part_neighbors(w,0);
            if count<0 { return -1; }
            while i<count {
                let edge=part_pair(w,i);
                found=found+part_sphere_contact(w,load64(edge),load64(edge+8));
                i=i+1;
            }
        }
        if load64(w+368) {
            i=0;
            while i<part_count(w) {
                let p=part_at(w,i);
                if load64(p+80) {
                    let k=0;
                    while k<load64(w+368) {
                        found=found+part_wall_contact(w,p,w+1536+k*320); k=k+1;
                    }
                }
                i=i+1;
            }
        }
        if !found { pass=load64(w+216); }
        contacts=contacts+found; pass=pass+1;
    }
    store64(w+360,part_contacts(w)+contacts);
    return contacts;
}
