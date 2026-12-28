// Nominal samples remain useful for the constraint solver and cable checks.
// Keep only the two anchors needed to check the rigid motion between them.
fn cm_sweep_context(trace,bodies,poses,data) {
    let base=m_take(40);
    store64(base,bodies);store64(base+8,poses);store64(base+16,data);
    store64(base+24,0);store64(base+32,0);
    return cg_v(trace,0,base);
}

// Reuse resolved connector links for grounded assemblies with fixed
// topology. A track editing a connector pose needs the full solver.
fn cm_sweep_cache(base) {
    if !load64(base+32) && load64(base+8) {
        cg_begin();
        let cache=cm_req_link_cache(load64(base+16),load64(base+8));
        if !cg_error {store64(base+24,cache);}
        store64(base+32,1);cg_begin();
    }
    return load64(base+24);
}

// Cached rows will be overwritten by the next pose. Each anchor keeps
// its own references to this sample's matrices until the path is checked.
fn cm_sweep_snapshot_poses(rows) {
    let copy=cg_array();let i=0;
    while i<cg_count(rows) {
        let row=cg_at(rows,i);let ref=m_take(32);m_copy(ref,row,32);
        if !cg_push(copy,ref) {return 0;}
        i=i+1;
    }
    return copy;
}

fn cm_sweep_free(anchor) {
    if anchor {
        cm_mrc_free_bodies(load64(anchor+24));
        m_free_state(load64(anchor+32));
    }
    return 0;
}

fn cm_sweep_frame(parent,data,mech,asm_id,plan,desc,at,anchor,previous,issues,collisions,totals,cache,driver,edited) {
    let problems=j_array();let hits=j_array();
    let base=load64(totals+16);let owned=cg_array();let bodies=0;let poses=0;
    let label=cm_path_label(desc,at,at,0);
    let trace=load64(totals);let stats=0;
    if trace {stats=cg_v(1000000000000,0,0);}
    if data {
        if !cache && load64(desc+16) && m_eq(j_string(data,"meshBudget"),"xl") {
            poses=cm_sweep_parked(data,load64(base+8),edited);
        }
        if !poses && !cg_error {poses=cm_req_poses(data,cache);}
        if poses && anchor && cache {poses=cm_sweep_snapshot_poses(poses);}
        if poses && !cg_error {bodies=cm_mrc_frame_bodies(load64(base),load64(base+8),poses,owned);}
    }
    if !bodies || cg_error {
        let msg=m_cat("Could not solve or mesh ",label);
        if cg_error {msg=m_cat(msg,m_cat(" - ",cg_error));}
        cm_mrc_add_issue(problems,"error","sweep_failed",msg,"","","");
        store64(plan+56,load64(plan+56)+1);
        bodies=0;
    }else {
        cm_geo_frame(plan,bodies,poses,label,problems,hits,0,stats);
        cm_mrc_sweep_cables(data,mech,asm_id,label,problems,hits,bodies,poses);
        cm_mrc_sweep_cable_reach(data,mech,asm_id,label,problems,poses);
        store64(totals+8,load64(totals+8)+1);
        if anchor && previous {
            cm_path_check(plan,load64(previous+16),load64(previous),data,load64(previous+8),poses,
                desc,load64(previous+40),at,problems,hits,0,driver);
        }
    }
    if trace {cm_motion_trace(trace,at,stats,hits,problems);}
    let keep=0;
    if anchor && bodies {
        keep=m_take(48);
        store64(keep,data);store64(keep+8,poses);store64(keep+16,bodies);
        store64(keep+24,owned);store64(keep+40,at);
    }
    let state=m_state();m_restore(parent);cg_begin();
    let row=pc_first(problems);
    while row {j_add(issues,0,j_parse(j_encode(row)));row=load64(row+24);}
    row=pc_first(hits);
    while row {j_add(collisions,0,j_parse(j_encode(row)));row=load64(row+24);}
    if keep {store64(keep+32,state);}
    else {cm_mrc_free_bodies(owned);m_free_state(state);}
    if !anchor {return previous;}
    cm_sweep_free(previous);
    return keep;
}

fn cm_sweep_add_time(times,value,anchor) {
    let n=cg_count(times);let i=n;
    while i>0 && load64(cg_at(times,i-1))>value {i=i-1;}
    if i>0 && load64(cg_at(times,i-1))==value {
        if anchor {store64(cg_at(times,i-1)+8,1);}
        return 1;
    }
    let row=cg_v(value,anchor,0);
    if !cg_push(times,row) {return 0;}
    let slots=load64(times+16);
    while n>i {store64(slots+n*8,load64(slots+(n-1)*8));n=n-1;}
    store64(slots+i*8,row);
    return 1;
}

fn cm_sweep_drives(frame,drives,fraction) {
    let i=0;
    while i<cg_count(drives) {
        let drive=cg_at(drives,i);
        let value=load64(drive+8)+cm_path_scalar(load64(drive+16)-load64(drive+8),fraction);
        if !cm_mrc_joint_sample(frame,load64(drive),value) {return 0;}
        i=i+1;
    }
    // A coupling must not silently overwrite an earlier simultaneous input.
    i=0;
    while i<cg_count(drives) {
        let drive=cg_at(drives,i);let id=load64(drive);
        let value=load64(drive+8)+cm_path_scalar(load64(drive+16)-load64(drive+8),fraction);
        let mate=pc_find(j_get(frame,"mates"),id);
        if m_eq(j_string(mate,"type"),"revolute") && cm_couplings_get_deg_nm(frame,id)!=value {
            return cg_fail("Cannot satisfy all commanded angles");
        }
        i=i+1;
    }
    return 1;
}

fn cm_sweep_mate(data,key) {
    let m=pc_first(j_get(data,"mates"));let mate=0;
    while m {
        if m_len(key) && (m_eq(j_string(m,"id"),key) || m_eq(j_string(m,"name"),key)) {
            if mate {return cg_fail(m_cat("Ambiguous mate ",key));}
            mate=m;
        }
        m=load64(m+24);
    }
    if !mate || j_value(j_get(mate,"locked")) || j_value(j_get(mate,"suppressed")) {
        return cg_fail(m_cat("Missing or unavailable mate ",key));
    }
    return mate;
}

// Playback can tolerate a temporarily unfinished track during editing.
// Verification must never turn a skipped or clamped track into a pass.
fn cm_sweep_validate_clip(data,clip,enforce) {
    if m_eq(j_string(clip,"mode"),"physics") {return "A physics simulation needs a kinematic path for MRC";}
    let duration=j_integer(clip,"durationMs");
    if duration<=0 || duration>2147483647 {return "Expected a positive clip duration in milliseconds";}
    let tracks=j_get(clip,"tracks");
    // An explicitly empty clip is an idle hold. A missing track list is
    // malformed, as is an individual track without any keys.
    if j_kind(tracks)!=3 {return "Expected a list of animation tracks";}
    let seen=j_object();let tr=pc_first(tracks);let vec=m_take(24);let lim=m_take(16);
    while tr {
        let name=j_string(tr,"mateId");let mate=cm_sweep_mate(data,name);if !mate {return cg_error;}
        let id=j_string(mate,"id");let keys=j_get(tr,"keyframes");let ease=j_string(tr,"easing");
        if j_get(seen,id) {return m_cat("Duplicate animation track for ",name);}
        j_add(seen,id,j_number(1));
        if j_get(tr,"easing") && !m_eq(ease,"linear") && !m_eq(ease,"smooth") {return m_cat("Unknown easing on ",name);}
        if j_kind(keys)!=3 || !pc_first(keys) {return m_cat("Missing keyframes for ",name);}
        let key=pc_first(keys);let last=-1;let channels=0;
        let limited=enforce && j_get(mate,"limits")!=0;
        if limited && !cm_motion_mate_limits(mate,lim) {return m_cat("Invalid limits on ",name);}
        let cp=pc_first(j_get(data,"couplings"));
        while cp {
            if m_eq(j_string(cp,"type"),"four_bar") && cm_mrc_coupling_uses_mate(cp,id)
                && (!m_eq(j_string(cp,"inputMateId"),id) || !cm_four_bar(cp)) {
                return m_cat("Cannot bound a closed four-bar trajectory for ",name);
            }
            cp=load64(cp+24);
        }
        let range=j_get(pc_mate_servo(data,id),"commandRange");
        while key {
            let t=j_integer(key,"t");
            if j_kind(j_get(key,"t"))!=1 || t<=last || t>duration {return m_cat("Invalid or unordered keyframe time on ",name);}
            last=t;
            let angle=j_get(key,"angle");let distance=j_get(key,"distanceMm");
            let pos=j_get(key,"position");let rot=j_get(key,"rotation");
            let mask=(angle!=0)+2*(distance!=0)+4*(pos!=0)+8*(rot!=0);
            if !mask || (channels && channels!=mask) || ((angle || distance) && mask>2) {
                return m_cat("Inconsistent keyframe channels for ",name);
            }
            channels=mask;
            if angle {
                let v=cg_number(angle);
                if cg_error || !m_eq(j_string(mate,"type"),"revolute") {return m_cat("Invalid rotating track for ",name);}
                if limited && (v<load64(lim) || v>load64(lim+8)) {return m_cat("Keyframe exceeds joint limits of ",name);}
                if enforce && range && (v<cg_number(j_get(range,"minDeg")) || v>cg_number(j_get(range,"maxDeg")) || cg_error) {
                    return m_cat("Keyframe exceeds command range of ",name);
                }
            }else if distance {
                let v=cg_number(distance);
                if cg_error || !cm_slide_accepts(mate,j_string(j_get(mate,"electricDrive"),"controlId"),v) {
                    return m_cat("Invalid slider position on ",name);
                }
            }else if j_get(mate,"electricDrive") || !pc_connector(data,j_get(mate,"a"))
                || (pos && !cm_motion_key_vector(pos,vec)) || (rot && !cm_motion_key_vector(rot,vec)) {
                return m_cat("Invalid connector pose for ",name);
            }
            key=load64(key+24);
        }
        tr=load64(tr+24);
    }
    return 0;
}

// Playback propagates couplings after applying tracks. Verification also
// checks that this propagation has not discarded an explicit command.
fn cm_sweep_eval_tracks(data,clip,at,enforce) {
    if !pc_first(j_get(data,"couplings")) {return cm_motion_eval_tracks(data,clip,at,enforce);}
    let angles=cg_array();let tr=pc_first(j_get(clip,"tracks"));
    while tr {
        if !cm_motion_track_eval_pose(data,tr,at,enforce) {return 0;}
        if j_get(pc_first(j_get(tr,"keyframes")),"angle") {
            let mate=cm_sweep_mate(data,j_string(tr,"mateId"));if !mate {return 0;}
            let id=j_string(mate,"id");
            if !cg_push(angles,cg_v(id,cm_couplings_get_deg_nm(data,id),0)) {return 0;}
        }
        tr=load64(tr+24);
    }
    if !cm_couplings_solve_data(data,"") {return 0;}
    let i=0;
    while i<cg_count(angles) {
        let row=cg_at(angles,i);
        if cg_abs(cm_couplings_get_deg_nm(data,load64(row))-load64(row+8))>1 {
            return cg_fail(m_cat("Coupling conflicts with the track on ",load64(row)));
        }
        i=i+1;
    }
    return 1;
}

fn cm_sweep_run(source,mech,asm_id,plan,desc,drives,samples,issues,hits,totals) {
    cg_begin();
    let clip=load64(desc+16);
    let times=cg_array();
    if !samples {samples=5;if clip {samples=8;}}
    if samples<2 || samples>4096 {
        return cm_path_unverified(plan,issues,"Expected 2 to 4096 sweep samples","","");
    }
    let duration=CM_PATH_ONE;let enforce=1;let edited=0;
    let base=load64(totals+16);let original=load64(base+16);
    let driver=0;
    if !clip && cg_count(drives)==1 {driver=load64(cg_at(drives,0));}
    if !clip && cg_count(drives)>1 {
        // A reverse-driven output is nonlinear in crank angle. Replacing
        // time with crank angle is only valid for a single command.
        let cp=pc_first(j_get(original,"couplings"));
        while cp {
            if m_eq(j_string(cp,"type"),"four_bar") {
                let i=0;
                while i<cg_count(drives) {
                    let id=load64(cg_at(drives,i));
                    if m_eq(id,j_string(cp,"outputMateId")) || m_eq(id,j_string(cp,"couplerMateId")) {
                        return cm_path_unverified(plan,issues,"Use crank inputs for simultaneous four-bar drives","","");
                    }
                    i=i+1;
                }
            }
            cp=load64(cp+24);
        }
    }
    if clip {
        if load64(totals) {enforce=load64(load64(totals)+24);}
        let problem=cm_sweep_validate_clip(original,clip,enforce);
        if problem {cg_begin();return cm_path_unverified(plan,issues,problem,"","");}
        duration=cm_motion_num_ms(clip,"durationMs");
    }
    let s=0;
    while s<samples {
        cm_sweep_add_time(times,s*duration/(samples-1),!s || s==samples-1);
        s=s+1;
    }
    if clip {
        let tr=pc_first(j_get(clip,"tracks"));
        while tr {
            let key=pc_first(j_get(tr,"keyframes"));
            if j_get(key,"position") || j_get(key,"rotation") {
                let mate=cm_sweep_mate(original,j_string(tr,"mateId"));
                if !edited {edited=j_object();}
                cg_j_int(edited,j_string(j_get(mate,"a"),"connectorId"),1);
            }
            while key {
                let t=cm_motion_num_ms(key,"t");
                if t>=0 && t<=duration {cm_sweep_add_time(times,t,1);}
                key=load64(key+24);
            }
            tr=load64(tr+24);
        }
    }
    if cg_error {return cm_path_unverified(plan,issues,"Cannot prepare sweep intervals","","");}
    let cache=0;let saved_groups=load64(plan+64);
    if edited {store64(plan+64,cm_geo_fixed_groups(plan,original,edited));}
    else {cache=cm_sweep_cache(base);}
    let previous=0;s=0;
    while s<cg_count(times) {
        let row=cg_at(times,s);let at=load64(row);
        let parent=m_state();m_fresh();cg_begin();
        let data=j_parse(source);
        if clip {
            if !cm_sweep_eval_tracks(data,clip,at,enforce) {data=0;}
        }else {
            if !cm_sweep_drives(data,drives,at) {data=0;}
            if cg_count(drives)==1 {
                let drive=cg_at(drives,0);
                at=load64(drive+8)+cm_path_scalar(load64(drive+16)-load64(drive+8),at);
            }else {at=at/100;}
        }
        previous=cm_sweep_frame(parent,data,mech,asm_id,plan,desc,at,load64(row+8),previous,issues,hits,totals,cache,driver,edited);
        s=s+1;
    }
    cm_sweep_free(previous);
    store64(plan+64,saved_groups);
    return 1;
}

fn cm_sweep_joints(data,source,mech,asm_id,plan,samples,issues,hits,totals) {
    let mate=pc_first(j_get(data,"mates"));let lim=m_take(16);
    while mate {
        let kind=j_string(mate,"type");let mid=j_string(mate,"id");
        let rot=m_eq(kind,"revolute");let slide=m_eq(kind,"prismatic");
        if (rot || slide) && !j_value(j_get(mate,"suppressed")) && !j_value(j_get(mate,"locked")) {
            let name=j_string(mate,"name");if !m_len(name) {name=mid;}
            let valid=cm_motion_mate_limits(mate,lim);
            if !valid && rot && !j_get(mate,"limits") {
                // A free wheel can return to the same pose after a full turn.
                // Keep the unwrapped angle so the path is still checked.
                let home=cm_couplings_get_deg_nm(data,mid);
                let range=j_get(pc_mate_servo(data,mid),"commandRange");
                let lo=-5000000000;let hi=5000000000;
                if range {lo=cg_number(j_get(range,"minDeg"));hi=cg_number(j_get(range,"maxDeg"));}
                if !cg_error && hi>lo {
                    if hi-lo>360000000 {lo=cad_clamp_int(home,lo,hi-360000000);hi=lo+360000000;}
                    store64(lim,lo);store64(lim+8,hi);valid=1;
                }
                cg_begin();
            }
            if valid && load64(lim)<load64(lim+8) {
                cg_begin();
                let drives=cg_array();cg_push(drives,cg_v(mid,load64(lim),load64(lim+8)));
                let field="angleDeg";if slide {field="distanceMm";}
                cm_sweep_run(source,mech,asm_id,plan,cg_v(name,field,0),drives,samples,issues,hits,totals);
            }else {
                cm_path_unverified(plan,issues,m_cat("Missing or invalid sweep range on ",name),"","");
            }
        }
        mate=load64(mate+24);
    }
    return 1;
}
