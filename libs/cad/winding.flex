// Balanced three-phase, double-layer star winding. One coil starts per
// slot. Signed phase numbers ±1,±2,±3 indicate U,V,W and lead polarity.
// All coils in a phase are series-connected. Strands are wound in hand.
import "drive-common.flex";

// Sector boundaries are half-open. Integer arithmetic breaks exact ties
// consistently, including the 24-slot / 28-pole case.
fn drv_phase(slot,slots,pairs) {
    let belt=((slot*pairs*12+slots)/(2*slots))%6;
    if belt==0 {return 1;}if belt==1 {return -3;}if belt==2 {return 2;}
    if belt==3 {return -1;}if belt==4 {return 3;}return -2;
}
fn drv_phase_count(slots,pairs,pitch,harmonic,phases) {
    let step=f64_mul(drv_tau(),cad_f64_frac(pairs*harmonic,slots));
    let s=0;
    while s<slots {
        let phase=drv_phase(s,slots,pairs);let direction=1;
        if phase<0 {direction= -1;phase= -phase;}
        let v=phases+24*(phase-1);
        let a=drv_scale(step,s);let b=drv_scale(step,(s+pitch)%slots);
        drv_acc(v,drv_scale(f64_sub(f64_cos(a),f64_cos(b)),direction));
        drv_acc(v+8,drv_scale(f64_sub(f64_sin(a),f64_sin(b)),direction));
        store64(v+16,load64(v+16)+1);s=s+1;
    }
    return 0;
}
fn drv_winding_factor(v) {
    if !load64(v+16) {return 0;}
    return drv_ratio(f64_hypot(load64(v),load64(v+8)),2*load64(v+16));
}
fn drv_winding_topology(out,spec) {
    let slots=drv_int(out,spec,"slots",3,360);
    let poles=drv_int(out,spec,"poles",2,360);
    let pitch=drv_int(out,spec,"coilPitchSlots",1,359);
    if !drv_ready(out) {return 0;}
    if poles%2 || slots%3 || pitch>=slots {
        drv_invalid(out,"topology","Use even poles, slots divisible by three and pitch shorter than the circumference");return 0;
    }
    let pairs=poles/2;let phases=drv_zeros(72);
    drv_phase_count(slots,pairs,pitch,1,phases);
    let kw=drv_winding_factor(phases);let ok=f64_gt(kw,cad_f64_pow10(-8));let i=0;
    while i<3 {
        let v=phases+24*i;
        // The three winding vectors must be equal after a -120 degree
        // electrical rotation for each successive phase.
        let a=f64_mul(drv_tau(),cad_f64_frac(i,3));
        let x=f64_add(f64_mul(load64(v),f64_cos(a)),f64_mul(load64(v+8),f64_sin(a)));
        let y=f64_sub(f64_mul(load64(v+8),f64_cos(a)),f64_mul(load64(v),f64_sin(a)));
        if load64(v+16)*3!=slots || f64_gt(f64_hypot(f64_sub(x,load64(phases)),f64_sub(y,load64(phases+8))),cad_f64_pow10(-7)) {ok=0;}
        i=i+1;
    }
    if !ok {drv_fail(out,"topology","Unbalanced series phases or zero fundamental");return 0;}
    return phases;
}
fn cad_winding(spec) {
    let out=drv_report("winding","Three-phase series star, double layer, one coil per slot");
    let phases=drv_winding_topology(out,spec);
    if !phases {return out;}
    let slots=j_integer(spec,"slots");let pairs=j_integer(spec,"poles")/2;
    let pitch=j_integer(spec,"coilPitchSlots");
    let coils=j_array();j_add(out,"coils",coils);let i=0;
    while i<slots {
        let coil=j_object();cg_j_int(coil,"startSlot",i+1);cg_j_int(coil,"returnSlot",(i+pitch)%slots+1);
        cg_j_int(coil,"phase",drv_phase(i,slots,pairs));j_add(coils,0,coil);i=i+1;
    }
    cg_j_int(out,"coilsPerPhase",slots/3);drv_put(out,"windingFactor",drv_winding_factor(phases));
    let fifth=drv_zeros(72);let seventh=drv_zeros(72);
    drv_phase_count(slots,pairs,pitch,5,fifth);drv_phase_count(slots,pairs,pitch,7,seventh);
    drv_put(out,"fifthFactor",drv_winding_factor(fifth));drv_put(out,"seventhFactor",drv_winding_factor(seventh));
    let turns=drv_int(out,spec,"turnsPerCoil",1,10000);
    let strands=drv_int(out,spec,"strands",1,500);
    let bare=drv_pos(out,spec,"bareDiameterMm");
    let insulation=drv_pos(out,spec,"insulatedDiameterMm");
    let slot=drv_pos(out,spec,"usableSlotMm2");let stack=drv_pos(out,spec,"stackLengthMm");
    let end=drv_pos(out,spec,"endTurnMm");let lead=drv_nn(out,spec,"phaseLeadMm");
    let rho=drv_pos(out,spec,"resistivityNanoOhmM");
    if !drv_ready(out) {return out;}
    if f64_lt(insulation,bare) {return drv_invalid(out,"insulatedDiameterMm","Smaller than bare conductor");}
    let unit=drv_ratio(drv_scale(cad_f64_pi(),strands),4);
    let area=f64_mul(unit,drv_sq(bare));
    let copper=f64_div(drv_scale(area,2*turns),slot);
    let fill=f64_div(drv_scale(f64_mul(unit,drv_sq(insulation)),2*turns),slot);
    let length=drv_ratio(f64_add(lead,drv_scale(f64_add(stack,end),2*turns*(slots/3))),1000);
    let r=drv_ratio(f64_div(f64_mul(length,rho),area),1000);
    cg_j_int(out,"turnsPerPhase",turns*(slots/3));
    drv_put(out,"copperFill",copper);drv_put(out,"insulatedFill",fill);
    drv_put(out,"phaseConductorMm2",area);drv_put(out,"phaseLengthM",length);
    drv_put(out,"totalWireM",drv_scale(length,3*strands));
    drv_put(out,"phaseResistanceOhm",r);drv_put(out,"lineResistanceOhm",drv_scale(r,2));
    let max=drv_eff(out,spec,"maxInsulatedFill");
    if j_get(spec,"maxInsulatedFill") {drv_limit(out,"maxInsulatedFill",fill,max);}
    let amps=drv_nn(out,spec,"phaseArms");let density=drv_pos(out,spec,"maxDensityAmm2");
    if j_get(spec,"phaseArms") {
        drv_put(out,"lossW",drv_scale(f64_mul(drv_sq(amps),r),3));
        drv_put(out,"densityAmm2",f64_div(amps,area));
        if j_get(spec,"maxDensityAmm2") {drv_limit(out,"maxDensityAmm2",f64_div(amps,area),density);}
    }
    return out;
}
