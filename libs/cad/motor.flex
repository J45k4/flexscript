// Standalone motor studies and composition. Inputs are never mutated.
// Each individual study can also be imported independently.
import "bearing-load.flex";
import "tolerance-stack.flex";
import "gear-analysis.flex";
import "fatigue.flex";
import "electromagnetics.flex";
import "drive-cycle.flex";

fn cad_drive_kind(index) {
    if index==0 {return "winding";}
    if index==1 {return "electromagnetics";}
    if index==2 {return "thermal_network";}
    if index==3 {return "gear_analysis";}
    if index==4 {return "tolerance_stack";}
    if index==5 {return "bearing_load";}
    if index==6 {return "power_integrity";}
    if index==7 {return "fatigue";}
    if index==8 {return "drive_cycle";}
    return "motor";
}
fn cad_drive_kind_known(kind) {
    let i=0;while i<10 {if m_eq(cad_drive_kind(i),kind) {return 1;}i=i+1;}
    return 0;
}
fn drv_study(kind,spec) {
    if m_eq(kind,"winding") {return cad_winding(spec);}
    if m_eq(kind,"electromagnetics") {return cad_electromagnetics(spec);}
    if m_eq(kind,"thermal_network") {return cad_thermal_network(spec);}
    if m_eq(kind,"gear_analysis") {return cad_gear_analysis(spec);}
    if m_eq(kind,"tolerance_stack") {return cad_tolerance_stack(spec);}
    if m_eq(kind,"bearing_load") {return cad_bearing_load(spec);}
    if m_eq(kind,"power_integrity") {return cad_power_integrity(spec);}
    if m_eq(kind,"fatigue") {return cad_fatigue(spec);}
    if m_eq(kind,"drive_cycle") {return cad_drive_cycle(spec);}
    return drv_invalid(drv_report(kind,"Unknown drive study"),"kind","Unsupported analysis");
}
fn drv_link_setting(out,dst,src,key) {
    if j_get(src,key) && j_get(dst,key) && !f64_eq(drv_get(src,key),drv_get(dst,key)) {
        drv_invalid(out,key,"Conflicting linked parameters");
    }
    drv_copy_setting(dst,src,key);return 0;
}
fn drv_section(out,spec,key) {
    let s=j_get(spec,key);if !s {return j_object();}
    if j_kind(s)!=4 {drv_invalid(out,key,"Expected a study object");return j_object();}
    return cg_json_copy(s);
}
fn drv_motor_run(spec) {
    let out=drv_report("motor","Design screening only. No hardware qualification");
    if (j_get(spec,"name") && j_kind(j_get(spec,"name"))!=2) || (j_get(spec,"basis") && j_kind(j_get(spec,"basis"))!=2) {
        return drv_invalid(out,"profile","Expected name and basis to be text");
    }
    drv_copy_setting(out,spec,"name");drv_copy_setting(out,spec,"basis");
    let w=drv_section(out,spec,"winding");let em=drv_section(out,spec,"electromagnetics");
    drv_link_setting(out,em,w,"slots");drv_link_setting(out,em,w,"poles");
    drv_link_setting(out,em,w,"turnsPerCoil");drv_link_setting(out,em,w,"coilPitchSlots");
    drv_link_setting(out,em,w,"stackLengthMm");drv_copy_setting(em,w,"phaseArms");
    let winding=cad_winding(w);let magnetic=cad_electromagnetics(em);
    if j_get(magnetic,"grossSlotMm2") && j_get(w,"usableSlotMm2") {
        drv_limit(winding,"usableSlotMm2",drv_get(w,"usableSlotMm2"),drv_get(magnetic,"grossSlotMm2"));
    }
    drv_add_report(out,winding);drv_add_report(out,magnetic);
    let heat=drv_section(out,spec,"thermal_network");
    let duty=drv_section(out,spec,"drive_cycle");
    let sourced=j_array();j_add(out,"derivedCycleInputs",sourced);
    if !j_get(duty,"thermal") && j_get(heat,"nodes") {
        let net=j_object();drv_copy_setting(net,heat,"ambientC");drv_copy_setting(net,heat,"nodes");drv_copy_setting(net,heat,"links");
        j_add(duty,"thermal",net);j_add(sourced,0,j_text("thermal"));
    }
    if drv_ready(winding) && !j_get(duty,"phaseResistanceOhm") {
        drv_copy_setting(duty,winding,"phaseResistanceOhm");j_add(sourced,0,j_text("phaseResistanceOhm"));
    }
    if drv_ready(magnetic) {
        if !j_get(duty,"torqueNmPerArms") {
            drv_copy_setting(duty,magnetic,"torqueNmPerArms");j_add(sourced,0,j_text("torqueNmPerArms"));
        }
        if !j_get(duty,"phaseInductanceH") {
            drv_copy_setting(duty,magnetic,"phaseInductanceH");j_add(sourced,0,j_text("phaseInductanceH"));
        }
    }
    if j_kind(j_get(em,"poles"))==1 {
        let pairs=j_integer(em,"poles")/2;
        if !j_get(duty,"polePairs") {cg_j_int(duty,"polePairs",pairs);j_add(sourced,0,j_text("polePairs"));}
        else if j_integer(duty,"polePairs")!=pairs {drv_invalid(out,"polePairs","Cycle and field model disagree");}
    }
    let capture=0;
    if j_get(j_get(spec,"power_integrity"),"driveTap") {capture=drv_zeros(8);}
    let cycle=drv_cycle_run(duty,capture);
    if j_get(cycle,"peakPhaseArms") && drv_ready(magnetic) && !j_get(j_get(spec,"drive_cycle"),"torqueNmPerArms") &&
        f64_gt(drv_get(cycle,"peakPhaseArms"),f64_add(drv_get(em,"phaseArms"),cad_f64_pow10(-9))) {
        drv_unknown(cycle,"phaseArms","Cycle exceeds the magnetic operating current that was screened");
    }
    if j_get(cycle,"phaseRmsA") && drv_ready(winding) {
        let density=f64_div(drv_get(cycle,"phaseRmsA"),drv_get(winding,"phaseConductorMm2"));
        drv_put(cycle,"rmsDensityAmm2",density);
        drv_limit(cycle,"maxDensityAmm2",density,drv_get(w,"maxDensityAmm2"));
    }
    // Standalone thermal and electrical experiments can be independent of
    // the cycle. With no standalone heat source, report the linked transient.
    if j_get(heat,"steadyW") || j_get(heat,"steps") || !j_get(cycle,"temperatures") {
        drv_add_report(out,cad_thermal_network(heat));
    }else {
        let temp=drv_report("thermal_network","Transient heat from the drive cycle");
        drv_copy_setting(temp,cycle,"temperatures");drv_copy_setting(temp,cycle,"durationS");
        let p=drv_first(j_get(temp,"temperatures"));
        while p {
            if f64_le(drv_get(p,"marginK"),0) {drv_fail(temp,j_string(p,"id"),"Thermal limit reached");}
            p=drv_next(p);
        }
        if !j_value(j_get(cycle,"tracked")) {drv_unknown(temp,"drive_cycle","Requested motion was not fully tracked");}
        drv_add_report(out,temp);
    }
    let i=3;
    while i<8 {
        let kind=cad_drive_kind(i);
        let input=drv_section(out,spec,kind);
        if i==3 && j_get(input,"drivePeak") {
            drv_add_report(out,drv_gear_from_drive(input,duty,cycle));
        }else if i==7 && j_get(input,"stressMPaPerOutputNm") {
            drv_add_report(out,drv_fatigue_from_drive(input,duty,cycle));
        }else if i==6 && j_get(input,"driveTap") {
            drv_link_setting(out,input,duty,"busV");drv_link_setting(out,input,duty,"maxBusV");
            drv_link_setting(out,input,duty,"capacitanceUf");drv_link_setting(out,input,duty,"sinkA");
            drv_add_report(out,drv_power_from_drive(input,cycle,capture));
        }else {drv_add_report(out,drv_study(kind,input));}
        i=i+1;
    }
    drv_add_report(out,cycle);return out;
}

// Bounded, named what-if experiments. Entries override fields in a study,
// including its arrays as a whole. Geometry binding is done before the sweep.
fn drv_motor_cases(spec) {
    let out=drv_motor_run(spec);
    if !j_get(spec,"variants") {return out;}
    let v=drv_first(drv_items(out,spec,"variants",1,6));let cases=j_array();j_add(out,"variants",cases);
    let names=j_object();
    while v {
        let name=drv_name(out,v,"name");
        if !m_len(name) {return out;}
        if j_get(names,name) {return drv_invalid(out,"variants","Give each variant a unique name");}
        if drv_projection_needed(v,"motor") {return drv_invalid(out,"variants","Geometry and probes belong in the base design");}
        let entry=drv_first(v);let edits=0;
        while entry {
            let study=load64(entry+32);
            if !m_eq(study,"name") {
                if !cad_drive_kind_known(study) || m_eq(study,"motor") || j_kind(entry)!=4 {
                    return drv_invalid(out,study,"Expected a known study override");
                }
                edits=edits+cg_j_count(entry);
            }
            entry=drv_next(entry);
        }
        if !edits {return drv_invalid(out,"variants","A variant needs study overrides");}
        j_add(names,name,j_number(1));
        let sample=j_object();cg_j_text(sample,"name",name);
        let i=0;
        while i<9 {
            let key=cad_drive_kind(i);let row=drv_section(out,spec,key);
            let extra=j_get(v,key);
            if extra && j_kind(extra)!=4 {return drv_invalid(out,key,"Expected a variant object");}
            let p=drv_first(extra);
            while p {
                cg_j_set(row,load64(p+32),cg_json_copy(p));p=drv_next(p);
            }
            j_add(sample,key,row);i=i+1;
        }
        let report=drv_motor_run(sample);j_add(cases,0,report);
        if !j_value(j_get(report,"ok")) {drv_invalid(out,name,"Invalid variant");}
        v=drv_next(v);
    }
    return out;
}
fn drv_projection_needed(spec,kind) {
    let stack=spec;
    if m_eq(kind,"motor") {stack=j_get(spec,"tolerance_stack");}
    if j_get(spec,"geometry") || j_get(spec,"mechanicalChecks") {return 1;}
    let t=drv_first(j_get(stack,"terms"));
    while t {if j_get(t,"probe") {return 1;}t=drv_next(t);}
    return 0;
}
fn cad_motor_review(spec) {return cad_drive_analyze("motor",spec);}
fn cad_drive_analyze(kind,spec) {
    if j_kind(spec)!=4 {return drv_invalid(drv_report(kind,"Drive analysis"),"spec","Expected a JSON object");}
    if drv_projection_needed(spec,kind) {
        return drv_unknown(drv_report(kind,"Geometry binding required"),"assembly","Use cad_drive_project with a mesh for CAD inputs");
    }
    if m_eq(kind,"motor") {return drv_motor_cases(spec);}
    return drv_study(kind,spec);
}

// Use the worst requested output torque and motor speed as independent
// maxima. The resulting input power estimates a bound, not an energy.
fn drv_gear_from_drive(input,duty,cycle) {
    let report=drv_report("gear_analysis","Drive load envelope");
    if j_kind(j_get(input,"drivePeak"))!=5 || !j_value(j_get(input,"drivePeak")) ||
        j_get(input,"pinionRpm") || j_get(input,"pinionTorqueNm") || j_get(input,"outputPeakNm") {
        return drv_invalid(report,"drivePeak","Use true for a load envelope computed solely from motion");
    }
    if !j_get(cycle,"motorPeakRpm") {return drv_unknown(report,"drivePeak","Missing drive demand");}
    drv_link_setting(report,input,duty,"ratio");
    drv_put(input,"pinionRpm",drv_get(cycle,"motorPeakRpm"));
    if j_get(duty,"gearEfficiency") {
        if j_get(input,"efficiency") && !f64_eq(drv_get(input,"efficiency"),drv_get(duty,"gearEfficiency")) {
            return drv_invalid(report,"efficiency","Cycle and gearbox efficiencies disagree");
        }
        drv_put(input,"efficiency",drv_get(duty,"gearEfficiency"));
    }
    if !drv_ready(report) {return report;}
    if m_eq(j_string(input,"mesh"),"compound_planetary") {
        drv_copy_setting(input,cycle,"outputPeakNm");
    }else {
        let a=drv_int(report,input,"pinionTeeth",3,10000);let b=drv_int(report,input,"mateTeeth",3,10000);
        let eff=drv_eff(report,input,"efficiency");let ratio=drv_pos(report,input,"ratio");
        if !drv_ready(report) {return report;}
        if f64_gt(cad_f64_abs(f64_sub(cad_f64_frac(b,a),ratio)),cad_f64_pow10(-8)) {
            return drv_invalid(report,"ratio","Tooth counts disagree with the drive ratio");
        }
        drv_put(input,"pinionTorqueNm",f64_div(drv_get(cycle,"outputPeakNm"),f64_mul(ratio,eff)));
    }
    let r=cad_gear_analysis(input);cg_j_text(r,"loadBasis","Requested drive peak, independent speed and torque maxima");
    return r;
}

// One open stress record per commanded block. Use an externally derived
// signed stress influence coefficient, never torque in place of stress.
fn drv_fatigue_from_drive(input,duty,cycle) {
    let report=drv_report("fatigue","Stress from requested output torque");
    if j_get(input,"stressMPa") {return drv_invalid(report,"stressMPa","Choose measured stresses or a torque influence coefficient");}
    if !j_get(cycle,"demand") {return drv_unknown(report,"drive_cycle","Missing drive demand");}
    let gain=drv_num(report,input,"stressMPaPerOutputNm");let offset=drv_num(report,input,"biasMPa");
    let steps=drv_schedule(report,duty);
    if !drv_ready(report) {return report;}
    let p=drv_first(steps);let values=j_array();
    while p {
        j_add(values,0,drv_json(f64_add(offset,f64_mul(gain,drv_get(p,"outputNm")))));
        p=drv_next(p);
    }
    if cg_j_count(values)<2 {return drv_unknown(report,"drive_cycle","At least two stresses required");}
    j_add(input,"stressMPa",values);
    let r=cad_fatigue(input);cg_j_text(r,"loadBasis","One demand record per fatigue block");
    if !j_value(j_get(cycle,"tracked")) {drv_unknown(r,"drive_cycle","Requested load history has not been demonstrated");}
    return r;
}

// For a one-drive bench or a drive on a fixed background load, replay
// the signed DC input (not RMS phase current) through the chosen tap.
fn drv_power_from_drive(spec,cycle,capture) {
    let report=drv_report("power_integrity","DC path fed by drive cycle");
    if j_get(spec,"steps") {return drv_invalid(report,"steps","Supply steps or driveTap");}
    if !j_value(j_get(cycle,"completed")) || !capture || !load64(capture) {
        return drv_unknown(report,"driveTap","A complete drive trace is required");
    }
    let result=drv_power_run(spec,load64(capture),j_integer(cycle,"substeps"));
    if !j_value(j_get(cycle,"tracked")) {drv_unknown(result,"driveTap","Torque shortfall in drive trace");}
    return result;
}
