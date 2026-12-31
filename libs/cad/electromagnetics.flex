// Surface PM outer rotor. A full-turn conforming polar mesh follows the
// stator teeth and slots. A constant-permeability magnet band lets the
// remanence rotate continuously without changing the stiffness matrix.
// Solve two real basis fields per odd magnet harmonic and one per phase.
import "magnetic-steel.flex";
import "winding.flex";

fn drv_em_input(out,spec) {
    if !drv_winding_topology(out,spec) {return 0;}
    let slots=j_integer(spec,"slots");let poles=j_integer(spec,"poles");
    let turns=drv_int(out,spec,"turnsPerCoil",1,10000);
    let arc=drv_eff(out,spec,"magnetArcFraction");let slot=drv_eff(out,spec,"slotFraction");
    let stack=drv_pos(out,spec,"stackLengthMm");
    if j_get(spec,"activeLengthMm") {
        let active=drv_pos(out,spec,"activeLengthMm");
        if f64_gt(active,stack) {drv_invalid(out,"activeLengthMm","Active span exceeds the lamination stack");}
        stack=active;
    }
    let amp=drv_nn(out,spec,"phaseArms");let rpm=drv_nn(out,spec,"rpm");
    let iron=drv_pos(out,spec,"steelMuR");let magnet=drv_pos(out,spec,"magnetMuR");
    let br=drv_pos(out,spec,"remanenceT");let knee=drv_pos(out,spec,"saturationT");
    let div=drv_opt_int(out,spec,"sectorsPerSlot",4,64,16);
    let refine=drv_opt_int(out,spec,"radialRefinement",1,4,1);
    let harmonics=drv_opt_int(out,spec,"harmonicPairs",1,8,6);
    let steps=drv_opt_int(out,spec,"samples",8,360,48);
    let radii=drv_zeros(48);
    store64(radii,drv_ratio(drv_pos(out,spec,"statorBoreRadiusMm"),1000));
    store64(radii+8,drv_ratio(drv_pos(out,spec,"slotRootRadiusMm"),1000));
    store64(radii+16,drv_ratio(drv_pos(out,spec,"tipRadiusMm"),1000));
    store64(radii+24,drv_ratio(drv_pos(out,spec,"magnetInnerRadiusMm"),1000));
    store64(radii+32,drv_ratio(drv_pos(out,spec,"magnetOuterRadiusMm"),1000));
    store64(radii+40,drv_ratio(drv_pos(out,spec,"rotorRadiusMm"),1000));
    if !drv_ready(out) {return 0;}
    let layer=1;
    while layer<6 {
        if f64_le(load64(radii+layer*8),load64(radii+layer*8-8)) {
            drv_invalid(out,"radii","Expected increasing bore, root, tip, inner magnet, outer magnet and rotor radii");return 0;
        }
        layer=layer+1;
    }
    let sectors=div*slots;let n=sectors*(11*refine+1);
    if div%4 || sectors<=poles*(2*harmonics-1) || steps<=4*(2*harmonics-1) {
        drv_invalid(out,"resolution","Use a multiple of 4 sectors per slot and resolve the highest spatial and torque harmonics");return 0;
    }
    if n>30000 || n*(2*harmonics+3)*steps>11000000 {
        drv_invalid(out,"resolution","Mesh and angle budget exceeded. Reduce refinement or samples");return 0;
    }
    if f64_ge(slot,cad_f64_one()) || f64_lt(iron,cad_f64_one()) || f64_lt(magnet,cad_f64_one()) {
        drv_invalid(out,"materials","Use positive tooth width and relative permeabilities at least one");return 0;
    }
    let model=drv_zeros(160);
    store64(model,radii);store64(model+8,slots);store64(model+16,poles/2);
    store64(model+24,turns);store64(model+32,j_integer(spec,"coilPitchSlots"));
    store64(model+40,arc);store64(model+48,slot);store64(model+56,drv_ratio(stack,1000));
    store64(model+64,amp);store64(model+72,rpm);store64(model+80,iron);store64(model+88,magnet);
    store64(model+96,br);store64(model+104,knee);store64(model+112,div);store64(model+120,refine);
    store64(model+128,harmonics);store64(model+136,steps);store64(model+144,n);
    return model;
}
fn drv_em_radius(radii,index) {
    let v=load64(radii);let i=0;
    while i<5 {
        let span=2;if i==1 {span=4;}else if i==4 {span=1;}
        let next=load64(radii+(i+1)*8);
        if f64_le(index,drv_i(span)) {return f64_add(v,f64_mul(f64_sub(next,v),drv_ratio(index,span)));}
        index=f64_sub(index,drv_i(span));v=next;i=i+1;
    }
    return v;
}
fn drv_em_angles(m) {
    let slots=load64(m+8);let div=load64(m+112);let count=slots*div;
    let a=drv_zeros((count+1)*8);let tooth=f64_sub(cad_f64_one(),load64(m+48));
    let pitch=drv_ratio(drv_tau(),slots);
    let i=0;
    while i<count {
        let width=load64(m+48);
        if i%div<div/4 || i%div>=3*div/4 {width=tooth;}
        store64(a+8*(i+1),f64_add(load64(a+i*8),f64_mul(pitch,drv_ratio(width,div/2))));
        i=i+1;
    }
    return a;
}
fn drv_em_nodes(m,angles,fixed) {
    let count=load64(m+8)*load64(m+112);let f=load64(m+120);
    let nodes=drv_zeros(load64(m+144)*16);let k=0;
    while k<=11*f {
        let r=drv_em_radius(load64(m),cad_f64_frac(k,f));let i=0;
        while i<count {
            let at=k*count+i;let a=load64(angles+8*i);
            store64(nodes+16*at,f64_mul(r,f64_cos(a)));store64(nodes+16*at+8,f64_mul(r,f64_sin(a)));
            if !k || k==11*f {store8(fixed+at,1);}
            i=i+1;
        }
        k=k+1;
    }
    return nodes;
}
// One ampere in a phase drives opposite sides of its coils. Normalization
// by the actual faceted slot area conserves total ampere-turns.
fn drv_em_coil(t,fixed,rhs,m,slot,area) {
    let slots=load64(m+8);let pitch=load64(m+32);let pairs=load64(m+16);
    let j=f64_div(drv_i(load64(m+24)),area);let i=0;
    while i<2 {
        let sign=1;let s=slot;
        if i {s=(s+slots-pitch)%slots;sign= -1;}
        let p=drv_phase(s,slots,pairs);
        if p<0 {p= -p;sign= -sign;}
        drv_source(t,fixed,rhs+(p-1)*load64(m+144)*8,drv_scale(j,sign),0,0);
        i=i+1;
    }
    return 0;
}
fn drv_em_magnet(t,fixed,rhs,m,angle,half) {
    let arc=f64_mul(load64(m+40),drv_ratio(cad_f64_pi(),2));
    let br=f64_div(drv_scale(load64(m+96),4),cad_f64_pi());
    let nx=f64_cos(angle);let ny=f64_sin(angle);let h=0;
    while h<load64(m+128) {
        let k=2*h+1;let order=k*load64(m+16);
        let width=drv_scale(half,order);
        // Exact cancellations (e.g. fifth harmonic at 80% pole arc)
        // should give zero, not a numerically singular round-off load.
        let coeff=f64_sin(drv_scale(arc,k));
        if f64_lt(cad_f64_abs(coeff),cad_f64_pow10(-14)) {coeff=0;}
        let strength=f64_mul(f64_mul(br,drv_ratio(coeff,k)),f64_div(f64_sin(width),width));
        let a=drv_scale(angle,order);let c=f64_mul(strength,f64_cos(a));let s=f64_mul(strength,f64_sin(a));
        let v=rhs+(3+2*h)*load64(m+144)*8;
        drv_source(t,fixed,v,0,f64_mul(nx,c),f64_mul(ny,c));
        drv_source(t,fixed,v+load64(m+144)*8,0,f64_mul(nx,s),f64_mul(ny,s));
        h=h+1;
    }
    return 0;
}
fn drv_em_mesh(m,tri,fixed,rhs) {
    let angles=drv_em_angles(m);let nodes=drv_em_nodes(m,angles,fixed);
    let div=load64(m+112);let f=load64(m+120);let count=load64(m+8)*div;
    let slotArea=drv_zeros(8*load64(m+8));let layer=0;
    while layer<11*f {
        let i=0;
        while i<count {
            let a=layer*count+i;let b=layer*count+(i+1)%count;
            let t=tri+2*a*DRV_TRI_BYTES;
            let mu=load64(m+80);let slot=0;
            if layer>=2*f && layer<6*f && i%div>=div/4 && i%div<div*3/4 {slot=1;mu=cad_f64_one();}
            if layer>=6*f && layer<8*f {mu=cad_f64_one();}
            if layer>=8*f && layer<10*f {mu=load64(m+88);}
            // Mirror each diagonal about the tooth and slot centres.
            if i%div>=div/2 {let swap=b;b=a;a=swap;}
            if !drv_triangle(t,nodes,a,a+count,b+count,mu) || !drv_triangle(t+DRV_TRI_BYTES,nodes,a,b+count,b,mu) {return 0;}
            if slot {drv_acc(slotArea+(i/div)*8,f64_add(load64(t+72),load64(t+DRV_TRI_BYTES+72)));}
            if layer>=8*f && layer<10*f {
                let left=load64(angles+8*i);let half=drv_ratio(f64_sub(load64(angles+8*i+8),left),2);
                drv_em_magnet(t,fixed,rhs,m,f64_add(left,half),half);
                drv_em_magnet(t+DRV_TRI_BYTES,fixed,rhs,m,f64_add(left,half),half);
            }
            i=i+1;
        }
        layer=layer+1;
    }
    layer=2*f;
    while layer<6*f {
        let i=0;
        while i<count {
            if i%div>=div/4 && i%div<div*3/4 {
                let t=tri+(layer*count+i)*2*DRV_TRI_BYTES;let slot=i/div;
                drv_em_coil(t,fixed,rhs,m,slot,load64(slotArea+slot*8));
                drv_em_coil(t+DRV_TRI_BYTES,fixed,rhs,m,slot,load64(slotArea+slot*8));
            }
            i=i+1;
        }
        layer=layer+1;
    }
    store64(m+152,load64(slotArea));return 1;
}

// L_ij = axial length / mu0 * F_i^T K^-1 F_j. The first three
// rows are phase flux linkages. The rotor angle derivative contracts
// against the full solution, giving the coenergy torque at fixed current.
fn drv_em_solve(m,tri,fixed,nt,rhs,az,coupling) {
    let n=load64(m+144);let columns=3+2*load64(m+128);
    let csr=drv_matrix(tri,nt,n,fixed,0,0);if !csr {return 0;}
    let length=f64_div(load64(m+56),drv_mu0());let mode=0;let iterations=0;let unit=drv_zeros(n*8);
    while mode<columns {
        let v=az+mode*n*8;
        let force=rhs+mode*n*8;let norm=cad_la_norm2(force,n);
        let it=1;
        if f64_gt(norm,0) {
            let at=0;
            while at<n {store64(unit+8*at,f64_div(load64(force+8*at),norm));at=at+1;}
            it=cad_la_csr_pcg(csr,unit,v,2400,cad_f64_pow10(-9));
            at=0;while at<n {store64(v+8*at,f64_mul(load64(v+8*at),norm));at=at+1;}
        }
        if !it {cad_csr_free(csr);return 0;}
        iterations=iterations+it;
        let i=0;
        while i<=mode {
            let flux=f64_mul(length,cad_la_dot(v,rhs+n*i*8,n));
            store64(coupling+(i*columns+mode)*8,flux);
            store64(coupling+(mode*columns+i)*8,flux);i=i+1;
        }
        mode=mode+1;
    }
    cad_csr_free(csr);return iterations;
}
fn drv_em_sweep(m,tri,nt,az,coupling,trace,result) {
    let n=load64(m+144);let cols=3+2*load64(m+128);let steps=load64(m+136);
    let count=load64(m+8)*load64(m+112);let refine=load64(m+120);
    let weight=drv_zeros(8*cols);let derivative=drv_zeros(8*cols);
    let b=drv_zeros(16);let field=drv_zeros(n*8);let psi=drv_zeros(8*cols);
    let amps=f64_mul(f64_sqrt(cad_f64_two()),load64(m+64));let omega=drv_rads(load64(m+72));
    let flux=f64_hypot(load64(coupling+24),load64(coupling+32));
    let peak=drv_scale(flux,load64(m+16));
    let kt=f64_div(drv_scale(peak,3),f64_sqrt(cad_f64_two()));
    if !f64_gt(peak,cad_f64_pow10(-15)) {return 0;}
    let angle=0;let steel=0;let gap=0;let mean=0;let max=0;let min=0;let ripple=0;let emf=0;
    while angle<steps {
        let theta=f64_mul(drv_tau(),cad_f64_frac(angle,steps));
        drv_em_weights(m,theta,weight,derivative);
        // Current follows the no-load fundamental EMF. Harmonics and
        // cogging torque remain in the instantaneous result.
        cad_la_matvec(coupling,derivative,psi,cols,cols);
        let cog=cad_la_dot(weight+24,psi+24,cols-3);let i=0;
        while i<3 {
            let phase=coupling+8*i*cols;
            let unit=f64_div(cad_la_dot(phase+24,derivative+24,2),peak);
            store64(weight+8*i,f64_mul(amps,unit));i=i+1;
        }
        let torque=f64_add(cog,cad_la_dot(weight,psi,3));
        if !angle || f64_gt(torque,max) {max=torque;}
        if !angle || f64_lt(torque,min) {min=torque;}
        mean=f64_add(mean,torque);ripple=cad_f64_max(ripple,cad_f64_abs(cog));
        let volts=f64_mul(load64(psi),omega);emf=f64_add(emf,drv_sq(volts));
        cad_la_zero(field,n);i=0;
        while i<cols {cad_la_axpy(field,load64(weight+i*8),az+i*n*8,n);i=i+1;}
        i=0;
        while i<nt {
            let t=tri+DRV_TRI_BYTES*i;let layer=i/(2*count*refine);
            let f=drv_field(t,field,b);
            if layer>=6 && layer<8 {gap=cad_f64_max(gap,f);}
            else if (layer<6 || layer>=10) && f64_eq(load64(t+80),f64_div(cad_f64_one(),load64(m+80))) {
                steel=cad_f64_max(steel,f);
            }
            i=i+1;
        }
        let point=trace+angle*32;
        store64(point,drv_ratio(drv_scale(drv_i(angle),360),steps*load64(m+16)));
        store64(point+8,torque);store64(point+16,cog);store64(point+24,volts);angle=angle+1;
    }
    store64(result,flux);store64(result+8,kt);store64(result+16,f64_sqrt(drv_ratio(emf,steps)));
    store64(result+24,drv_ratio(mean,steps));store64(result+32,f64_sub(max,min));
    store64(result+40,ripple);store64(result+48,f64_sqrt(steel));store64(result+56,f64_sqrt(gap));
    // Balanced phase inductance including mutual coupling, excluding end turns.
    let inductance=0;let j=0;
    while j<3 {
        inductance=f64_add(inductance,f64_sub(load64(coupling+8*(j*cols+j)),load64(coupling+8*(j*cols+(j+1)%3))));
        j=j+1;
    }
    store64(result+64,drv_ratio(inductance,3));
    return 1;
}
fn drv_em_once(spec,include_points) {
    let out=drv_report("electromagnetics","2D linear triangular FEM, radial surface PM outer rotor, sinusoidal phase current");
    let m=drv_em_input(out,spec);if !m {return out;}
    let n=load64(m+144);let cols=3+2*load64(m+128);
    let nt=2*(n-load64(m+8)*load64(m+112));let steps=load64(m+136);
    let curve=0;if include_points {curve=drv_bh_input(out,spec,n);}let nonlinear=0;if !drv_ready(out) {return out;}
    let trace=drv_zeros(steps*32);let result=drv_zeros(72);
    let mark=m_mark();
    let tri=drv_zeros(nt*DRV_TRI_BYTES);let fixed=drv_zeros((n+7)/8*8);
    let rhs=drv_zeros(n*cols*8);let az=drv_zeros(n*cols*8);let coupling=drv_zeros(cols*cols*8);
    let built=drv_em_mesh(m,tri,fixed,rhs);let iterations=0;let solved=0;
    if built {
        iterations=drv_em_solve(m,tri,fixed,nt,rhs,az,coupling);
        if iterations {solved=drv_em_sweep(m,tri,nt,az,coupling,trace,result);}
        if solved && curve {nonlinear=drv_bh_sweep(m,tri,fixed,nt,rhs,az,coupling,curve);}
    }
    m_reset(mark);
    if !built {return drv_invalid(out,"mesh","Degenerate cross-section");}
    if !iterations {return drv_unknown(out,"solver","Magnetostatic solve did not converge");}
    if !solved {return drv_unknown(out,"flux","No usable fundamental linkage");}
    if curve {
        drv_bh_report(out,curve,nonlinear);
        if nonlinear==1 && j_get(spec,"maxNonlinearDeltaNm") {
            drv_limit(out,"maxNonlinearDeltaNm",drv_get(out,"maxNonlinearDeltaNm"),drv_nn(out,spec,"maxNonlinearDeltaNm"));
        }
        if nonlinear==1 && f64_gt(drv_get(out,"nonlinearPeakSteelT"),load64(m+104)) {
            drv_fail(out,"steelBH","Nonlinear operating point exceeds the supplied steel limit");
        }
    }
    cg_j_text(out,"limits","Constant permeability sweep. Nonlinear points, when present, use the supplied steel curve. Check mesh sensitivity before using ripple or cogging.");
    cg_j_int(out,"nodes",n);cg_j_int(out,"triangles",nt);cg_j_int(out,"iterations",iterations);
    cg_j_int(out,"basisSolves",cols);cg_j_int(out,"maxHarmonic",2*load64(m+128)-1);
    drv_put(out,"grossSlotMm2",drv_scale(load64(m+152),1000000));
    drv_put(out,"airGapMm",drv_scale(f64_sub(load64(load64(m)+24),load64(load64(m)+16)),1000));
    drv_put(out,"phaseFluxPeakWb",load64(result));drv_put(out,"torqueNmPerArms",load64(result+8));
    drv_put(out,"backEmfPhaseVrms",load64(result+16));drv_put(out,"meanTorqueNm",load64(result+24));
    drv_put(out,"ripplePeakToPeakNm",load64(result+32));drv_put(out,"coggingPeakNm",load64(result+40));
    drv_put(out,"peakSteelT",load64(result+48));drv_put(out,"peakGapT",load64(result+56));
    drv_put(out,"phaseInductanceH",load64(result+64));
    let rows=j_array();j_add(out,"samples",rows);let i=0;
    while i<steps {
        let p=trace+i*32;let row=j_object();j_add(rows,0,row);
        drv_put(row,"rotorDeg",load64(p));drv_put(row,"torqueNm",load64(p+8));
        drv_put(row,"coggingNm",load64(p+16));drv_put(row,"phaseUEmfV",load64(p+24));i=i+1;
    }
    if f64_gt(load64(result+48),load64(m+104)) {
        drv_fail(out,"saturationT","Linear steel model exceeds the supplied knee. Torque requires nonlinear validation");
    }
    if j_get(spec,"minTorqueNm") {drv_minimum(out,"minTorqueNm",load64(result+24),drv_nn(out,spec,"minTorqueNm"));}
    if j_get(spec,"maxRippleNm") {drv_limit(out,"maxRippleNm",load64(result+32),drv_nn(out,spec,"maxRippleNm"));}
    return out;
}

// Optional two-grid sensitivity check. Retain the finer result and flag
// excessive changes as uncertainty even when the nominal target passes.
fn cad_electromagnetics(spec) {
    let study=j_get(spec,"refinement");
    let coarse=drv_em_once(spec,!study);
    if j_get(spec,"maxNonlinearDeltaNm") && !j_get(spec,"steelBH") {
        return drv_invalid(coarse,"maxNonlinearDeltaNm","This limit requires a steel curve and operating points");
    }
    if !study {
        if j_get(spec,"maxRippleNm") && drv_ready(coarse) {
            drv_unknown(coarse,"refinement","Check mesh sensitivity before accepting a torque ripple limit");
        }
        return coarse;
    }
    if j_kind(study)!=4 {return drv_invalid(coarse,"refinement","Expected mesh settings and tolerances");}
    if !j_get(coarse,"torqueNmPerArms") || !j_value(j_get(coarse,"ok")) {return coarse;}
    let check=drv_report("refinement","Absolute changes except for the relative torque constant");
    let sectors=drv_int(check,study,"sectorsPerSlot",4,64);
    let radial=drv_int(check,study,"radialRefinement",1,4);
    let tol=drv_pos(check,study,"maxRelativeKt");let cog=drv_pos(check,study,"maxCoggingChangeNm");
    let steel=drv_pos(check,study,"maxSteelChangeT");let ripple=drv_pos(check,study,"maxRippleChangeNm");
    let initial=drv_opt_int(check,spec,"sectorsPerSlot",4,64,16);
    let layers=drv_opt_int(check,spec,"radialRefinement",1,4,1);
    if !drv_ready(check) {return drv_add_report(coarse,check);}
    if sectors<initial || radial<layers || (sectors==initial && radial==layers) {
        return drv_invalid(coarse,"refinement","Increase angular or radial resolution without decreasing the other");
    }
    let input=cg_json_copy(spec);cg_j_int(input,"sectorsPerSlot",sectors);cg_j_int(input,"radialRefinement",radial);
    let fine=drv_em_once(input,1);
    if !j_get(fine,"torqueNmPerArms") {return fine;}
    let change=f64_div(cad_f64_abs(f64_sub(drv_get(coarse,"torqueNmPerArms"),drv_get(fine,"torqueNmPerArms"))),drv_get(fine,"torqueNmPerArms"));
    let dc=cad_f64_abs(f64_sub(drv_get(coarse,"coggingPeakNm"),drv_get(fine,"coggingPeakNm")));
    let ds=cad_f64_abs(f64_sub(drv_get(coarse,"peakSteelT"),drv_get(fine,"peakSteelT")));
    let dr=cad_f64_abs(f64_sub(drv_get(coarse,"ripplePeakToPeakNm"),drv_get(fine,"ripplePeakToPeakNm")));
    cg_j_int(check,"coarseNodes",j_integer(coarse,"nodes"));cg_j_int(check,"fineNodes",j_integer(fine,"nodes"));
    drv_put(check,"relativeKt",change);drv_put(check,"coggingChangeNm",dc);
    drv_put(check,"steelChangeT",ds);drv_put(check,"rippleChangeNm",dr);
    if f64_gt(change,tol) {drv_unknown(check,"torqueNmPerArms","Torque constant is mesh sensitive");}
    if f64_gt(dc,cog) {drv_unknown(check,"coggingPeakNm","Cogging is mesh sensitive");}
    if f64_gt(ds,steel) {drv_unknown(check,"peakSteelT","Steel field is mesh sensitive");}
    if f64_gt(dr,ripple) {drv_unknown(check,"ripplePeakToPeakNm","Ripple is mesh sensitive");}
    if !drv_ready(coarse) && drv_ready(fine) {drv_unknown(check,"status","Coarse and fine meshes disagree on a limit");}
    return drv_add_report(fine,check);
}
