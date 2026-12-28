// Product acceptance criteria are separate from the candidate document. Evaluate
// named occurrences even when a design doesn't yet contain the necessary mate.
// A successful RPC only means we evaluated the request. 'passed' is the gate.
fn cm_req_error(message) {
    let out=cm_err(message);
    cg_j_text(out,"status","invalid");j_add(out,"passed",j_new(5,0));
    return out;
}

fn cm_req_names(names) {
    let row=pc_first(names);
    if !row {return 0;}
    while row {
        if j_kind(row)!=2 || !m_len(j_value(row)) {return 0;}
        let prev=pc_first(names);
        while prev!=row {
            if m_eq(j_value(prev),j_value(row)) {return 0;}
            prev=load64(prev+24);
        }
        row=load64(row+24);
    }
    return 1;
}

// Reject unknown fields. Silently ignoring a misspelled constraint is unsafe
// for a machine-driven stopping condition.
fn cm_req_fields(obj,kind) {
    if j_kind(obj)!=4 {return "Expected an object";}
    let entry=load64(obj+16);
    while entry {
        let k=load64(entry+32);let allowed=0;
        if m_eq(kind,"document") {
            allowed=m_eq(k,"version") || m_eq(k,"assembly") || m_eq(k,"rules");
        }else if m_eq(kind,"homePose") {
            allowed=m_eq(k,"translationMm") || m_eq(k,"rotationDeg");
        }else if m_eq(kind,"connectionPath") {
            allowed=m_eq(k,"id") || m_eq(k,"instances") || m_eq(k,"kinds");
        }else {
            allowed=m_eq(k,"id") || m_eq(k,"type") || m_eq(k,"description");
            if m_eq(kind,"rotation") || m_eq(kind,"electricSlide") {
                allowed=allowed || m_eq(k,"target") || m_eq(k,"axis") || m_eq(k,"homePose")
                    || m_eq(k,"movesWith") || m_eq(k,"stationary");
                if m_eq(kind,"rotation") {
                    allowed=allowed || m_eq(k,"drive") || m_eq(k,"rangeDeg") || m_eq(k,"pivotMm")
                        || m_eq(k,"homeDeg") || m_eq(k,"maxStepDeg") || m_eq(k,"continuous");
                }else {
                    allowed=allowed || m_eq(k,"rangeMm") || m_eq(k,"maxStepMm") || m_eq(k,"motor")
                        || m_eq(k,"motorPartNumber") || m_eq(k,"control") || m_eq(k,"powerPath");
                }
            }else if m_eq(kind,"mechanical") {
                allowed=allowed || m_eq(k,"minConnections") || m_eq(k,"maxWarnings") || m_eq(k,"checks") || m_eq(k,"connectionPaths")
                    || m_eq(k,"minClearanceMm") || m_eq(k,"toleranceMm") || m_eq(k,"requireJointSpecs")
                    || m_eq(k,"minCableConnections") || m_eq(k,"sweepJoints") || m_eq(k,"animation") || m_eq(k,"samples");
            }else if m_eq(kind,"bomUsage") {
                allowed=allowed || m_eq(k,"minLines") || m_eq(k,"minQuantity");
            }else if m_eq(kind,"present") {allowed=allowed || m_eq(k,"instances");}
        }
        if !allowed {return m_cat("Unknown field ",k);}
        entry=load64(entry+24);
    }
    return 0;
}

fn cm_req_home(rule) {
    if j_get(rule,"homeDeg") {return cg_number(j_get(rule,"homeDeg"));}
    return 0;
}

fn cm_req_validate_paths(paths) {
    let path=pc_first(paths);
    if j_kind(paths)!=3 || !path {return "Expected a nonempty connectionPaths array";}
    let ids=j_object();
    while path {
        let error=cm_req_fields(path,"connectionPath");if error {return error;}
        let id=j_string(path,"id");
        if !m_len(id) || j_get(ids,id) {return "Each connection path needs a unique id";}
        j_add(ids,id,j_number(1));
        let instances=j_get(path,"instances");
        if j_kind(instances)!=3 || !cm_req_names(instances) || cg_j_count(instances)<2 {
            return "A connection path needs at least two distinct instance names or IDs";
        }
        let kinds=j_get(path,"kinds");
        if kinds {
            if j_kind(kinds)!=3 || cg_j_count(kinds)!=cg_j_count(instances)-1 {
                return "Expected one connection kind per consecutive pair";
            }
            let k=pc_first(kinds);
            while k {
                if j_kind(k)!=2 || !m_len(j_value(k)) || m_eq(j_value(k),"cable") {
                    return "Expected a nonempty mechanical connection kind other than cable";
                }
                k=load64(k+24);
            }
        }
        path=load64(path+24);
    }
    return 0;
}

fn cm_req_validate_rule(rule) {
    let kind=j_string(rule,"type");
    if !m_eq(kind,"present") && !m_eq(kind,"rotation") && !m_eq(kind,"electricSlide")
        && !m_eq(kind,"mechanical") && !m_eq(kind,"bomUsage") {
        return "Expected type present, rotation, electricSlide, mechanical or bomUsage";
    }
    let error=cm_req_fields(rule,kind);if error {return error;}
    if j_get(rule,"description") && j_kind(j_get(rule,"description"))!=2 {return "Expected a description string";}
    if m_eq(kind,"present") {
        if !cm_req_names(j_get(rule,"instances")) {return "Expected distinct, nonempty instance names or IDs in instances";}
        return 0;
    }
    if m_eq(kind,"bomUsage") {
        let n=j_get(rule,"minLines");let q=j_get(rule,"minQuantity");
        if (n && (j_kind(n)!=1 || j_value(n)<1)) || (q && (j_kind(q)!=1 || j_value(q)<1)) {
            return "minLines and minQuantity must be positive integers";
        }
        return 0;
    }
    if m_eq(kind,"mechanical") {
        let n=j_get(rule,"minConnections");let w=j_get(rule,"maxWarnings");
        if (n && (j_kind(n)!=1 || j_value(n)<0)) || (w && (j_kind(w)!=1 || j_value(w)<0)) {
            return "minConnections and maxWarnings must be non-negative integers";
        }
        if j_get(rule,"connectionPaths") {
            let issue=cm_req_validate_paths(j_get(rule,"connectionPaths"));if issue {return issue;}
        }
        return cm_geo_validate_policy(rule);
    }
    if !m_len(j_string(rule,"target")) {return "Missing target instance";}
    if j_get(rule,"drive") && !m_len(j_string(rule,"drive")) {return "Expected a drive instance";}
    let axis=j_string(rule,"axis");
    if !m_eq(axis,"X") && !m_eq(axis,"Y") && !m_eq(axis,"Z") {return "Expected world axis X, Y, or Z";}
    let pivot=j_get(rule,"pivotMm");
    if pivot && !cm_motion_read_vec3(pivot,m_take(24)) {return "Expected three coordinates in pivotMm";}
    let pose=j_get(rule,"homePose");
    if pose {
        let problem=cm_req_fields(pose,"homePose");if problem {return problem;}
        if !cm_motion_read_vec3(j_get(pose,"translationMm"),m_take(24))
            || !cm_motion_read_vec3(j_get(pose,"rotationDeg"),m_take(24)) {
            return "Expected homePose with translationMm and rotationDeg triples";
        }
    }
    let moving=j_get(rule,"movesWith");let fixed=j_get(rule,"stationary");
    if (moving && !cm_req_names(moving)) || (fixed && !cm_req_names(fixed)) {
        return "Expected distinct, nonempty instance names or IDs in movesWith and stationary";
    }
    if m_eq(kind,"electricSlide") {
        if !m_len(j_string(rule,"motor")) || !m_len(j_string(rule,"motorPartNumber")) || !m_len(j_string(rule,"control")) {
            return "Expected motor, motorPartNumber and control";
        }
        let path=j_get(rule,"powerPath");
        if !cm_req_names(path) || cg_j_count(path)<2 {return "Expected powerPath from harness to supply";}
        let travel=j_get(rule,"rangeMm");
        if !cm_slide_range(travel,0) || cg_number(load64(pc_first(travel)+24))-cg_number(pc_first(travel))<100000 {
            return "Expected rangeMm [min, max] spanning at least 0.1 mm and including zero";
        }
        let spacing=j_get(rule,"maxStepMm");
        if spacing && (j_kind(spacing)!=1 || j_value(spacing)<1 || j_value(spacing)>100) {
            return "maxStepMm must be an integer from 1 to 100";
        }
        return 0;
    }
    let range=j_get(rule,"rangeDeg");
    if j_kind(range)!=3 || cg_j_count(range)!=2 {return "Expected rangeDeg [min, max]";}
    let lo=cg_number(pc_first(range));let hi=cg_number(load64(pc_first(range)+24));let home=cm_req_home(rule);
    if cg_error || hi-lo<100000 || home<lo || home>hi || hi-home>360000000 || home-lo>360000000 {
        return "Expected at least 0.1 degrees of travel with homeDeg (default 0) in range and at most 360 degrees to either end";
    }
    let step=j_get(rule,"maxStepDeg");
    if step && (j_kind(step)!=1 || j_value(step)<1 || j_value(step)>90) {return "maxStepDeg must be an integer from 1 to 90";}
    let continuous=j_get(rule,"continuous");
    if continuous && j_kind(continuous)!=5 {return "continuous must be boolean";}
    if j_value(continuous) && hi-home<360000000 && home-lo<360000000 {return "Continuous rotation must test a full revolution from home";}
    return 0;
}

fn cad_validate_requirements(spec) {
    cg_begin();
    if !spec {return cm_req_error("Cannot read or parse requirements JSON");}
    let error=cm_req_fields(spec,"document");
    if error {return cm_req_error(error);}
    if j_integer(spec,"version")!=1 {return cm_req_error("Expected requirements version 1");}
    if !m_len(j_string(spec,"assembly")) {return cm_req_error("Required assembly name or ID is missing");}
    let rules=j_get(spec,"rules");let rule=pc_first(rules);
    if !rule {return cm_req_error("Expected a nonempty rules array");}
    let ids=j_object();let count=0;
    while rule {
        let id=j_string(rule,"id");
        if !m_len(id) {return cm_req_error("Missing rule id");}
        if j_get(ids,id) {return cm_req_error(m_cat("Duplicate rule id ",id));}
        j_add(ids,id,j_number(1));
        error=cm_req_validate_rule(rule);
        if error {return cm_req_error(m_cat(id,m_cat(": ",error)));}
        count=count+1;rule=load64(rule+24);
    }
    let out=cm_ok();
    cg_j_text(out,"status","valid");cg_j_text(out,"assembly",j_string(spec,"assembly"));
    cg_j_int(out,"ruleCount",count);
    return out;
}

fn cm_req_fail(result,code,message) {
    cg_j_text(result,"code",code);cg_j_text(result,"message",message);
    return 0;
}

fn cm_req_assembly(project,wanted) {
    let list=cg_array();
    cm_bom_collect_items_rec(j_get(project,"items"),"assembly",list);
    let match=0;let i=0;
    while i<cg_count(list) {
        let item=cg_at(list,i);
        if m_eq(j_string(item,"id"),wanted) || m_eq(j_string(item,"name"),wanted) {
            if match {return cg_fail(m_cat("Ambiguous assembly ",wanted));}
            match=item;
        }
        i=i+1;
    }
    if !match {return cg_fail(m_cat("Missing assembly ",wanted));}
    return match;
}

// Match direct, checked mechanical edges in either orientation. A positional
// mate, an electrical cable or an unrelated route through the frame cannot
// stand in for a specified interface. Keep path evidence on a failed MRC too.
fn cm_req_connection(conns,a,b,kind) {
    let c=pc_first(conns);
    while c {
        let x=j_string(c,"aId");let y=j_string(c,"bId");let k=j_string(c,"kind");
        if ((m_eq(x,a) && m_eq(y,b)) || (m_eq(x,b) && m_eq(y,a)))
            && m_eq(j_string(c,"status"),"passed") && m_len(k) && !m_eq(k,"cable")
            && (!kind || m_eq(k,j_value(kind))) {return c;}
        c=load64(c+24);
    }
    return 0;
}

fn cm_req_connection_path(data,bodies,conns,path,out) {
    let members=cg_array();
    if !cm_req_members(data,bodies,j_get(path,"instances"),members) {
        let msg=cg_error;cg_error=0;
        return cm_req_fail(out,"missing_instance",msg);
    }
    let matched=j_array();j_add(out,"connections",matched);
    let kind=pc_first(j_get(path,"kinds"));let i=1;
    while i<cg_count(members) {
        let a=j_string(cg_at(members,i-1),"id");let b=j_string(cg_at(members,i),"id");
        let c=cm_req_connection(conns,a,b,kind);
        if !c {
            cg_j_text(out,"aId",a);cg_j_text(out,"bId",b);
            if kind {cg_j_text(out,"kind",j_value(kind));}
            return cm_req_fail(out,"missing_connection","No passing mechanical connection for this pair");
        }
        j_add(matched,0,j_new(2,j_string(c,"id")));
        if kind {kind=load64(kind+24);}
        i=i+1;
    }
    return 1;
}

fn cm_req_mechanical(project,asm,mesh,bodies,poses,req_cache,rule,result) {
    let asm_id=j_string(asm,"id");let data=j_get(asm,"data");
    let settings=cm_mrc_rules(project);
    if !cm_mrc_rule_bool(settings,"checkSupport",1) || !cm_mrc_rule_bool(settings,"checkPhysicalContact",1)
        || !cm_mrc_rule_bool(settings,"checkBom",1) {
        return cm_req_fail(result,"disabled_check","Enable support, physical contact and BOM checks");
    }
    // Reuse evaluated bodies, poses and the static MRC snapshot across rules.
    let mrc=cm_mrc_run_cached(project,asm_id,j_value(j_get(rule,"sweepJoints")),j_string(rule,"animation"),j_integer(rule,"samples"),rule,mesh,bodies,poses,req_cache);
    let fields=pc_first(j_parse("[\"collisionCount\",\"clearanceCount\",\"sweepSamples\",\"sweepIntervals\",\"sweepProbes\",\"sweepComplete\",\"jointCoverage\",\"cableConnections\",\"checks\"]"));
    while fields {
        let key=j_value(fields);
        if j_get(mrc,key) {j_add(result,key,j_parse(j_encode(j_get(mrc,key))));}
        fields=load64(fields+24);
    }
    let errs=j_integer(mrc,"errorCount");let warnings=j_integer(mrc,"warningCount");
    let checked=j_integer(mrc,"checkedConnections");let pairs=j_integer(mrc,"checkedPairs");
    cg_j_int(result,"checkedConnections",checked);cg_j_int(result,"checkedPairs",pairs);
    cg_j_int(result,"errorCount",errs);cg_j_int(result,"warningCount",warnings);
    let path=pc_first(j_get(rule,"connectionPaths"));let paths_ok=1;
    if path {
        // Body indexing, collisions and sweeps have finished. Resolve the
        // requested links under their own bounded, fresh work budget.
        cg_begin();
        let rows=j_array();j_add(result,"connectionPaths",rows);
        while path {
            let row=j_object();cg_j_text(row,"id",j_string(path,"id"));
            let passed=cm_req_connection_path(data,bodies,j_get(mrc,"connections"),path,row);
            j_add(row,"passed",j_new(5,passed));j_add(rows,0,row);
            if !passed {paths_ok=0;}
            path=load64(path+24);
        }
    }
    if !m_eq(j_string(mrc,"status"),"passed") || errs || warnings>j_integer(rule,"maxWarnings") {
        j_add(result,"issues",j_parse(j_encode(j_get(mrc,"issues"))));
        return cm_req_fail(result,"mechanical_issues","Resolve the reported mechanical issues");
    }
    if !paths_ok {return cm_req_fail(result,"connection_path","Resolve the reported missing mechanical links");}
    if checked<j_integer(rule,"minConnections") {
        return cm_req_fail(result,"missing_connections","Too few checked mechanical connections");
    }
    let n=cg_j_count(j_get(data,"instances"));
    if !n || pairs!=n*(n-1)/2 {
        return cm_req_fail(result,"incomplete_coverage","Mechanical checks must cover all instance pairs");
    }
    return 1;
}

// A driven occurrence must have a single usable incoming joint. Never create
// a missing joint or widen an existing limit as part of a check.
fn cm_req_driver(data,inst,kind) {
    let mate=pc_first(j_get(data,"mates"));let incoming=0;
    while mate {
        if m_eq(j_string(j_get(mate,"b"),"instanceId"),j_string(inst,"id")) {
            if incoming {return cg_fail("Multiple incoming mates on the drive instance");}
            incoming=mate;
        }
        mate=load64(mate+24);
    }
    if !incoming {return cg_fail("The drive instance has no incoming mate");}
    if !m_eq(j_string(incoming,"type"),kind) {
        return cg_fail(m_cat("Expected ",m_cat(kind,m_cat(" mate, found ",j_string(incoming,"type")))));
    }
    if j_value(j_get(inst,"fixed")) || j_value(j_get(incoming,"locked")) || j_value(j_get(incoming,"suppressed")) {
        return cg_fail("The drive instance or its mate is fixed, locked or suppressed");
    }
    return incoming;
}

fn cm_req_travel(data,mate,rule,result,lo,hi,home) {
    let mid=j_string(mate,"id");
    cg_j_text(result,"mateId",mid);
    if j_get(mate,"limits") {
        let limits=m_take(16);
        if !cm_motion_mate_limits(mate,limits) {return cm_req_fail(result,"invalid_limits","Malformed joint limits");}
        j_add(result,"limitsDeg",j_parse(j_encode(j_get(mate,"limits"))));
        if j_value(j_get(rule,"continuous")) {return cm_req_fail(result,"hard_stop","Continuous rotation cannot have joint stops");}
        if lo<load64(limits) || hi>load64(limits+8) {return cm_req_fail(result,"travel_limit","Joint stops prevent the required travel");}
    }
    let servo=pc_mate_servo(data,mid);let initial=0;
    if servo {initial=cg_number(j_get(servo,"homeDeg"));}
    if cg_error || initial!=home {
        j_add(result,"actualHomeDeg",cg_json_number(initial));
        return cm_req_fail(result,"wrong_home","Set the saved actuator angle to the required home position");
    }
    let range=j_get(servo,"commandRange");
    if range {
        let low=cg_number(j_get(range,"minDeg"));let high=cg_number(j_get(range,"maxDeg"));
        if cg_error || lo<low || hi>high {
            j_add(result,"commandRange",j_parse(j_encode(range)));
            return cm_req_fail(result,"command_limit","Actuator command range does not cover the required travel");
        }
    }
    return 1;
}

// Construct the independent expected rigid transform around a world-space
// axis. Checking the full matrices catches eccentric rotation and static wheels
// whose start and end orientations happen to be identical after a full turn.
fn cm_req_delta(axis,pivot,degrees) {
    let v=cg_v(0,0,0);let k=0;
    if m_eq(axis,"Y") {k=8;}else if m_eq(axis,"Z") {k=16;}
    store64(v+k,degrees);
    let frame=j_object();j_add(frame,"rotation",pc_pose_json(load64(v),load64(v+8),load64(v+16)));
    let delta=pc_pose_frame(frame,"position");let rotated=ca_point(delta,pivot);
    k=0;
    while k<24 {
        store64(delta+72+k,load64(pivot+k)-load64(rotated+k));
        k=k+8;
    }
    return delta;
}

fn cm_req_pose_json(pose) {
    let out=j_object();let angles=pc_pose_vector(pc_pose_rotation(pose),0);
    j_add(out,"translationMm",cad_mm_vector(load64(pose+72),load64(pose+80),load64(pose+88)));
    j_add(out,"rotationDeg",cad_mm_vector(load64(angles),load64(angles+8),load64(angles+16)));
    return out;
}

fn cm_req_pose_matches(inst,expected,actual,result) {
    let k=0;
    while k<96 {
        let tol=200;if k>=72 {tol=50000;}
        if cg_abs(load64(expected+k)-load64(actual+k))>tol {
            cg_j_text(result,"instance",j_string(inst,"name"));cg_j_text(result,"instanceId",j_string(inst,"id"));
            j_add(result,"expectedPose",cm_req_pose_json(expected));
            j_add(result,"actualPose",cm_req_pose_json(actual));
            return 0;
        }
        k=k+8;
    }
    return 1;
}

fn cm_req_check_home(inst,initial,home,result) {
    let t=m_take(24);let r=m_take(24);
    cm_motion_read_vec3(j_get(home,"translationMm"),t);
    cm_motion_read_vec3(j_get(home,"rotationDeg"),r);
    let frame=j_object();
    j_add(frame,"translation",pc_pose_json(load64(t),load64(t+8),load64(t+16)));
    j_add(frame,"rotation",pc_pose_json(load64(r),load64(r+8),load64(r+16)));
    let expected=pc_pose_frame(frame,"translation");
    let actual=cm_mrc_pose_for(initial,j_string(inst,"id"));
    if !actual {return cm_req_fail(result,"missing_pose","Missing solved home pose");}
    if !cm_req_pose_matches(inst,expected,actual,result) {
        return cm_req_fail(result,"wrong_home_pose","The target is not in its required starting pose");
    }
    return 1;
}

fn cm_req_transforms(group,initial,poses,delta,result) {
    let i=0;
    while i<cg_count(group) {
        let inst=cg_at(group,i);let id=j_string(inst,"id");
        let expected=cm_mrc_pose_for(initial,id);let actual=cm_mrc_pose_for(poses,id);
        if !expected || !actual {return cm_req_fail(result,"missing_pose",m_cat("No solved pose for ",id));}
        if delta {expected=ca_product(delta,expected);}
        if !cm_req_pose_matches(inst,expected,actual,result) {
            if !delta {return cm_req_fail(result,"unexpected_motion","This instance must stay stationary");}
            return cm_req_fail(result,"wrong_motion","The solved pose does not follow the requested motion");
        }
        i=i+1;
    }
    return 1;
}

// Reuse the motion engine's transformed triangle meshes. Compare each changed
// body with the whole assembly, including its joint neighbours. These product
// checks cannot be bypassed with a per-instance collision flag or an exemption.
fn cm_req_overlap(a,b) {
    return cm_geo_overlap(a,b,CM_PATH_TOL);
}

// A pair held rigidly together needs one overlap test at home. All other
// moving pairs need the actual mesh test at every sample. Rebuild the groups
// for each input because steering and rolling can move the same wheel.
fn cm_req_rigid_groups(data,mid,cache) {
    if !cache {return 0;}
    let driven=cm_couplings_group(data,mid);
    let links=load64(cache+8);let rows=load64(cache);let i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);
        let a=load64(link);let b=load64(link+8);
        store64(a+56,a);store64(b+56,b);i=i+1;
    }
    let mate=pc_first(j_get(data,"mates"));i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);
        if load64(link+32)==PC_FASTEN || !cm_couplings_in_group(driven,j_string(mate,"id")) {
            store64(pf_root(load64(link))+56,pf_root(load64(link+8)));
        }
        i=i+1;mate=load64(mate+24);
    }
    let groups=cg_array();i=0;
    while i<cg_count(rows) {
        if !cg_push(groups,pf_root(cg_at(rows,i))) {return 0;}
        i=i+1;
    }
    return groups;
}

fn cm_req_collision(bodies,initial,poses,result,groups,probed) {
    let owned=cg_array();let frame=cm_mrc_frame_bodies(bodies,initial,poses,owned);
    let n=cg_count(bodies);let i=0;
    let ok=1;
    if !frame {ok=cm_req_fail(result,"mesh_error",cg_error);}
    while i<n && ok {
        let a=cg_at(frame,i);
        if a!=cg_at(bodies,i) {
            let j=0;
            while j<n && ok {
                let b=cg_at(frame,j);
                if i<j || b==cg_at(bodies,j) {
                    let home_hit=!load8(probed+i) && cm_req_overlap(cg_at(bodies,i),cg_at(bodies,j));
                    let rigid=groups && cg_at(groups,i)==cg_at(groups,j);
                    if home_hit || (!rigid && cm_req_overlap(a,b)) {
                        cg_j_text(result,"instanceA",load64(a+8));cg_j_text(result,"instanceB",load64(b+8));
                        if home_hit {ok=cm_req_fail(result,"home_collision","Interference in the starting position");}
                        else {ok=cm_req_fail(result,"collision","Interference during the required motion");}
                    }
                }
                j=j+1;
            }
            store8(probed+i,1);
        }
        i=i+1;
    }
    cm_mrc_free_bodies(owned);
    return ok;
}

// Avoid rebuilding the indexes and connector frames at every sample. Reuse
// links when every body is grounded through fixed and servo mates. Free joints,
// ungrounded groups and scaled instances still use the full assembly solver.
// The cache stores topology and local frames, never an expected product pose.
fn cm_req_link_cache(data,initial) {
    let rows=cg_array();let world=pc_instance_row(0);store64(world+24,load64(world+16));
    let i=0;
    while i<cg_count(initial) {
        let row=pc_instance_row(load64(cg_at(initial,i)+8));
        if !pc_unscaled(row) {return 0;}
        if !cg_push(rows,row) {return 0;}
        i=i+1;
    }
    let links=pc_assembly_links(data,rows,world);if cg_error {return 0;}
    let drives=cg_array();let mate=pc_first(j_get(data,"mates"));i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);let mode=load64(link+32);
        if mode==PC_SERVO {
            let fa=pc_pose_frame(load64(link+40),"position");
            let fb=pc_pose_frame(load64(link+48),"position");
            let slider=m_eq(j_string(mate,"type"),"prismatic");
            if !cg_push(drives,cg_v(link,j_string(mate,"id"),cg_v(fa,ca_inverse(fb),slider))) {return 0;}
        }else if mode!=PC_FASTEN {return 0;}
        mate=load64(mate+24);i=i+1;
    }
    if !pc_propagate(links,1) || !pc_propagate(links,0) {return 0;}
    i=0;
    while i<cg_count(rows) {
        if !cm_motion_pose_eq(load64(cg_at(rows,i)+24),load64(cg_at(initial,i)+24)) {return 0;}
        i=i+1;
    }
    return cg_v(rows,links,drives);
}

fn cm_req_poses(data,cache) {
    if !cache {return pc_assembly_poses(data);}
    let rows=load64(cache);let links=load64(cache+8);let drives=load64(cache+16);
    // Scratch poses are valid for one sample, so clear every row and replace
    // both directions of every servo link before propagation.
    let i=0;
    while i<cg_count(rows) {store64(cg_at(rows,i)+24,0);i=i+1;}
    i=0;
    while i<cg_count(drives) {
        let drive=cg_at(drives,i);let link=load64(drive);let frames=load64(drive+16);
        let move=0;
        if load64(frames+16) {
            let mate=pc_find(j_get(data,"mates"),load64(drive+8));
            move=ca_identity();
            store64(move+88,cg_number(j_get(j_get(mate,"electricDrive"),"positionMm")));
        }else {
            let deg=cm_couplings_get_deg_nm(data,load64(drive+8));
            let rz=j_object();j_add(rz,"rotation",pc_pose_json(0,0,deg));
            move=pc_pose_frame(rz,"position");
        }
        let fa=ca_product(load64(frames),move);
        let delta=ca_product(fa,load64(frames+8));
        store64(link+16,delta);store64(link+24,ca_inverse(delta));
        i=i+1;
    }
    if !pc_propagate(links,1) || !pc_propagate(links,0) || !pc_check_links(links,0) {return 0;}
    return rows;
}

// Couplings may drive other hinges. Check their original command ranges as
// well, because the editing API is allowed to widen ranges when authoring.
fn cm_req_coupled_ranges(original,data,result) {
    let servo=pc_first(j_get(data,"actuators"));
    while servo {
        let id=j_string(servo,"mateId");let old=pc_mate_servo(original,id);
        let value=cm_couplings_get_deg_nm(data,id);
        if value!=cm_couplings_get_deg_nm(original,id) {
            let mate=pc_find(j_get(original,"mates"),id);
            if j_value(j_get(mate,"locked")) || j_value(j_get(mate,"suppressed")) {
                return cm_req_fail(result,"locked_joint",m_cat("Locked or suppressed mate moved: ",id));
            }
            let range=j_get(old,"commandRange");
            if range {
                let lo=cg_number(j_get(range,"minDeg"));let hi=cg_number(j_get(range,"maxDeg"));
                if cg_error || value<lo || value>hi {
                    return cm_req_fail(result,"command_limit",m_cat("Coupled actuator outside command range: ",id));
                }
            }
        }
        servo=load64(servo+24);
    }
    return 1;
}

// Compare the saved drive with the independently named hardware. The motor,
// switch and wiring must remain in place while the glass moves.
fn cm_req_slide(project,data,bodies,mate,rule,part,fixed,result,lo,hi) {
    cg_j_text(result,"mateId",j_string(mate,"id"));
    let drive=j_get(mate,"electricDrive");
    if !drive {return cm_req_fail(result,"missing_drive","A passive slider has no electric drive");}
    let names=j_array();j_add(names,0,j_text(j_string(rule,"motor")));j_add(names,0,j_text(j_string(rule,"control")));
    let p=pc_first(j_get(rule,"powerPath"));
    while p {j_add(names,0,j_text(j_value(p)));p=load64(p+24);}
    let hardware=cg_array();
    if !cm_req_members(data,bodies,names,hardware) {return cm_req_fail(result,"hardware_missing",cg_error);}
    let actual=pc_first(j_get(drive,"powerPath"));let i=0;
    while i<cg_count(hardware) {
        let inst=cg_at(hardware,i);let id=j_string(inst,"id");let bound="";
        if i==0 {bound=j_string(drive,"motorId");}
        else if i==1 {bound=j_string(drive,"controlId");}
        else if actual && j_kind(actual)==2 {bound=j_value(actual);actual=load64(actual+24);}
        if inst==part || !m_eq(id,bound) {
            return cm_req_fail(result,"wrong_drive",m_cat("Expected drive connection to ",j_string(inst,"name")));
        }
        if !cg_push(fixed,inst) {return cm_req_fail(result,"hardware_missing",cg_error);}
        i=i+1;
    }
    if actual {return cm_req_fail(result,"wrong_drive","Unexpected extra power path connection");}
    if !cm_slide_hardware(project,data,mate,j_string(rule,"motorPartNumber")) {
        return cm_req_fail(result,"disconnected_drive",cg_error);
    }
    let pos=cg_number(j_get(drive,"positionMm"));
    if cg_error || pos {return cm_req_fail(result,"wrong_home","Set the electric slider to its zero position");}
    let limits=j_get(mate,"limits");let commands=j_get(drive,"commandRangeMm");
    if !cm_slide_range(limits,lo) || !cm_slide_range(limits,hi) {
        return cm_req_fail(result,"travel_limit","Slider stops must cover the required travel");
    }
    if !cm_slide_range(commands,lo) || !cm_slide_range(commands,hi) {
        return cm_req_fail(result,"command_limit","Motor command range does not cover the required travel");
    }
    cg_j_text(result,"motor",j_string(rule,"motor"));cg_j_text(result,"control",j_string(rule,"control"));
    j_add(result,"powerPath",j_parse(j_encode(j_get(rule,"powerPath"))));
    return 1;
}

fn cm_req_motion(project,original,bodies,initial,cache,rule,result) {
    let slide=m_eq(j_string(rule,"type"),"electricSlide");
    let kind="revolute";let field="rangeDeg";let failure="failedAtDeg";
    if slide {kind="prismatic";field="rangeMm";failure="failedAtMm";}
    let target=j_string(rule,"target");let drive=j_string(rule,"drive");
    if !m_len(drive) {drive=target;}
    cg_j_text(result,"drive",drive);cg_j_text(result,"axis",j_string(rule,"axis"));
    let moving=cg_array();let fixed=cg_array();
    let part=cm_req_body(original,bodies,target);
    if !part {return cm_req_fail(result,"target_missing",cg_error);}
    let start=j_get(rule,"homePose");
    if start && !cm_req_check_home(part,initial,start,result) {return 0;}
    if !cg_push(moving,part) || !cm_req_members(original,bodies,j_get(rule,"movesWith"),moving)
        || !cm_req_members(original,bodies,j_get(rule,"stationary"),fixed) {
        return cm_req_fail(result,"member_missing",cg_error);
    }
    let driver=cm_req_body(original,bodies,drive);
    if !driver {return cm_req_fail(result,"drive_missing",cg_error);}
    let mate=cm_req_driver(original,driver,kind);
    if !mate {return cm_req_fail(result,"missing_motion",cg_error);}
    let range=pc_first(j_get(rule,field));let lo=cg_number(range);let hi=cg_number(load64(range+24));
    let home=cm_req_home(rule);
    let pivot=m_take(24);let step=j_integer(rule,"maxStepDeg")*1000000;if !step {step=15000000;}
    if slide {
        step=j_integer(rule,"maxStepMm")*1000000;if !step {step=10000000;}
        if !cm_req_slide(project,original,bodies,mate,rule,part,fixed,result,lo,hi) {return 0;}
    }else if !cm_req_travel(original,mate,rule,result,lo,hi,home) {return 0;}
    else if j_get(rule,"pivotMm") {cm_motion_read_vec3(j_get(rule,"pivotMm"),pivot);}
    else {
        let a=j_get(mate,"a");let connector=pc_connector(original,a);
        let p=pc_pose_vector(j_get(connector,"position"),0);
        if j_kind(j_get(a,"instanceId"))!=0 {
            let parent=cm_mrc_pose_for(initial,j_string(a,"instanceId"));
            if !parent {return cm_req_fail(result,"missing_pose","No solved parent frame");}
            p=ca_point(parent,p);
        }
        if cg_error {return cm_req_fail(result,"bad_pivot",cg_error);}
        m_copy(pivot,p,24);
    }
    if !slide {j_add(result,"pivotMm",cad_mm_vector(load64(pivot),load64(pivot+8),load64(pivot+16)));}
    let mid=j_string(mate,"id");let axis=j_string(rule,"axis");
    let data=j_parse(j_encode(original));let side=0;let samples=0;
    let joint=pc_find(j_get(data,"mates"),mid);
    let control=j_string(j_get(mate,"electricDrive"),"controlId");
    let groups=cm_req_rigid_groups(data,mid,cache);
    // Acceptance motions include hidden and disabled solids and do not
    // inherit overlap exemptions from the design being evaluated.
    let plan=cm_geo_plan(bodies,0,"",0,0);
    let probed=m_take(cg_count(bodies));cad_clear_bytes(probed,cg_count(bodies));
    // Keep actuator state through each out-and-back cycle. Only solver scratch
    // and the temporary BVHs are discarded between positions.
    while side<2 {
        let end=lo;if side {end=hi;}
        if end!=home {
            let span=cg_abs(end-home);let steps=(span+step-1)/step;if steps<2 {steps=2;}
            // Probe just inside both endpoints as well. A flush closure can
            // foul the frame only during the first degree or millimetre.
            let extra=0;if span/steps>1000000 {extra=1;}
            let count=steps+extra*2;let sign=1;if end<home {sign=-1;}
            let i=1;
            while i<=2*count {
                let k=i;if k>count {k=2*count-i;}
                let value=home;
                if k==count {value=end;}
                else if extra && k==1 {value=home+sign*1000000;}
                else if extra && k==count-1 {value=end-sign*1000000;}
                else if k {value=home+(end-home)*(k-extra)/steps;}
                cg_begin();
                let ok=0;
                if slide {ok=cm_slide_command(joint,control,value);}
                else {
                    cm_couplings_set_deg_nm(data,mid,value);
                    ok=cm_couplings_solve_data(data,mid) && !cg_error && cm_couplings_get_deg_nm(data,mid)==value;
                }
                let mark=m_mark();
                if !ok {cm_req_fail(result,"drive_failed","Drive cannot reach the requested position");}
                if ok && !slide {ok=cm_req_coupled_ranges(original,data,result);}
                if ok {
                    let poses=cm_req_poses(data,cache);
                    if !poses || cg_error {
                        let message=cg_error;if !message {message="No solution for the requested pose";}
                        ok=cm_req_fail(result,"solve_failed",message);
                    }
                    else {
                        let delta=0;
                        if slide {
                            delta=ca_identity();let offset=72;
                            if m_eq(axis,"Y") {offset=80;}else if m_eq(axis,"Z") {offset=88;}
                            store64(delta+offset,value);
                        }else {delta=cm_req_delta(axis,pivot,value-home);}
                        ok=cm_req_transforms(moving,initial,poses,delta,result)
                            && cm_req_transforms(fixed,initial,poses,0,result)
                            && cm_req_collision(bodies,initial,poses,result,groups,probed);
                        if ok && k==count {
                            let name=j_string(mate,"name");if !m_len(name) {name=mid;}
                            let unit="angleDeg";if slide {unit="distanceMm";}
                            let hit=cm_path_check(plan,bodies,original,data,initial,poses,cg_v(name,unit,0),home,end,j_array(),j_array(),1,mid);
                            if hit {
                                cg_j_text(result,"instanceA",j_string(hit,"instanceA"));cg_j_text(result,"instanceB",j_string(hit,"instanceB"));
                                if j_get(hit,unit) {value=cg_number(j_get(hit,unit));}
                                let code="collision";
                                if m_eq(j_string(hit,"code"),"sweep_unverified") {code="sweep_unverified";}
                                ok=cm_req_fail(result,code,j_string(hit,"message"));
                                j_add(result,"evidence",hit);
                            }
                        }
                    }
                }
                if !ok {
                    if m_eq(j_string(result,"code"),"home_collision") {value=home;}
                    j_add(result,failure,cg_json_number(value));cg_j_int(result,"samplesPassed",samples);
                    return 0;
                }
                m_reset(mark);samples=samples+1;i=i+1;
            }
        }
        side=side+1;
    }
    cg_j_int(result,"samplesPassed",samples);cg_j_int(result,"sweepProbes",load64(plan+40));
    j_add(result,"returnedHome",j_new(5,1));
    return 1;
}

fn cm_req_one(project,asm,mesh,bodies,poses,cache,req_cache,problem,rule) {
    let result=j_object();let kind=j_string(rule,"type");
    cg_j_text(result,"id",j_string(rule,"id"));cg_j_text(result,"type",kind);
    if j_get(rule,"description") {cg_j_text(result,"description",j_string(rule,"description"));}
    let ok=0;
    if m_eq(kind,"rotation") || m_eq(kind,"electricSlide") {
        cg_j_text(result,"target",j_string(rule,"target"));
        let field="rangeDeg";if m_eq(kind,"electricSlide") {field="rangeMm";}
        j_add(result,field,j_parse(j_encode(j_get(rule,field))));
    }
    if problem {cm_req_fail(result,"unavailable",problem);}
    else if m_eq(kind,"mechanical") {ok=cm_req_mechanical(project,asm,mesh,bodies,poses,req_cache,rule,result);}
    else if m_eq(kind,"bomUsage") {
        cm_assembly_report_begin(asm);
        let usage=cm_bom_usage(project,asm);
        if !cg_error {j_add(result,"usage",usage);}
        if cg_error {cm_req_fail(result,"unavailable",cg_error);}
        else if !j_integer(usage,"lines") || j_integer(usage,"lines")<j_integer(rule,"minLines")
            || j_integer(usage,"quantity")<j_integer(rule,"minQuantity") {
            cm_req_fail(result,"incomplete_bom","The bill of materials is missing required lines or units");
        }else if pc_first(j_get(usage,"unused")) || pc_first(j_get(usage,"mismatches")) || pc_first(j_get(usage,"issues")) {
            cm_req_fail(result,"bom_usage","Resolve unused items, quantity mismatches and invalid assignments");
        }else {ok=1;}
    }
    else if m_eq(kind,"present") {
        let group=cg_array();
        ok=cm_req_members(j_get(asm,"data"),bodies,j_get(rule,"instances"),group);
        if !ok {cm_req_fail(result,"missing_instance",cg_error);}
        cg_j_int(result,"found",cg_count(group));
    }else {ok=cm_req_motion(project,j_get(asm,"data"),bodies,poses,cache,rule,result);}
    j_add(result,"passed",j_new(5,ok));
    return result;
}

fn cad_check_requirements(doc,spec) {
    let validation=cad_validate_requirements(spec);
    if !j_value(j_get(validation,"ok")) {return validation;}
    let out=cm_ok();let wanted=j_string(spec,"assembly");
    cg_j_text(out,"assembly",wanted);
    if !doc {return cm_req_error("No project to check");}
    let project=j_parse(j_encode(doc));let asm=cm_req_assembly(project,wanted);
    let problem=0;let mesh=0;let bodies=0;let poses=0;
    if !asm {problem=cg_error;}
    else {
        let id=j_string(asm,"id");cg_j_text(out,"assemblyId",id);
        cg_j_set(project,"selectedPath",pc_item_path_json(j_get(project,"items"),id));
        poses=pc_assembly_poses(j_get(asm,"data"));
        if !poses || cg_error {problem=cg_error;if !problem {problem="Cannot solve the initial assembly";}}
        else {
            mesh=cad_project_mesh(project);
            bodies=cm_mrc_build_bodies(project,mesh);
            if !bodies || cg_error || cg_count(bodies)!=cg_count(poses) {
                problem="Could not evaluate a solid mesh for every assembly instance";
                if cg_error {problem=cg_error;}
            }
        }
    }
    let cache=0;
    if !problem {
        // Match body and pose order once, before sampling.
        cg_begin();
        let ordered=cg_array();let i=0;
        while i<cg_count(poses) && !problem {
            let body=cm_mrc_find_body(bodies,load64(cg_at(poses,i)));
            if !body {problem="Missing geometry for assembly instance";}
            else if !cg_push(ordered,body) {problem=cg_error;}
            i=i+1;
        }
        if !problem {
            bodies=ordered;
            cache=cm_req_link_cache(j_get(asm,"data"),poses);
        }
    }
    let req_cache=alloc(128);
    if req_cache>0 {cad_clear_bytes(req_cache,128);}else {req_cache=0;}
    let rule=pc_first(j_get(spec,"rules"));let results=j_array();let failed=0;let passed=0;
    while rule {
        let mark=m_mark();cg_begin();
        let row=cm_req_one(project,asm,mesh,bodies,poses,cache,req_cache,problem,rule);
        // Keep only the compact evidence, never the temporary project or meshes.
        let saved=cad_text_keep(j_encode(row));m_reset(mark);cg_begin();
        let result=j_parse(saved+24);cad_text_drop(saved);
        if j_value(j_get(result,"passed")) {passed=passed+1;}else {failed=failed+1;}
        j_add(results,0,result);rule=load64(rule+24);
    }
    if req_cache {cm_mrc_req_cache_free(req_cache);}
    cm_mrc_free_bodies(bodies);
    let status="passed";if failed {status="failed";}
    cg_j_text(out,"status",status);j_add(out,"passed",j_new(5,!failed));
    cg_j_int(out,"passedCount",passed);cg_j_int(out,"failedCount",failed);
    j_add(out,"results",results);
    return out;
}
