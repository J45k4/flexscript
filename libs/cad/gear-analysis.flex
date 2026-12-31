// Spur pair screening at the operating pitch point. The caller supplies
// the cutter-dependent module-based Lewis factors and a reference backlash
// interval, including tooth thickness variations and any profile shifts.
import "drive-common.flex";

fn drv_involute(c) {
    let s=f64_sqrt(f64_sub(cad_f64_one(),drv_sq(c)));
    return f64_sub(f64_div(s,c),f64_atan2(s,c));
}
fn drv_backlash(reference,ratio,center,c0,c,direction) {
    let inv=f64_sub(drv_involute(c),drv_involute(c0));
    return f64_add(f64_mul(reference,ratio),drv_scale(f64_mul(center,inv),2*direction));
}
fn drv_spur_pair(spec,stage) {
    let out=drv_report("gear_analysis","Spur mesh, involute backlash, Lewis root and Hertz line contact");
    let kind=drv_name(out,spec,"mesh");
    let a=drv_int(out,spec,"pinionTeeth",3,10000);let b=drv_int(out,spec,"mateTeeth",3,10000);
    let mod=drv_pos(out,spec,"moduleMm");let width=drv_pos(out,spec,"faceWidthMm");
    let angle=drv_pos(out,spec,"pressureAngleDeg");
    let low=drv_num(out,spec,"centerMinMm");let high=drv_num(out,spec,"centerMaxMm");
    let bl=drv_num(out,spec,"referenceBacklashMinMm");let bh=drv_num(out,spec,"referenceBacklashMaxMm");
    let tip1=drv_pos(out,spec,"pinionTipRadiusMm");let tip2=drv_pos(out,spec,"mateTipRadiusMm");
    if !drv_ready(out) {return out;}
    let direction=1;
    if m_eq(kind,"internal") {direction= -1;}
    else if !m_eq(kind,"external") {return drv_invalid(out,"mesh","Use internal or external");}
    if b+direction*a<=0 || f64_ge(angle,drv_i(89)) || f64_gt(low,high) || f64_gt(bl,bh) {
        return drv_invalid(out,"mesh","Check tooth counts, angle and dimensional intervals");
    }
    let cref=f64_cos(drv_rad(angle));let ref=drv_ratio(drv_scale(mod,b+direction*a),2);
    let base=f64_mul(cref,ref);let br1=drv_ratio(drv_scale(f64_mul(cref,mod),a),2);
    let br2=drv_ratio(drv_scale(f64_mul(cref,mod),b),2);
    if f64_le(low,base) || f64_le(tip1,br1) || f64_le(tip2,br2) {
        return drv_invalid(out,"baseCircle","Center distance or tooth tip outside the involute domain");
    }
    let root1=f64_sqrt(f64_sub(drv_sq(tip1),drv_sq(br1)));
    let root2=f64_sqrt(f64_sub(drv_sq(tip2),drv_sq(br2)));
    let checkRoll=j_get(spec,"pinionStartRoll") || j_get(spec,"mateStartRoll");
    let join1=0;let join2=0;let margin=0;
    if checkRoll {
        join1=f64_mul(drv_nn(out,spec,"pinionStartRoll"),br1);
        join2=f64_mul(drv_nn(out,spec,"mateStartRoll"),br2);
        if !drv_ready(out) {return out;}
    }
    let minGap=0;let maxGap=0;let minRatio=0;let end=0;
    while end<2 {
        let center=low;if end {center=high;}
        let c=f64_div(base,center);let ratio=f64_div(center,ref);
        let gl=drv_backlash(bl,ratio,center,cref,c,direction);
        let gh=drv_backlash(bh,ratio,center,cref,c,direction);
        let offset=f64_sqrt(f64_sub(drv_sq(center),drv_sq(base)));
        let path=f64_add(root1,drv_scale(f64_sub(root2,offset),direction));
        let contact=f64_div(path,f64_mul(cad_f64_pi(),f64_mul(mod,cref)));
        if checkRoll {
            let left=f64_sub(drv_scale(f64_sub(offset,root2),direction),join1);
            let right=drv_scale(f64_sub(f64_sub(offset,root1),join2),direction);
            if direction<0 {right=f64_sub(f64_sub(join2,offset),root1);}
            let m=cad_f64_min(left,right);if !end || f64_lt(m,margin) {margin=m;}
        }
        if !end || f64_lt(gl,minGap) {minGap=gl;}
        if !end || f64_gt(gh,maxGap) {maxGap=gh;}
        if !end || f64_lt(contact,minRatio) {minRatio=contact;}
        end=end+1;
    }
    drv_put(out,"minContactRatio",minRatio);drv_put(out,"minBacklashMm",minGap);drv_put(out,"maxBacklashMm",maxGap);
    drv_minimum(out,"contactRatio",minRatio,cad_f64_one());
    if checkRoll {drv_put(out,"activeLineMarginMm",margin);drv_minimum(out,"activeLineMarginMm",margin,0);}
    let floor=drv_nn(out,spec,"minBacklashMm");let ceiling=drv_pos(out,spec,"maxBacklashMm");
    if j_get(spec,"maxBacklashMm") && f64_gt(floor,ceiling) {return drv_invalid(out,"maxBacklashMm","Reversed backlash limits");}
    if j_get(spec,"minBacklashMm") {drv_minimum(out,"minBacklashMm",minGap,floor);}
    if j_get(spec,"maxBacklashMm") {drv_limit(out,"maxBacklashMm",maxGap,ceiling);}
    let torque=drv_nn(out,spec,"pinionTorqueNm");
    if !stage {
        let rpm=drv_nn(out,spec,"pinionRpm");let eff=drv_eff(out,spec,"efficiency");
        if j_get(spec,"pinionTorqueNm") && j_get(spec,"pinionRpm") && j_get(spec,"efficiency") {
            drv_put(out,"lossW",f64_mul(f64_mul(torque,drv_rads(rpm)),f64_sub(cad_f64_one(),eff)));
            drv_put(out,"efficiency",eff);
        }
    }
    let paths=drv_int(out,spec,"parallelPaths",1,1000);let share=drv_pos(out,spec,"loadSharingFactor");
    let y1=drv_pos(out,spec,"pinionLewis");let y2=drv_pos(out,spec,"mateLewis");
    let em=drv_pos(out,spec,"reducedModulusMPa");
    if !j_value(j_get(out,"ok")) || !paths || !j_get(spec,"pinionTorqueNm") || !j_get(spec,"loadSharingFactor") {return out;}
    if f64_lt(share,cad_f64_one()) || f64_gt(share,drv_i(paths)) {
        return drv_invalid(out,"loadSharingFactor","Must lie between one and the number of paths");
    }
    let normal=f64_div(f64_mul(drv_scale(torque,1000),share),drv_scale(br1,paths));
    let cos=f64_div(base,low);let ft=f64_mul(normal,cos);
    drv_put(out,"worstToothN",ft);drv_put(out,"normalN",normal);
    if y1 && y2 {
        let bend=f64_div(ft,f64_mul(f64_mul(width,mod),cad_f64_min(y1,y2)));
        drv_put(out,"rootMPa",bend);
        let root=drv_pos(out,spec,"maxRootMPa");
        if j_get(spec,"maxRootMPa") {drv_limit(out,"maxRootMPa",bend,root);}
    }
    let tangent=f64_div(f64_sqrt(f64_sub(cad_f64_one(),drv_sq(cos))),cos);
    let re=f64_div(f64_mul(f64_mul(br1,br2),tangent),base);
    let pressure=f64_sqrt(f64_div(f64_mul(normal,em),f64_mul(cad_f64_pi(),f64_mul(width,re))));
    if em {
        drv_put(out,"contactMPa",pressure);let surf=drv_pos(out,spec,"maxContactMPa");
        if j_get(spec,"maxContactMPa") {drv_limit(out,"maxContactMPa",pressure,surf);}
    }
    // Archard sliding wear requires measured material/lubrication inputs.
    let wear=drv_obj(out,spec,"wear");
    if wear {
        let k=drv_nn(out,wear,"coefficient");let distance=drv_nn(out,wear,"slidingM");
        let hardness=drv_pos(out,wear,"hardnessMPa");let cap=drv_pos(out,wear,"maxMm3");
        if f64_gt(hardness,0) && j_get(wear,"coefficient") && j_get(wear,"slidingM") {
            let volume=f64_div(drv_scale(f64_mul(f64_mul(k,normal),distance),1000),hardness);
            drv_put(out,"wearMm3",volume);
            if j_get(wear,"maxMm3") {drv_limit(out,"wear.maxMm3",volume,cap);}
        }
    }
    return out;
}

// Fixed annulus, compound planet, sun input and carrier output. The two
// meshes operate in the carrier frame. Plate and pin flexibility enter
// only through a supplied worst-path load factor.
fn drv_compound(spec) {
    let out=drv_report("gear_analysis","Compound planetary, fixed ring, sun input, carrier output");
    let one=drv_obj(out,spec,"sunStage");let two=drv_obj(out,spec,"ringStage");
    let n=drv_int(out,spec,"parallelPaths",1,1000);
    if !drv_ready(out) {return out;}
    let sun=drv_int(out,one,"pinionTeeth",3,10000);let large=drv_int(out,one,"mateTeeth",3,10000);
    let small=drv_int(out,two,"pinionTeeth",3,10000);let ring=drv_int(out,two,"mateTeeth",3,10000);
    let m1=drv_pos(out,one,"moduleMm");let m2=drv_pos(out,two,"moduleMm");
    if !drv_ready(out) {return out;}
    if ring<=small || !m_eq(j_string(one,"mesh"),"external") || !m_eq(j_string(two,"mesh"),"internal") {
        return drv_invalid(out,"mesh","Expected external sun and internal ring meshes");
    }
    let ratio=f64_add(cad_f64_one(),cad_f64_frac(ring*large,sun*small));
    drv_put(out,"ratio",ratio);
    let spin=f64_mul(f64_sub(cad_f64_one(),f64_div(cad_f64_one(),ratio)),cad_f64_frac(-sun,large));
    drv_put(out,"relativeSpinPerInput",spin);
    if j_get(spec,"ratio") && f64_gt(cad_f64_abs(f64_sub(ratio,drv_pos(out,spec,"ratio"))),cad_f64_pow10(-8)) {
        return drv_invalid(out,"ratio","Tooth counts disagree with the drive ratio");
    }
    if !f64_eq(drv_get(one,"centerMinMm"),drv_get(two,"centerMinMm")) ||
       !f64_eq(drv_get(one,"centerMaxMm"),drv_get(two,"centerMaxMm")) {
        return drv_invalid(out,"centerMinMm","Both planet meshes must use the same carrier pin centres");
    }
    // Phasing for equal spacing with identical keyed compound planets.
    let x=large;let y=small;
    while y {let z=x%y;x=y;y=z;}
    if (sun*small+ring*large)%(n*x) {drv_fail(out,"parallelPaths","Incompatible equal-spacing tooth phases");}
    let torque=0;let supplied=j_get(spec,"pinionTorqueNm");
    let eff=drv_eff(out,spec,"efficiency");
    if j_get(spec,"outputPeakNm") {
        if supplied {return drv_invalid(out,"outputPeakNm","Specify the output demand or the sun torque");}
        let input=f64_div(drv_nn(out,spec,"outputPeakNm"),ratio);
        drv_put(out,"idealSunTorqueNm",input);
        let sunForce=f64_div(drv_scale(input,2000),drv_scale(m1,sun*n));
        let planetForce=f64_div(drv_scale(input,2000*large),drv_scale(m2,sun*small*n));
        drv_put(out,"idealSunToothN",sunForce);drv_put(out,"idealRingToothN",planetForce);
        if eff {
            // Conservative forward input bound for either direction.
            torque=f64_div(input,eff);supplied=1;
        }
    }else {torque=drv_nn(out,spec,"pinionTorqueNm");}
    let rpm=drv_nn(out,spec,"pinionRpm");
    if supplied && eff && j_get(spec,"pinionRpm") {
        drv_put(out,"efficiency",eff);drv_put(out,"sunTorqueNm",torque);
        drv_put(out,"lossBoundW",f64_mul(f64_mul(torque,drv_rads(rpm)),f64_sub(cad_f64_one(),eff)));
    }
    let i=0;
    while i<2 {
        let row=one;let key="sunStage";let t=torque;
        if i {row=two;key="ringStage";t=f64_mul(torque,cad_f64_frac(large,sun));}
        row=cg_json_copy(row);
        if j_get(row,"pinionTorqueNm") || j_get(row,"parallelPaths") || j_get(row,"loadSharingFactor") {
            return drv_invalid(out,key,"Set torque and load sharing at gearbox level");
        }
        if supplied {drv_put(row,"pinionTorqueNm",t);}
        cg_j_int(row,"parallelPaths",n);drv_copy_setting(row,spec,"loadSharingFactor");
        let result=drv_spur_pair(row,1);cg_j_text(result,"kind",key);drv_add_report(out,result);
        i=i+1;
    }
    let a=j_get(out,"sunStage");let b=j_get(out,"ringStage");
    if j_get(a,"minContactRatio") && j_get(b,"minContactRatio") {
        drv_put(out,"minContactRatio",cad_f64_min(drv_get(a,"minContactRatio"),drv_get(b,"minContactRatio")));
        drv_put(out,"minBacklashMm",cad_f64_min(drv_get(a,"minBacklashMm"),drv_get(b,"minBacklashMm")));
    }
    return out;
}
fn cad_gear_analysis(spec) {
    if m_eq(j_string(spec,"mesh"),"compound_planetary") {return drv_compound(spec);}
    return drv_spur_pair(spec,0);
}
