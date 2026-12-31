// Optional adapter for a v4 assembly mesh. Body identifiers and poses come
// from the same inspection pipeline as bearingFit. No UI or file I/O.
import "motor.flex";
import "motor-section.flex";
import "axial-face.flex";

fn drv_occurrence(out,data,bodies,id) {
    if !m_len(id) {drv_missing(out,"occurrence");return 0;}
    let p=drv_first(j_get(data,"instances"));let item=0;
    while p {
        if m_eq(j_string(p,"id"),id) || m_eq(j_string(p,"name"),id) {
            if item {drv_invalid(out,id,"Ambiguous occurrence");return 0;}
            item=p;
        }
        p=drv_next(p);
    }
    let i=0;
    if item && !j_value(j_get(item,"suppressed")) {
        while i<cg_count(bodies) {
            let b=cg_at(bodies,i);
            if m_eq(load64(b),j_string(item,"id")) {return b;}
            i=i+1;
        }
    }
    drv_unknown(out,id,"Missing assembly occurrence or mesh");return 0;
}
fn drv_origin(out,row,center) {
    let point=drv_first(drv_items(out,row,"originMm",3,3));let i=0;
    while point {
        let value=drv_check_num(out,point,"originMm");
        if f64_gt(cad_f64_abs(value),drv_i(1000000)) {drv_invalid(out,"originMm","Excessive coordinate");}
        store64(center+i*8,f64_to_i64_round(drv_scale(value,1000000)));i=i+1;point=drv_next(point);
    }
    let k=cad_axial_coord(row);
    if k<0 {drv_invalid(out,"axis","Choose x, y or z");}
    return k;
}
fn drv_radial_limits(body,center,k) {
    let p=load64(body+16);let end=p+load64(body+24);let hi=0;let lo=f64_inf(0);
    while p<end {
        let i=0;
        while i<72 {
            let a=(k+8)%24;let b=(k+16)%24;
            let x=drv_i(load64(p+i+a)-load64(center+a));
            let y=drv_i(load64(p+i+b)-load64(center+b));
            let square=f64_add(drv_sq(x),drv_sq(y));
            lo=cad_f64_min(lo,square);hi=cad_f64_max(hi,square);i=i+24;
        }
        p=p+144;
    }
    let limits=m_take(16);
    store64(limits,drv_ratio(f64_sqrt(lo),1000000));store64(limits+8,drv_ratio(f64_sqrt(hi),1000000));
    return limits;
}
fn drv_measured(out,dest,key,x) {
    if j_get(dest,key) {
        let supplied=drv_get(dest,key);
        if !f64_is_finite(supplied) || f64_gt(cad_f64_abs(f64_sub(supplied,x)),cad_f64_pow10(-3)) {
            drv_invalid(out,key,"Explicit dimension disagrees with the CAD envelope by more than 1 micrometre");
        }
    }
    drv_put(out,key,x);drv_put(dest,key,x);return 0;
}
fn drv_envelope(out,data,bodies,geom,w,em) {
    let center=drv_zeros(24);let k=drv_origin(out,geom,center);
    let st=drv_occurrence(out,data,bodies,j_string(geom,"stator"));
    let pm=drv_occurrence(out,data,bodies,j_string(geom,"magnets"));
    let bell=drv_occurrence(out,data,bodies,j_string(geom,"rotor"));
    if !drv_ready(out) {return 0;}
    if st==pm || pm==bell || st==bell {return drv_invalid(out,"geometry","Select three distinct occurrences");}
    let stack=drv_radial_limits(st,center,k);let ring=drv_radial_limits(pm,center,k);
    let can=drv_radial_limits(bell,center,k);
    let top=load64(st+88+k);if top>load64(pm+88+k) {top=load64(pm+88+k);}
    let bottom=load64(st+64+k);if bottom<load64(pm+64+k) {bottom=load64(pm+64+k);}
    let common=top-bottom;
    let height=load64(st+88+k)-load64(st+64+k);
    if common<=0 || f64_le(load64(ring),load64(stack+8)) || f64_le(load64(can+8),load64(ring+8)) {
        return drv_fail(out,"geometry","Expected overlapping axial spans and positive radial clearance for an outer rotor");
    }
    drv_measured(out,em,"statorBoreRadiusMm",load64(stack));
    drv_measured(out,em,"tipRadiusMm",load64(stack+8));
    drv_measured(out,em,"magnetInnerRadiusMm",load64(ring));
    drv_measured(out,em,"magnetOuterRadiusMm",load64(ring+8));
    drv_measured(out,em,"rotorRadiusMm",load64(can+8));
    drv_measured(out,em,"stackLengthMm",cad_f64_frac(height,1000000));
    drv_measured(out,em,"activeLengthMm",cad_f64_frac(common,1000000));
    if w {drv_link_setting(out,w,em,"stackLengthMm");}
    drv_put(out,"radialEnvelopeGapMm",f64_sub(load64(ring),load64(stack+8)));
    if j_get(geom,"section") && j_kind(j_get(geom,"section"))!=5 {
        return drv_invalid(out,"section","Enable the stator section with a boolean");
    }
    if j_value(j_get(geom,"section")) {
        let cut=drv_zeros(40);let z=bottom+common/2;
        let mark=m_mark();
        let ok=drv_section_measure(st,center,k,z,load64(stack),load64(stack+8),cut);
        m_reset(mark);
        if !ok {return drv_unknown(out,"section","Could not resolve regularly spaced open slots in the active midplane");}
        let slots=load64(cut);
        if (j_get(em,"slots") && j_integer(em,"slots")!=slots) || (w && j_get(w,"slots") && j_integer(w,"slots")!=slots) {
            return drv_invalid(out,"slots","Declared count disagrees with stator section");
        }
        cg_j_int(out,"slots",slots);cg_j_int(em,"slots",slots);if w {cg_j_int(w,"slots",slots);}
        drv_put(out,"sectionPositionMm",cad_f64_frac(z,1000000));
        drv_put(out,"sectionAreaMm2",load64(cut+24));drv_put(out,"slotProbeRadiusMm",load64(cut+32));
        drv_measured(out,em,"slotRootRadiusMm",load64(cut+8));
        if j_get(em,"slotFraction") && !f64_le(cad_f64_abs(f64_sub(drv_get(em,"slotFraction"),load64(cut+16))),cad_f64_pow10(-3)) {
            return drv_invalid(out,"slotFraction","Declared opening disagrees with stator section");
        }
        drv_put(out,"slotFraction",load64(cut+16));drv_put(em,"slotFraction",load64(cut+16));
        if j_get(geom,"windings") {
            let packs=drv_occurrence(out,data,bodies,j_string(geom,"windings"));
            if !packs {return 0;}
            if packs==st || packs==pm || packs==bell {return drv_invalid(out,"windings","Expected a distinct winding envelope");}
            let area=drv_zeros(8);mark=m_mark();
            let count=drv_section_cut(packs,center,k,z,drv_zeros(8192*32),area);
            m_reset(mark);
            let per=drv_ratio(cad_f64_abs(load64(area)),slots);
            if !count || !f64_gt(per,0) {return drv_unknown(out,"windings","Winding envelope has no measurable midplane area");}
            drv_put(out,"windingEnvelopePerSlotMm2",per);
            if w {
                if j_get(w,"usableSlotMm2") {drv_limit(out,"usableSlotMm2",drv_get(w,"usableSlotMm2"),per);}
                else {drv_put(w,"usableSlotMm2",per);}
            }
        }
    }else if j_get(geom,"windings") {return drv_invalid(out,"windings","Winding area needs section enabled");}
    return 1;
}

// The datum must lie in the gap. Both sides are sampled on the same rays.
// Missing rays do not disappear into a smaller average. Require every hit.
fn drv_gap_probe(out,data,bodies,term,probes) {
    let probe=drv_obj(out,term,"probe");if !probe {return 0;}
    if j_get(term,"nominalMm") {return drv_invalid(out,"probe","Specify measured or literal nominalMm, not both");}
    let center=drv_zeros(24);let k=drv_origin(out,probe,center);
    let a=drv_occurrence(out,data,bodies,j_string(probe,"negative"));
    let b=drv_occurrence(out,data,bodies,j_string(probe,"positive"));
    let r=drv_nn(out,probe,"radiusMm");let start=drv_opt(out,probe,"startDeg",0);
    let n=drv_int(out,probe,"samples",1,360);
    if !drv_ready(out) {return 0;}
    if a==b || f64_gt(r,drv_i(1000000)) || f64_gt(cad_f64_abs(start),drv_i(360)) {
        return drv_invalid(out,"probe","Check opposing faces, origin, radius and angular offset");
    }
    let rows=j_object();j_add(probes,0,rows);
    drv_copy_setting(rows,probe,"negative");drv_copy_setting(rows,probe,"positive");
    let i=0;let low=0;let high=0;let hits=0;
    while i<n {
        let angle=f64_add(drv_rad(start),f64_mul(drv_tau(),cad_f64_frac(i,n)));
        let radius=drv_scale(r,1000000);
        let x=load64(center+(k+8)%24)+f64_to_i64_round(f64_mul(radius,f64_cos(angle)));
        let y=load64(center+(k+16)%24)+f64_to_i64_round(f64_mul(radius,f64_sin(angle)));
        let ha=cad_fit_face(a,center,k,-1,x,y);let hb=cad_fit_face(b,center,k,1,x,y);
        if ha>=0 && hb>=0 {
            let gap=ha+hb;
            if !hits || gap<low {low=gap;}
            if !hits || gap>high {high=gap;}
            hits=hits+1;
        }
        i=i+1;
    }
    cg_j_int(rows,"samples",n);cg_j_int(rows,"hits",hits);
    if hits!=n {return drv_unknown(out,"probe","Missing flat faces in the sampled gap");}
    j_add(rows,"minMm",cg_json_number(low));j_add(rows,"maxMm",cg_json_number(high));
    j_add(term,"nominalMm",cg_json_number(low));
    if high>low && j_get(term,"plusMm") {
        let plus=drv_nn(out,term,"plusMm");
        drv_put(term,"plusMm",f64_add(plus,cad_f64_frac(high-low,1000000)));
    }
    return 1;
}
fn drv_get_study(report,spec,key) {
    let study=j_get(spec,key);if !study {study=j_object();j_add(spec,key,study);}
    if j_kind(study)!=4 {drv_invalid(report,key,"Expected a study object");return 0;}
    return study;
}
fn drv_bound_result(data,bodies,kind,input) {
    if !drv_projection_needed(input,kind) {return cad_drive_analyze(kind,input);}
    let report=drv_report("geometry","World mesh radial extrema and sampled opposing planar faces");
    let spec=cg_json_copy(input);
    let w=0;let em=spec;let stack=spec;
    if m_eq(kind,"motor") {
        em=drv_get_study(report,spec,"electromagnetics");w=drv_get_study(report,spec,"winding");
        stack=drv_get_study(report,spec,"tolerance_stack");
    }
    if !bodies || !j_get(data,"instances") {drv_unknown(report,"assembly","An evaluated assembly mesh is required");}
    let geometry=j_get(spec,"geometry");
    if geometry && drv_ready(report) {
        if j_kind(geometry)!=4 || (!m_eq(kind,"motor") && !m_eq(kind,"electromagnetics")) {
            drv_invalid(report,"geometry","Select a motor or electromagnetics geometry object");
        }else {drv_envelope(report,data,bodies,geometry,w,em);}
    }
    let probes=j_array();let term=drv_first(j_get(stack,"terms"));let count=0;
    while term && drv_ready(report) {
        if j_get(term,"probe") {
            count=count+1;
            if count>16 {drv_invalid(report,"terms","At most sixteen mesh probes");}
            else {drv_gap_probe(report,data,bodies,term,probes);}
        }
        term=drv_next(term);
    }
    if count {j_add(report,"probes",probes);}
    let out=0;
    if !drv_ready(report) && m_eq(kind,"motor") && j_value(j_get(report,"ok")) {
        // Preserve independent estimates, such as a supplied torque trace,
        // even if the source project has no usable motor mesh.
        let partial=cg_json_copy(input);
        if geometry {
            cg_j_set(partial,"winding",j_object());cg_j_set(partial,"electromagnetics",j_object());
        }
        if drv_projection_needed(j_get(input,"tolerance_stack"),"tolerance_stack") {
            cg_j_set(partial,"tolerance_stack",j_object());
        }
        out=drv_motor_run(partial);
    }else if !drv_ready(report) {
        // Never feed an unbound probe or partially measured envelope to a
        // solver. Keep the requested type and the exact geometry evidence.
        out=drv_report(kind,"CAD binding incomplete");
        drv_copy_setting(out,spec,"name");drv_copy_setting(out,spec,"basis");
    }else if m_eq(kind,"motor") {out=drv_motor_cases(spec);}
    else {out=drv_study(kind,spec);}
    if !drv_ready(report) || geometry || count {drv_add_report(out,report);}
    return out;
}

// Resolve by explicit saved rule ID. Hosts validate and evaluate the
// selected checks with their existing assembly path and fit implementations.
fn drv_mounts_plan(project,bodies,input,queue) {
    let report=drv_report("assembly","Saved insertion paths and bearing fits, independent of service loads");
    j_add(report,"checks",j_array());
    let keys=drv_items(report,input,"mechanicalChecks",1,48);
    if !keys {return report;}
    let checks=j_get(j_get(j_get(project,"mechanical"),"rules"),"checks");
    if !bodies || !checks {return drv_unknown(report,"mechanicalChecks","Assembly mesh or saved rules unavailable");}
    let id=drv_first(keys);let seen=j_object();
    while id {
        if j_kind(id)!=2 || !m_len(j_value(id)) || j_get(seen,j_value(id)) {
            return drv_invalid(report,"mechanicalChecks","Expected distinct saved check IDs");
        }
        let name=j_value(id);j_add(seen,name,j_number(1));
        let rule=drv_first(checks);let found=0;
        while rule {
            if m_eq(j_string(rule,"id"),name) {
                if found {return drv_invalid(report,name,"Ambiguous saved check");}
                found=rule;
            }
            rule=drv_next(rule);
        }
        if !found {drv_unknown(report,name,"Saved check unavailable");}
        else {
            let kind=j_string(found,"type");
            if !m_eq(kind,"bearingFit") && !m_eq(kind,"assemblyPath") {
                return drv_invalid(report,name,"Select an assemblyPath or bearingFit rule");
            }
            cg_push(queue,found);
        }
        id=drv_next(id);
    }
    return report;
}
fn drv_mounts_record(report,rule,detail,issues,problem,passed) {
    let id=j_string(rule,"id");
    cg_j_text(detail,"id",id);cg_j_text(detail,"type",j_string(rule,"type"));
    let state="passed";
    if problem {
        state="invalid";drv_invalid(report,id,problem);
    }else if !passed || drv_first(issues) {
        let issue=drv_first(issues);
        if !issue || m_eq(j_string(issue,"code"),"assembly_unverified") {
            state="unverified";drv_unknown(report,id,"No conclusive assembly path");
        }else {state="failed";drv_fail(report,id,j_string(issue,"message"));}
    }
    cg_j_text(detail,"status",state);j_add(detail,"issues",issues);j_add(j_get(report,"checks"),0,detail);
    return 0;
}
fn cad_drive_bodies(data,bodies,kind,input) {
    let out=drv_bound_result(data,bodies,kind,input);
    if j_get(input,"mechanicalChecks") {
        drv_unknown(out,"mechanicalChecks","Use cad_drive_project to resolve saved mechanical checks");
    }
    return out;
}
