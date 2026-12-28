// Native mechanical joint couplings: gear ratios and closed-loop 4-bar linkages.
// Solved automatically on drive_mate, servo drag, Value Editor edits, animations,
// and MRC sweeps so a single actuator drives coupled mechanisms in real time.

// Read the planar linkage once. The kinematic editor and the continuous
// path check both use the same circle intersection and assembly branch.
global CM_FB_A=0;
global CM_FB_B=16;
global CM_FB_INPUT=32;
global CM_FB_LINK=40;
global CM_FB_OUTPUT=48;
global CM_FB_IN_ZERO=56;
global CM_FB_OUT_ZERO=64;
global CM_FB_LINK_ZERO=72;
global CM_FB_BRANCH=80;
global CM_FB_RELATIVE=88;

fn cm_couplings_f64_from_nm(nm) {
    return f64_div(f64_from_i64(nm),f64_from_i64(1000000));
}

fn cm_couplings_nm_from_f64(val) {
    return f64_to_i64_round(f64_mul(val,f64_from_i64(1000000)));
}

fn cm_couplings_json_f64(node,def_val) {
    if !node {return def_val;}
    let nm=cg_number(node);
    if cg_error {cg_error=0;return def_val;}
    return cm_couplings_f64_from_nm(nm);
}

// A gear coefficient is dimensionless. Decoding it as a CAD length would
// reject derived ratios with more than six decimal places, silently replacing
// them with 1. Convert to fixed-point only after evaluating the driven angle.
fn cm_couplings_gear_value(node,def_val) {
    if !node {return def_val;}
    let value=psc_number(node);
    if !f64_is_finite(value) || f64_gt(f64_magnitude(value),f64_from_i64(5000)) {
        return cg_fail("Gear ratio and offset must be finite numbers within +/-5000");
    }
    return value;
}

fn cm_couplings_wrap180_f64(deg) {
    let f180=f64_from_i64(180);
    let f360=f64_from_i64(360);
    let n180=f64_from_i64(-180);
    let k=0;
    while k<8 && f64_lt(f180,deg) {deg=f64_sub(deg,f360);k=k+1;}
    k=0;
    while k<8 && !f64_lt(n180,deg) {deg=f64_add(deg,f360);k=k+1;}
    return deg;
}

fn cm_couplings_get_deg_nm(data,mate_id) {
    let servo=pc_mate_servo(data,mate_id);
    if !servo || !j_get(servo,"homeDeg") {return 0;}
    let v=cg_number(j_get(servo,"homeDeg"));
    if cg_error {cg_error=0;return 0;}
    return v;
}

fn cm_couplings_exceeds_limits(data,mate_id,val_nm) {
    let mate=pc_find(j_get(data,"mates"),mate_id);
    if !mate {return 0;}
    let lim=j_get(mate,"limits");
    if lim && j_kind(lim)==3 {
        let p0=pc_first(lim);
        let p1=0;if p0 {p1=load64(p0+24);}
        if p0 && p1 {
            let lo=cg_number(p0);let hi=cg_number(p1);
            if !cg_error {
                if hi<lo {let tmp=lo;lo=hi;hi=tmp;}
                if val_nm<lo-50000 || val_nm>hi+50000 {return 1;}
            }else {cg_error=0;}
        }
    }
    return 0;
}

fn cm_couplings_set_deg_nm(data,mate_id,val_nm) {
    let mate=pc_find(j_get(data,"mates"),mate_id);
    if !mate {return 0;}
    let lim=j_get(mate,"limits");
    if lim && j_kind(lim)==3 {
        let p0=pc_first(lim);
        let p1=0;if p0 {p1=load64(p0+24);}
        if p0 && p1 {
            let lo=cg_number(p0);let hi=cg_number(p1);
            if !cg_error {
                if hi<lo {let tmp=lo;lo=hi;hi=tmp;}
                if val_nm<lo {val_nm=lo;}
                if val_nm>hi {val_nm=hi;}
            }else {cg_error=0;}
        }
    }
    let servo=pc_mate_servo(data,mate_id);
    if !servo {
        let drivers=j_get(data,"actuators");
        if !drivers {drivers=j_array();j_add(data,"actuators",drivers);}
        servo=j_object();
        cg_j_text(servo,"id",m_cat("servo-",m_int(pc_free_index(drivers,"servo-"))));
        cg_j_text(servo,"type","servo");
        cg_j_text(servo,"mateId",mate_id);
        j_add(servo,"exclude_from_bom",j_new(5,1));
        j_add(drivers,0,servo);
    }
    cg_j_set(servo,"homeDeg",cg_json_number(val_nm));
    let rng=j_get(servo,"commandRange");
    if !rng {rng=j_object();j_add(servo,"commandRange",rng);}
    let rlo=-180000000;let rhi=180000000;
    if j_get(rng,"minDeg") {rlo=cg_number(j_get(rng,"minDeg"));if cg_error {cg_error=0;rlo=-180000000;}}
    if j_get(rng,"maxDeg") {rhi=cg_number(j_get(rng,"maxDeg"));if cg_error {cg_error=0;rhi=180000000;}}
    if val_nm<rlo {rlo=val_nm;}
    if val_nm>rhi {rhi=val_nm;}
    cg_j_set(rng,"minDeg",cg_json_number(rlo));
    cg_j_set(rng,"maxDeg",cg_json_number(rhi));
    return 1;
}

fn cm_couplings_read_vec2(arr,out_ax,out_ay) {
    if !arr || j_kind(arr)!=3 {return 0;}
    let p0=pc_first(arr);let p1=0;if p0 {p1=load64(p0+24);}
    if !p0 || !p1 {return 0;}
    store64(out_ax,cm_couplings_json_f64(p0,f64_from_i64(0)));
    store64(out_ay,cm_couplings_json_f64(p1,f64_from_i64(0)));
    return 1;
}

fn cm_couplings_in_group(group,mate_id) {
    if !group || !mate_id || !m_len(mate_id) {return 0;}
    let n=cg_count(group);let i=0;
    while i<n {
        if m_eq(cg_at(group,i),mate_id) {return 1;}
        i=i+1;
    }
    return 0;
}

fn cm_couplings_group_add(group,mate_id) {
    if !group || !mate_id || !m_len(mate_id) {return 0;}
    if cm_couplings_in_group(group,mate_id) {return 0;}
    cg_push(group,mate_id);
    return 1;
}

fn cm_couplings_group(data,seed_mate_id) {
    let group=cg_array();
    if !seed_mate_id || !m_len(seed_mate_id) {return group;}
    cg_push(group,seed_mate_id);
    let coups=0;if data {coups=j_get(data,"couplings");}
    if !coups || !pc_first(coups) {return group;}
    let changed=1;
    while changed {
        changed=0;
        let cp=pc_first(coups);
        while cp {
            let ctype=j_string(cp,"type");
            if m_eq(ctype,"gear") {
                let mid=j_string(cp,"masterMateId");
                let sid=j_string(cp,"slaveMateId");
                if cm_couplings_in_group(group,mid) || cm_couplings_in_group(group,sid) {
                    if cm_couplings_group_add(group,mid) {changed=1;}
                    if cm_couplings_group_add(group,sid) {changed=1;}
                }
            }else if m_eq(ctype,"four_bar") {
                let in_id=j_string(cp,"inputMateId");
                let coup_id=j_string(cp,"couplerMateId");
                let out_id=j_string(cp,"outputMateId");
                if cm_couplings_in_group(group,in_id) || cm_couplings_in_group(group,coup_id) || cm_couplings_in_group(group,out_id) {
                    if cm_couplings_group_add(group,in_id) {changed=1;}
                    if cm_couplings_group_add(group,coup_id) {changed=1;}
                    if cm_couplings_group_add(group,out_id) {changed=1;}
                }
            }
            cp=load64(cp+24);
        }
    }
    return group;
}

fn cm_couplings_cp_in_group(cp,group) {
    if !group {return 1;}
    let ctype=j_string(cp,"type");
    if m_eq(ctype,"gear") {
        if cm_couplings_in_group(group,j_string(cp,"masterMateId")) || cm_couplings_in_group(group,j_string(cp,"slaveMateId")) {return 1;}
    }else if m_eq(ctype,"four_bar") {
        if cm_couplings_in_group(group,j_string(cp,"inputMateId")) || cm_couplings_in_group(group,j_string(cp,"couplerMateId")) || cm_couplings_in_group(group,j_string(cp,"outputMateId")) {return 1;}
    }
    return 0;
}

fn cm_four_bar(cp) {
    let g=m_take(96);
    if !cm_couplings_read_vec2(j_get(cp,"groundA"),g+CM_FB_A,g+CM_FB_A+8)
        || !cm_couplings_read_vec2(j_get(cp,"groundB"),g+CM_FB_B,g+CM_FB_B+8) {return 0;}
    store64(g+CM_FB_INPUT,cm_couplings_json_f64(j_get(cp,"rInput"),0));
    store64(g+CM_FB_LINK,cm_couplings_json_f64(j_get(cp,"rCoupler"),0));
    store64(g+CM_FB_OUTPUT,cm_couplings_json_f64(j_get(cp,"rOutput"),0));
    if !f64_gt(load64(g+CM_FB_INPUT),0) || !f64_gt(load64(g+CM_FB_LINK),0) || !f64_gt(load64(g+CM_FB_OUTPUT),0) {return 0;}
    store64(g+CM_FB_IN_ZERO,cm_couplings_json_f64(j_get(cp,"inputZeroDeg"),0));
    store64(g+CM_FB_OUT_ZERO,cm_couplings_json_f64(j_get(cp,"outputZeroDeg"),0));
    store64(g+CM_FB_LINK_ZERO,cm_couplings_json_f64(j_get(cp,"couplerZeroDeg"),0));
    let branch=1;if j_get(cp,"branch") && j_integer(cp,"branch")<0 {branch=-1;}
    store64(g+CM_FB_BRANCH,f64_from_i64(branch));
    let relative=j_get(cp,"couplerRelativeToInput");
    store64(g+CM_FB_RELATIVE,!relative || j_value(relative));
    return g;
}

// Given one shaft angle, return the opposite shaft and tie joint angles in
// microdegrees, then P and Q (the two moving pin centres) in millimetres.
// Reversing the mechanism exchanges the two arms and the intersection sign.
fn cm_four_bar_pose(g,command,reverse,out) {
    let a=g+CM_FB_A;let b=g+CM_FB_B;let ri=load64(g+CM_FB_INPUT);let ro=load64(g+CM_FB_OUTPUT);
    let zero=load64(g+CM_FB_IN_ZERO);let target=load64(g+CM_FB_OUT_ZERO);
    let rc=load64(g+CM_FB_LINK);let branch=load64(g+CM_FB_BRANCH);
    let p=out+16;let q=out+32;
    if reverse {
        a=g+CM_FB_B;b=g+CM_FB_A;ri=load64(g+CM_FB_OUTPUT);ro=load64(g+CM_FB_INPUT);
        zero=load64(g+CM_FB_OUT_ZERO);target=load64(g+CM_FB_IN_ZERO);
        branch=cad_f64_neg(branch);p=out+32;q=out+16;
    }
    let deg=cm_couplings_f64_from_nm(command);
    let rad=f64_mul(f64_add(zero,deg),f64_div(cad_f64_pi(),f64_from_i64(180)));
    let px=f64_add(load64(a),f64_mul(ri,f64_cos(rad)));
    let py=f64_add(load64(a+8),f64_mul(ri,f64_sin(rad)));
    let dx=f64_sub(load64(b),px);let dy=f64_sub(load64(b+8),py);
    let d2=f64_add(f64_mul(dx,dx),f64_mul(dy,dy));let d=f64_sqrt(d2);
    if !f64_gt(d,cad_f64_frac(1,1000000)) {return 0;}
    let along=f64_div(f64_add(f64_sub(f64_mul(rc,rc),f64_mul(ro,ro)),d2),f64_mul(cad_f64_two(),d));
    let disc=f64_sub(f64_mul(rc,rc),f64_mul(along,along));
    if f64_lt(disc,cad_f64_frac(-1,100)) {return 0;}
    let h=f64_mul(branch,f64_sqrt(cad_f64_max(0,disc)));
    let mx=f64_add(px,f64_div(f64_mul(along,dx),d));
    let my=f64_add(py,f64_div(f64_mul(along,dy),d));
    let qx=f64_sub(mx,f64_div(f64_mul(dy,h),d));
    let qy=f64_add(my,f64_div(f64_mul(dx,h),d));
    store64(p,px);store64(p+8,py);store64(q,qx);store64(q+8,qy);
    let to_deg=f64_div(f64_from_i64(180),cad_f64_pi());
    let beta=f64_mul(f64_atan2(f64_sub(qy,load64(b+8)),f64_sub(qx,load64(b))),to_deg);
    let angle=cm_couplings_wrap180_f64(f64_sub(beta,target));
    let yaw=f64_atan2(f64_sub(load64(out+40),load64(out+24)),f64_sub(load64(out+32),load64(out+16)));
    let link=f64_sub(f64_mul(yaw,to_deg),load64(g+CM_FB_LINK_ZERO));
    if reverse {deg=angle;}
    if load64(g+CM_FB_RELATIVE) {link=f64_sub(link,deg);}
    store64(out,cm_couplings_nm_from_f64(angle));
    store64(out+8,cm_couplings_nm_from_f64(cm_couplings_wrap180_f64(link)));
    return 1;
}

fn cm_couplings_solve_four_bar_one(data,cp,reverse) {
    let driver=j_string(cp,"inputMateId");let follower=j_string(cp,"outputMateId");
    let link=j_string(cp,"couplerMateId");
    if !m_len(driver) || !m_len(follower) {return 0;}
    if reverse {let swap=driver;driver=follower;follower=swap;}
    let g=cm_four_bar(cp);let out=m_take(48);
    if !g || !cm_four_bar_pose(g,cm_couplings_get_deg_nm(data,driver),reverse,out) {return 0;}
    if cm_couplings_exceeds_limits(data,follower,load64(out))
        || (m_len(link) && cm_couplings_exceeds_limits(data,link,load64(out+8))) {return 0;}
    cm_couplings_set_deg_nm(data,follower,load64(out));
    if m_len(link) {cm_couplings_set_deg_nm(data,link,load64(out+8));}
    return 1;
}

fn cm_couplings_solve_data(data,driven_mate_id) {
    if !data {return 1;}
    let coups=j_get(data,"couplings");
    if !coups || !pc_first(coups) {return 1;}
    let fzero=f64_from_i64(0);
    let fone=f64_from_i64(1);
    let eps=f64_div(fone,f64_from_i64(1000000));

    // Optional reverse pass when user directly drives a slave/output mate
    if driven_mate_id && m_len(driven_mate_id) {
        let target_id=driven_mate_id;
        let rpass=0;
        while rpass<2 && m_len(target_id) {
            let next_target="";
            let cp=pc_first(coups);
            while cp && !m_len(next_target) {
                let ctype=j_string(cp,"type");
                if m_eq(ctype,"gear") && m_eq(j_string(cp,"slaveMateId"),target_id) {
                    let ratio=cm_couplings_gear_value(j_get(cp,"ratio"),fone);
                    if cg_error {return 0;}
                    let ar=ratio;if f64_lt(ar,fzero) {ar=f64_sub(fzero,ar);}
                    if f64_lt(eps,ar) {
                        let off=cm_couplings_gear_value(j_get(cp,"offsetDeg"),fzero);
                        if cg_error {return 0;}
                        let sv=cm_couplings_f64_from_nm(cm_couplings_get_deg_nm(data,target_id));
                        let mv=f64_div(f64_sub(sv,off),ratio);
                        let mid=j_string(cp,"masterMateId");
                        let mv_nm=cm_couplings_nm_from_f64(mv);
                        if cm_couplings_exceeds_limits(data,mid,mv_nm) {return 0;}
                        cm_couplings_set_deg_nm(data,mid,mv_nm);
                        next_target=mid;
                    }
                }else if m_eq(ctype,"four_bar") && m_eq(j_string(cp,"outputMateId"),target_id) {
                    if !cm_couplings_solve_four_bar_one(data,cp,1) {return 0;}
                    next_target=j_string(cp,"inputMateId");
                }
                cp=load64(cp+24);
            }
            target_id=next_target;
            rpass=rpass+1;
        }
    }

    let group=0;
    if driven_mate_id && m_len(driven_mate_id) {
        group=cm_couplings_group(data,driven_mate_id);
    }

    // Forward pass (2 iterations for chained couplings)
    let pass=0;
    while pass<2 {
        let cp=pc_first(coups);
        while cp {
            if cm_couplings_cp_in_group(cp,group) {
                let ctype=j_string(cp,"type");
                if m_eq(ctype,"gear") {
                    let mid=j_string(cp,"masterMateId");
                    let sid=j_string(cp,"slaveMateId");
                    if m_len(mid) && m_len(sid) {
                        let ratio=cm_couplings_gear_value(j_get(cp,"ratio"),fone);
                        let off=cm_couplings_gear_value(j_get(cp,"offsetDeg"),fzero);
                        if cg_error {return 0;}
                        let mv=cm_couplings_f64_from_nm(cm_couplings_get_deg_nm(data,mid));
                        let sv=f64_add(f64_mul(ratio,mv),off);
                        let sv_nm=cm_couplings_nm_from_f64(sv);
                        if cm_couplings_exceeds_limits(data,sid,sv_nm) {return 0;}
                        cm_couplings_set_deg_nm(data,sid,sv_nm);
                    }
                }else if m_eq(ctype,"four_bar") {
                    if !cm_couplings_solve_four_bar_one(data,cp,0) {return 0;}
                }
            }
            cp=load64(cp+24);
        }
        pass=pass+1;
    }
    return 1;
}
