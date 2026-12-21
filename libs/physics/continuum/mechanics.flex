import "thermal.flex";

// Total Lagrangian P1 tetrahedra and constant-strain triangles embedded in
// 3D. A common St Venant-Kirchhoff law uses Green strain and second Piola
// stress. Symmetric tensors store physical shear, not engineering shear.
// Scratch: +0 F columns, +72 Fdot columns, +144 elastic trial strain,
// +192 strain rate, +240 trial deviator, +288 P columns, +360 temporaries.
fn fem_tensor_dot(a,b) {
    return f64_add(fem_dot(a,b),fem_twice(fem_dot(a+24,b+24)));
}
fn fem_softness(e) {
    let m=load64(e+32); let ref=load64(m+96);
    let u=fem_sat(f64_div(f64_sub(fem_temperature(e),ref),f64_sub(load64(m+104),ref)));
    let scale=f64_sub(fem_one(),f64_mul(load64(m+168),u));
    scale=f64_mul(scale,fem_sq(f64_sub(fem_one(),fem_liquid(e))));
    return f64_mul(scale,f64_sub(fem_one(),fem_damage(e)));
}
fn fem_thermal_stretch(e) {
    let m=load64(e+32);
    let dt=f64_sub(fem_temperature(e),load64(m+96));
    return f64_add(fem_one(),f64_mul(load64(m+136),dt));
}
fn fem_overstretched(e,s) {
    let limit=load64(load64(e+32)+72);
    if !limit { return 0; }
    let factor=f64_mul(fem_thermal_stretch(e),f64_add(fem_one(),f64_mul(limit,load64(e+400))));
    let sq=fem_sq(factor); let i=1;
    while i<fem_arity(e) {
        let j=0;
        while j<i {
            let a=load64(e+i*8); let b=load64(e+j*8);
            fem_diff(s,a,b); fem_diff(s+24,a+72,b+72);
            if fem_dot(s,s)>f64_mul(sq,fem_dot(s+24,s+24)) { return 1; }
            j=j+1;
        }
        i=i+1;
    }
    return 0;
}
fn fem_kinematics(e,s) {
    let n=fem_arity(e); let a=load64(e);
    fem_zero(s,240);
    let i=1;
    while i<n {
        let b=load64(e+8*i);
        let x=fem_diff(s+360,b,a); let v=fem_diff(s+384,b+24,a+24);
        let j=0;
        while j<n-1 {
            let g=load64(e+224+24*i+8*j);
            fem_axpy(s+24*j,g,x); fem_axpy(s+72+24*j,g,v);
            j=j+1;
        }
        i=i+1;
    }
    let cross=fem_cross(s+360,s,s+24);
    if n==4 {
        if !fem_positive(fem_dot(cross,s+48)) { return 0; }
    } else {
        if !fem_positive(fem_dot(cross,cross)) { return 0; }
    }
    let thermalMetric=fem_sq(fem_thermal_stretch(e));
    i=0;
    while i<n-1 {
        let f=s+24*i; let g=s+24*((i+1)%3);
        let strain=fem_half(f64_sub(fem_dot(f,f),thermalMetric));
        store64(s+144+i*8,f64_sub(strain,load64(e+128+i*8)));
        store64(s+192+i*8,fem_dot(f,f+72));
        if n==4 || i==0 {
            let shear=fem_half(fem_dot(f,g));
            store64(s+168+i*8,f64_sub(shear,load64(e+152+i*8)));
            let rate=fem_half(f64_add(fem_dot(f+72,g),fem_dot(f,g+72)));
            store64(s+216+i*8,rate);
        }
        i=i+1;
    }
    return 1;
}

// Trial deviator = 2 mu dev(E-Ep-Eth). The J2 consistency condition with
// isotropic hardening has a closed scalar radial return at fixed Ezz.
fn fem_trial(dev,strain,a,trace) {
    let mean=f64_div(trace,0x4008000000000000);
    fem_vec(dev,f64_mul(a,f64_sub(load64(strain),mean)),
                f64_mul(a,f64_sub(load64(strain+8),mean)),
                f64_mul(a,f64_sub(load64(strain+16),mean)));
    fem_scale(dev+24,strain+24,a);
    return f64_sqrt(f64_mul(0x3ff8000000000000,fem_tensor_dot(dev,dev)));
}
fn fem_damage_update(e,ep) {
    let m=load64(e+32);
    let failure=load64(m+64);
    if !failure { return 0; }
    let strength=load64(e+400);
    let onset=f64_mul(load64(m+56),strength);
    let width=f64_mul(f64_sub(failure,load64(m+56)),strength);
    let damage=fem_sat(f64_div(f64_sub(ep,onset),width));
    if damage>fem_damage(e) { store64(e+120,damage); }
    return damage==fem_one();
}
fn fem_constitutive(w,e,s,dt) {
    let m=load64(e+32); let strain=s+144; let dev=s+240;
    let a=load64(m+24); let lam=load64(m+32); let hard=load64(m+48);
    let bulk=f64_add(lam,f64_div(a,0x4008000000000000));
    let sy=load64(m+40); let ep=fem_plastic_strain(e);
    let yieldNow=f64_add(sy,f64_mul(hard,ep));
    let threeMu=f64_mul(0x3ff8000000000000,a);
    let denom=f64_add(threeMu,hard);
    let sum=f64_add(load64(strain),load64(strain+8));
    let shell=fem_arity(e)==3;
    if shell {
        // Elastic predictor, followed by local Newton on *returned* Szz.
        store64(strain+16,fem_neg(f64_div(f64_mul(lam,sum),f64_add(a,lam))));
    }
    let dp=0; let q=0; let pressure=0; let scale=fem_one(); let solve=1; let iter=0;
    while solve {
        let trace=f64_add(sum,load64(strain+16));
        pressure=f64_mul(bulk,trace);
        q=fem_trial(dev,strain,a,trace); dp=0; scale=fem_one();
        if sy && q>yieldNow {
            dp=f64_div(f64_sub(q,yieldNow),denom);
            scale=f64_sub(fem_one(),f64_div(f64_mul(threeMu,dp),q));
        }
        solve=0;
        if shell {
            let zz=load64(dev+16);
            let residual=f64_add(pressure,f64_mul(zz,scale));
            // Tolerance relative to E. Avoid the q denominator when elastic.
            if f64_magnitude(residual)>f64_mul(0x3d719799812dea11,load64(m+8)) {
                if iter>=12 { store64(w+232,4); return 0; }
                let tangent=f64_add(bulk,f64_mul(f64_mul(0x3fe5555555555555,a),scale));
                if dp {
                    let sPrime=f64_sub(scale,f64_div(hard,denom));
                    tangent=f64_sub(tangent,f64_mul(f64_mul(threeMu,sPrime),fem_sq(f64_div(zz,q))));
                }
                fem_acc(strain+16,fem_neg(f64_div(residual,tangent)));
                iter=iter+1; solve=1;
            }
        }
    }
    if dp && dt {
        let flow=f64_div(f64_mul(0x3ff8000000000000,dp),q);
        fem_axpy(e+128,flow,dev); fem_axpy(e+152,flow,dev+24);
        store64(e+112,f64_add(ep,dp));
        let work=f64_mul(f64_mul(dp,fem_volume(e)),f64_add(yieldNow,fem_half(f64_mul(hard,dp))));
        fem_plastic_heat(w,e,f64_mul(work,fem_softness(e)));
        fem_damage_update(e,fem_plastic_strain(e));
    }
    let soft=fem_softness(e);
    store64(e+376,soft);
    let stress=fem_stress(e);
    fem_scale(stress,dev,scale); fem_scale(stress+24,dev+24,scale);
    fem_acc(stress,pressure); fem_acc(stress+8,pressure); fem_acc(stress+16,pressure);
    if shell { store64(stress+16,0); }
    store64(e+384,f64_mul(f64_mul(q,scale),soft));

    // Objective Kelvin viscosity D : sym(F^T Fdot). Rigid spin has zero rate.
    let tau=load64(m+152);
    if tau {
        let rate=s+192; let visc=s+360;
        let tr=f64_add(load64(rate),load64(rate+8));
        if shell { store64(rate+16,fem_neg(f64_div(f64_mul(lam,tr),f64_add(a,lam)))); }
        tr=f64_add(tr,load64(rate+16));
        let isotropic=f64_mul(lam,tr);
        fem_scale(visc,rate,a); fem_scale(visc+24,rate+24,a);
        fem_acc(visc,isotropic); fem_acc(visc+8,isotropic); fem_acc(visc+16,isotropic);
        if shell { store64(visc+16,0); }
        fem_axpy(stress,tau,visc); fem_axpy(stress+24,tau,visc+24);
        if dt {
            let heat=f64_mul(f64_mul(tau,soft),f64_mul(fem_volume(e),f64_mul(dt,fem_tensor_dot(visc,rate))));
            fem_acc(e+104,heat); fem_acc(w+432,heat);
        }
    }
    fem_scale(stress,stress,soft); fem_scale(stress+24,stress+24,soft);
    return 1;
}

// First Piola P = F S. Each internal nodal force is -V P grad_X N_i.
fn fem_scatter(e,s) {
    let n=fem_arity(e); let stress=fem_stress(e);
    let i=0;
    while i<n-1 {
        let p=s+288+i*24;
        fem_scale(p,s+i*24,load64(stress+i*8));
        let next=(i+1)%3; let prev=(i+2)%3;
        if next<n-1 { fem_axpy(p,load64(stress+24+i*8),s+next*24); }
        if prev<n-1 { fem_axpy(p,load64(stress+24+prev*8),s+prev*24); }
        fem_scale(p,p,fem_neg(fem_volume(e)));
        i=i+1;
    }
    i=0;
    while i<n {
        let force=load64(e+i*8)+48; let g=e+224+i*24;
        fem_axpy(force,load64(g),s+288); fem_axpy(force,load64(g+8),s+312);
        if n==4 { fem_axpy(force,load64(g+16),s+336); }
        i=i+1;
    }
    return 0;
}

fn fem_wrap_angle(a) {
    if f64_gt(a,0x400921fb54442d18) { return f64_sub(a,0x401921fb54442d18); }
    if f64_lt(a,0xc00921fb54442d18) { return f64_add(a,0x401921fb54442d18); }
    return a;
}
fn fem_bend(w,h,dt) {
    let e=load64(h); let f=load64(h+8);
    if !load64(h+48) || fem_state(e) || fem_state(f) { return 0; }
    let s=load64(w+104);
    if !fem_dihedral(h,s,0) { return 0; }
    let angle=fem_wrap_angle(f64_sub(load64(s+144),load64(h+40)));
    let stiffness=load64(h+48); let cap=load64(h+56);
    let moment=f64_mul(angle,stiffness);
    let soft=fem_min(load64(e+376),load64(f+376));
    if cap && f64_magnitude(moment)>cap {
        moment=cap;
        if f64_lt(angle,0) { moment=fem_neg(cap); }
        if dt {
            let dp=f64_sub(angle,f64_div(moment,stiffness));
            store64(h+40,fem_wrap_angle(f64_add(load64(h+40),dp)));
            fem_acc(h+64,f64_magnitude(dp));
            let work=fem_half(f64_mul(soft,f64_mul(cap,f64_magnitude(dp))));
            fem_plastic_heat(w,e,work); fem_plastic_heat(w,f,work);
        }
    }
    // Opposite gradients -n/h, then distribute to endpoints according to
    // projections along AB. Both net force and net torque vanish.
    let gc=fem_scale(s+72,s+72,f64_div(fem_neg(fem_one()),load64(s+168)));
    let gd=fem_scale(s+96,s+96,f64_div(fem_neg(fem_one()),load64(s+176)));
    let uc=load64(s+152); let ud=load64(s+160);
    let ga=fem_scale(s+24,gc,f64_sub(uc,fem_one()));
    fem_axpy(ga,f64_sub(ud,fem_one()),gd);
    let gb=fem_scale(s+48,gc,fem_neg(uc)); fem_axpy(gb,fem_neg(ud),gd);
    let a=load64(h+72); let b=load64(h+80); let c=load64(h+88); let d=load64(h+96);
    let tau=fem_half(f64_add(load64(load64(e+32)+152),load64(load64(f+32)+152)));
    if tau {
        let rate=f64_add(f64_add(fem_dot(ga,a+24),fem_dot(gb,b+24)),f64_add(fem_dot(gc,c+24),fem_dot(gd,d+24)));
        let visc=f64_mul(stiffness,f64_mul(tau,rate));
        moment=f64_add(moment,visc);
        let heat=f64_mul(f64_mul(dt,rate),f64_mul(soft,visc));
        fem_acc(w+432,heat); fem_acc(e+104,fem_half(heat)); fem_acc(f+104,fem_half(heat));
    }
    let k=fem_neg(f64_mul(moment,soft));
    fem_axpy(a+48,k,ga); fem_axpy(b+48,k,gb); fem_axpy(c+48,k,gc); fem_axpy(d+48,k,gd);
    return 1;
}

// dt=0 is a non-advancing force/stress query. A positive dt commits the
// internal variables, creates chips and queues dissipative heat once.
fn fem_assemble(w,dt) {
    if fem_fault(w) || !fem_nonnegative(dt) || !fem_prepare(w) { return 0; }
    let i=0; let s=load64(w+104);
    while i<fem_node_count(w) {
        fem_vec(fem_node(w,i)+48,0,0,0); i=i+1;
    }
    i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);
        if !fem_state(e) {
            let ok=fem_kinematics(e,s);
            if !ok {
                let m=load64(e+32);
                if dt && (load64(m+64) || load64(m+72)) { fem_detach(w,e,1); }
                else { store64(w+232,3); return 0; }
            } else {
                if !fem_constitutive(w,e,s,dt) { return 0; }
                if dt && (fem_damage(e)>=fem_one() || fem_overstretched(e,s+360)) {
                    fem_detach(w,e,1);
                } else { fem_scatter(e,s); }
            }
        }
        i=i+1;
    }
    i=0;
    while i<load64(w+56) { fem_bend(w,load64(w+48)+112*i,dt); i=i+1; }
    return !fem_fault(w);
}
