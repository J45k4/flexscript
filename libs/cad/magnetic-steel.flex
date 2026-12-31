// Optional nonlinear magnetostatic operating points. Monotone piecewise
// linear H(B) for stator and rotor steel, isotropic and without hysteresis.
// The tangent uses both secant and differential reluctivity. P1 element
// gradients and the free-node mask are shared with the linear solver.
import "magnetic-fem.flex";

// Header: number of knots and their B, mu0*H pairs, followed separately
// by the number and storage of requested angles. Each output row stores
// mechanical degrees, torque, peak steel B, residual, iteration count and linear comparison.
fn drv_bh_input(out,spec,n) {
    if !j_get(spec,"steelBH") && !j_get(spec,"operatingPointsDeg") {return 0;}
    let knots=drv_items(out,spec,"steelBH",2,256);let angles=drv_items(out,spec,"operatingPointsDeg",1,8);
    if !drv_ready(out) {return 0;}
    let count=cg_j_count(knots);let steps=cg_j_count(angles);
    if n*steps>48000 {drv_invalid(out,"operatingPointsDeg","Use at most 48000 node-angle pairs");return 0;}
    let h=drv_zeros(32);let data=drv_zeros(count*16);let rows=drv_zeros(steps*48);
    store64(h,count);store64(h+8,data);store64(h+16,steps);store64(h+24,rows);
    let p=drv_first(knots);let i=0;
    while p {
        if j_kind(p)!=3 || cg_j_count(p)!=2 {drv_invalid(out,"steelBH","Expected pairs [tesla, A/m]");return 0;}
        let b=drv_check_num(out,drv_first(p),"steelBH");
        let u=f64_mul(drv_mu0(),drv_check_num(out,drv_at(p,1),"steelBH"));
        if (!i && (cad_f64_abs(b) || cad_f64_abs(u))) ||
            (i && (f64_le(b,load64(data+16*i-16)) || f64_le(u,load64(data+16*i-8)))) {
            drv_invalid(out,"steelBH","Start at [0,0] and increase both B and H strictly");return 0;
        }
        store64(data+16*i,b);store64(data+16*i+8,u);
        i=i+1;p=drv_next(p);
    }
    p=drv_first(angles);i=0;
    while p {
        let v=drv_check_num(out,p,"operatingPointsDeg");
        if f64_gt(cad_f64_abs(v),drv_i(360)) {drv_invalid(out,"operatingPointsDeg","Select a mechanical angle within one turn");return 0;}
        store64(rows+48*i,v);i=i+1;p=drv_next(p);
    }
    return h;
}
fn drv_bh_law(curve,b,nu) {
    let v=load64(curve+8);let left=0;let right=load64(curve)-1;
    while right-left>1 {
        let k=(left+right)/2;
        if f64_gt(b,load64(v+16*k)) {left=k;}else {right=k;}
    }
    let p=v+16*left;let q=p+16;
    let slope=f64_div(f64_sub(load64(q+8),load64(p+8)),f64_sub(load64(q),load64(p)));
    // A vacuum-slope continuation permits trial Newton steps outside the
    // table. Never report a converged operating point beyond the table.
    if f64_gt(b,load64(q)) {p=q;slope=cad_f64_one();}
    let sec=slope;
    if f64_gt(b,cad_f64_pow10(-16)) {
        sec=f64_div(f64_add(load64(p+8),f64_mul(slope,f64_sub(b,load64(p)))),b);
    }
    store64(nu,sec);store64(nu+8,slope);return 1;
}

// For the isotropic energy density integral H dB, the tangent parallel
// to the flux is dH/dB and the transverse tangent is H/B. A rotation
// from gradient(Az) to B cancels out in all inner products.
fn drv_bh_system(m,tri,nt,fixed,curve,a,force,res,coo,scratch) {
    let n=load64(m+144);let div=load64(m+112);let count=load64(m+8)*div;
    let refine=load64(m+120);let field=scratch;let nu=scratch+16;let grad=scratch+32;
    cad_la_copy(res,force,n);
    let i=0;let steel=0;
    if coo {
        while i<n {
            if load8(fixed+i) && !cad_coo_add(coo,i,i,cad_f64_one()) {return 0;}
            i=i+1;
        }
    }
    i=0;
    while i<nt {
        let t=tri+DRV_TRI_BYTES*i;let layer=i/(2*count*refine);let col=(i/2)%div;
        let iron=layer<2 || layer>=10 || (layer>=2 && layer<6 && (col<div/4 || col>=3*div/4));
        let b2=drv_field(t,a,field);let sec=load64(t+80);let factor=0;
        if !f64_is_finite(b2) {return 0;}
        if iron {
            steel=cad_f64_max(steel,b2);drv_bh_law(curve,f64_sqrt(b2),nu);sec=load64(nu);
            if f64_gt(b2,cad_f64_pow10(-30)) {factor=f64_div(f64_sub(load64(nu+8),sec),b2);}
        }
        let j=0;let volume=load64(t+72);
        while j<3 {
            let g=t+24+j*16;
            let dot=f64_sub(f64_mul(load64(g+8),load64(field)),f64_mul(load64(g),load64(field+8)));
            store64(grad+j*8,dot);
            let row=load64(t+j*8);
            if !load8(fixed+row) {drv_acc(res+8*row,cad_f64_neg(f64_mul(f64_mul(sec,volume),dot)));}
            j=j+1;
        }
        if coo {
            j=0;
            while j<3 {
                let row=load64(t+8*j);
                if !load8(fixed+row) {
                    let k=0;let g=t+24+j*16;
                    while k<3 {
                        let c=load64(t+8*k);
                        if !load8(fixed+c) {
                            let f=t+24+k*16;
                            let gram=f64_add(f64_mul(load64(g),load64(f)),f64_mul(load64(g+8),load64(f+8)));
                            let proj=f64_mul(load64(grad+j*8),load64(grad+k*8));
                            let v=f64_mul(volume,f64_add(f64_mul(sec,gram),f64_mul(factor,proj)));
                            if !cad_coo_add(coo,row,c,v) {return 0;}
                        }
                        k=k+1;
                    }
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    store64(scratch+56,f64_sqrt(steel));return 1;
}

fn drv_em_weights(m,theta,weight,deriv) {
    let h=0;
    while h<load64(m+128) {
        let k=h*2+1;let i=(3+2*h)*8;
        let c=f64_cos(drv_scale(theta,k));let s=f64_sin(drv_scale(theta,k));
        store64(weight+i,c);store64(weight+i+8,s);
        store64(deriv+i,drv_scale(s,-k*load64(m+16)));
        store64(deriv+i+8,drv_scale(c,k*load64(m+16)));
        h=h+1;
    }
    return 0;
}
fn drv_bh_operating_point(m,tri,fixed,nt,rhs,az,coupling,curve,point) {
    let n=load64(m+144);let cols=3+2*load64(m+128);
    let force=drv_zeros(n*8);let virtual=drv_zeros(n*8);let a=drv_zeros(n*8);
    let residual=drv_zeros(n*8);let update=drv_zeros(n*8);let trial=drv_zeros(n*8);
    let work=drv_zeros(64);let weights=drv_zeros(cols*8);let deriv=drv_zeros(cols*8);
    let theta=drv_scale(drv_rad(load64(point)),load64(m+16));
    drv_em_weights(m,theta,weights,deriv);
    let linkage=f64_hypot(load64(coupling+24),load64(coupling+32));
    let norm=drv_scale(linkage,load64(m+16));let i=0;
    let amps=f64_mul(f64_sqrt(cad_f64_two()),load64(m+64));
    while i<cols {
        if i<3 {
            let q=f64_div(cad_la_dot(coupling+8*i*cols+24,deriv+24,2),norm);
            store64(weights+8*i,f64_mul(amps,q));
        }
        cad_la_axpy(a,load64(weights+8*i),az+i*n*8,n);
        cad_la_axpy(force,load64(weights+8*i),rhs+i*n*8,n);
        cad_la_axpy(virtual,load64(deriv+8*i),rhs+i*n*8,n);
        i=i+1;
    }
    store64(point+40,f64_mul(cad_la_dot(a,virtual,n),f64_div(load64(m+56),drv_mu0())));
    let scale=cad_la_norm2(force,n);if !f64_gt(scale,0) {return 0;}
    let step=0;
    while step<24 {
        let coo=cad_coo_new(nt*9+n);if !coo {return 0;}
        let ok=drv_bh_system(m,tri,nt,fixed,curve,a,force,residual,coo,work);
        let magnitude=cad_la_norm2(residual,n);let rel=f64_div(magnitude,scale);
        if !ok || !f64_is_finite(rel) {cad_coo_free(coo);return 0;}
        if f64_lt(rel,cad_f64_pow10(-8)) {
            cad_coo_free(coo);
            let peak=load64(work+56);let end=load64(curve+8)+(load64(curve)-1)*16;
            if f64_gt(peak,load64(end)) {return -1;}
            let torque=f64_mul(cad_la_dot(a,virtual,n),f64_div(load64(m+56),drv_mu0()));
            store64(point+8,torque);store64(point+16,peak);store64(point+24,rel);store64(point+32,step);
            return 1;
        }
        let csr=cad_coo_to_csr(coo,n);cad_coo_free(coo);if !csr {return 0;}
        i=0;while i<n {store64(residual+i*8,f64_div(load64(residual+i*8),magnitude));i=i+1;}
        cad_la_zero(update,n);
        let iterations=cad_la_csr_pcg(csr,residual,update,2400,cad_f64_pow10(-9));cad_csr_free(csr);
        if !iterations {return 0;}
        let damping=magnitude;let attempt=0;let accepted=0;
        while attempt<14 && !accepted {
            cad_la_copy(trial,a,n);cad_la_axpy(trial,damping,update,n);
            if drv_bh_system(m,tri,nt,fixed,curve,trial,force,residual,0,work) &&
                f64_lt(cad_la_norm2(residual,n),magnitude) {
                let tmp=a;a=trial;trial=tmp;accepted=1;
            }
            attempt=attempt+1;damping=drv_ratio(damping,2);
        }
        if !accepted {return 0;}
        step=step+1;
    }
    return 0;
}
fn drv_bh_sweep(m,tri,fixed,nt,rhs,az,coupling,curve) {
    let i=0;let mark=m_mark();
    while i<load64(curve+16) {
        let ok=drv_bh_operating_point(m,tri,fixed,nt,rhs,az,coupling,curve,load64(curve+24)+i*48);
        m_reset(mark);if ok!=1 {return ok;}i=i+1;
    }
    return 1;
}
fn drv_bh_report(out,curve,ok) {
    if ok<0 {return drv_unknown(out,"steelBH","Operating flux exceeds the last supplied B-H sample");}
    if !ok {return drv_unknown(out,"steelBH","Nonlinear operating point did not converge");}
    let rows=j_array();j_add(out,"nonlinearPoints",rows);let i=0;let delta=0;let peak=0;
    while i<load64(curve+16) {
        let p=load64(curve+24)+48*i;let row=j_object();j_add(rows,0,row);
        drv_put(row,"rotorDeg",load64(p));drv_put(row,"torqueNm",load64(p+8));
        drv_put(row,"peakSteelT",load64(p+16));drv_put(row,"relativeResidual",load64(p+24));
        drv_put(row,"linearTorqueNm",load64(p+40));peak=cad_f64_max(peak,load64(p+16));
        delta=cad_f64_max(delta,cad_f64_abs(f64_sub(load64(p+40),load64(p+8))));
        cg_j_int(row,"newtonIterations",load64(p+32));i=i+1;
    }
    drv_put(out,"maxNonlinearDeltaNm",delta);drv_put(out,"nonlinearPeakSteelT",peak);
    return out;
}
