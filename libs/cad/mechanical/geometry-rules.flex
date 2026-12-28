// Both saved mechanical checks and pinned product requirements use this
// schema. Reject malformed or unknown constraints before running geometry.
fn cm_geo_dimension(obj,key,required,positive) {
    let v=j_get(obj,key);
    if !v {return !required;}
    let n=cg_number(v);
    if cg_error {cg_error=0;return 0;}
    return n>=0 && (!positive || n>0);
}

fn cm_geo_valid_samples(row) {
    let value=j_get(row,"samples");
    return !value || (j_kind(value)==1 && j_value(value)>=2 && j_value(value)<=4096);
}

fn cm_geo_check_field(kind,k) {
    if m_eq(kind,"drive") {return m_eq(k,"mate") || m_eq(k,"from") || m_eq(k,"to");}
    if m_eq(kind,"bearingStop") {
        return m_eq(k,"part") || m_eq(k,"side") || m_eq(k,"radiusMm") || m_eq(k,"maxGapMm");
    }
    if m_eq(k,"type") || m_eq(k,"id") {return 1;}
    if m_eq(kind,"assemblyPath") {
        return m_eq(k,"target") || m_eq(k,"axis") || m_eq(k,"against") || m_eq(k,"side")
            || m_eq(k,"movesWith") || m_eq(k,"minClearanceMm");
    }
    if m_eq(kind,"bearingFit") {
        return m_eq(k,"bearing") || m_eq(k,"shaft") || m_eq(k,"housing") || m_eq(k,"axis")
            || m_eq(k,"centerMm") || m_eq(k,"widthMm") || m_eq(k,"shaftMm") || m_eq(k,"boreMm")
            || m_eq(k,"outsideMm") || m_eq(k,"housingMm") || m_eq(k,"innerClearanceMm")
            || m_eq(k,"outerClearanceMm") || m_eq(k,"stops");
    }
    if m_eq(kind,"motion") {return m_eq(k,"drives") || m_eq(k,"samples");}
    if m_eq(kind,"toolAccess") {
        return m_eq(k,"connection") || m_eq(k,"side") || m_eq(k,"diameterMm") || m_eq(k,"lengthMm")
            || m_eq(k,"offsetMm") || m_eq(k,"reverse") || m_eq(k,"against");
    }
    if m_eq(kind,"pinch") {return m_eq(k,"a") || m_eq(k,"b") || m_eq(k,"minGapMm");}
    if m_eq(k,"minClearanceMm") {return 1;}
    if m_eq(kind,"clearance") {
        return m_eq(k,"a") || m_eq(k,"b") || m_eq(k,"toleranceAMm") || m_eq(k,"toleranceBMm");
    }
    if m_eq(k,"exclude") {return 1;}
    if m_eq(kind,"ground") {return m_eq(k,"targets") || m_eq(k,"groundZMm");}
    return m_eq(k,"target") || m_eq(k,"offsetMm") || m_eq(k,"movesWith") || m_eq(k,"waypointsMm");
}

// Coordinates are offsets from the installed pose. Store them from the
// installed end so the first mesh is always the exact saved mesh. An
// insertion visits the supplied intermediate points in the opposite order
// internally, then reverses the witness coordinates for the report.
fn cm_geo_access_points(row) {
    let via=j_get(row,"waypointsMm");let count=cg_j_count(via);
    if via && (j_kind(via)!=3 || !count || count>32) {return 0;}
    let points=m_take(24*(count+2));cad_clear_bytes(points,24);
    if !cm_motion_read_vec3(j_get(row,"offsetMm"),points+24*(count+1)) {return 0;}
    let reverse=m_eq(j_string(row,"type"),"insertion");
    let p=pc_first(via);let i=1;
    while p {
        let index=i;if reverse {index=count+1-i;}
        if !cm_motion_read_vec3(p,points+24*index) {return 0;}
        p=load64(p+24);i=i+1;
    }
    i=0;
    while i<=count {
        let a=points+24*i;let b=a+24;
        if load64(a)==load64(b) && load64(a+8)==load64(b+8) && load64(a+16)==load64(b+16) {return 0;}
        i=i+1;
    }
    return points;
}

fn cm_geo_fields(row,kind) {
    if j_kind(row)!=4 {return "Expected a check object";}
    let field=load64(row+16);
    while field {
        let k=load64(field+32);
        if !cm_geo_check_field(kind,k) {return m_cat("Unknown mechanical check field ",k);}
        field=load64(field+24);
    }
    return 0;
}

fn cm_geo_validate_check(row) {
    let kind=j_string(row,"type");
    let problem=cm_geo_fields(row,kind);if problem {return problem;}
    let against=j_get(row,"against");
    if against && (j_kind(against)!=3 || !cm_req_names(against)) {return "Expected distinct installed parts in against";}
    if m_eq(kind,"assemblyPath") || m_eq(kind,"bearingFit") {
        if cm_axial_coord(row)<0 {return "Expected assembly axis x, y or z";}
        if m_eq(kind,"bearingFit") {return cm_fit_validate(row);}
        let name=j_string(row,"target");let side=j_string(row,"side");
        if !m_len(name) {return "Expected a moving target";}
        if j_get(row,"side") && !m_eq(side,"positive") && !m_eq(side,"negative") && !m_eq(side,"either") {
            return "Expected positive, negative or either for side";
        }
        let group=j_get(row,"movesWith");
        if group && (j_kind(group)!=3 || !cm_req_names(group)) {return "Expected distinct moving parts in movesWith";}
        let moving=j_object();j_add(moving,name,j_number(1));
        let part=pc_first(group);
        while part {
            if m_eq(j_value(part),name) {return "Moving target cannot be in movesWith";}
            j_add(moving,j_value(part),j_number(1));part=load64(part+24);
        }
        let inst=pc_first(against);
        while inst {
            if j_get(moving,j_value(inst)) {return "Moving parts cannot be in against";}
            inst=load64(inst+24);
        }
        if !cm_geo_dimension(row,"minClearanceMm",0,0) {return "Invalid minClearanceMm";}
        return 0;
    }
    if m_eq(kind,"motion") {
        let drives=j_get(row,"drives");
        if j_kind(drives)!=3 || cg_j_count(drives)<2 {return "A motion needs at least two drives";}
        if !cm_geo_valid_samples(row) {return "Expected 2 to 4096 samples";}
        let seen=j_object();let varying=0;let d=pc_first(drives);
        while d {
            problem=cm_geo_fields(d,"drive");if problem {return problem;}
            let key=j_string(d,"mate");let lo=cg_number(j_get(d,"from"));let hi=cg_number(j_get(d,"to"));
            if cg_error || !m_len(key) || j_get(seen,key) {
                cg_error=0;return "Each drive needs a unique mate, from and to";
            }
            if lo!=hi {varying=1;}
            j_add(seen,key,j_number(1));d=load64(d+24);
        }
        if !varying {return "At least one drive must move";}
        return 0;
    }
    if m_eq(kind,"clearance") || m_eq(kind,"pinch") {
        let a=j_string(row,"a");let b=j_string(row,"b");
        if !m_len(a) || !m_len(b) || m_eq(a,b) {return "Expected distinct occurrences a and b";}
        if m_eq(kind,"pinch") {
            if !cm_geo_dimension(row,"minGapMm",1,1) {return "Expected a positive minGapMm";}
        }else if !cm_geo_dimension(row,"minClearanceMm",1,0) || !cm_geo_dimension(row,"toleranceAMm",0,0)
            || !cm_geo_dimension(row,"toleranceBMm",0,0) {return "Expected non-negative clearance and tolerances";}
        return 0;
    }
    if m_eq(kind,"toolAccess") {
        let side=j_string(row,"side");
        if !m_len(j_string(row,"connection")) || (!m_eq(side,"a") && !m_eq(side,"b")) {
            return "Expected a connection and tool approach side a or b";
        }
        if !cm_geo_dimension(row,"diameterMm",1,1) || !cm_geo_dimension(row,"lengthMm",1,1) {
            return "Tool diameterMm and lengthMm must be positive";
        }
        if j_get(row,"reverse") && j_kind(j_get(row,"reverse"))!=5 {return "reverse must be boolean";}
        if j_get(row,"offsetMm") {cg_number(j_get(row,"offsetMm"));if cg_error {cg_error=0;return "Invalid axial offsetMm";}}
        return 0;
    }
    if j_get(row,"exclude") && !cm_req_names(j_get(row,"exclude")) {return "Expected distinct names in exclude";}
    if m_eq(kind,"ground") {
        if !cm_geo_dimension(row,"minClearanceMm",1,0) {return "Expected non-negative minClearanceMm";}
        if j_get(row,"targets") && !cm_req_names(j_get(row,"targets")) {return "Expected distinct names in targets";}
        if j_get(row,"groundZMm") {cg_number(j_get(row,"groundZMm"));if cg_error {cg_error=0;return "Invalid groundZMm";}}
        return 0;
    }
    if m_eq(kind,"insertion") || m_eq(kind,"removal") {
        let v=m_take(24);
        if !m_len(j_string(row,"target")) || !cm_motion_read_vec3(j_get(row,"offsetMm"),v)
            || (!load64(v) && !load64(v+8) && !load64(v+16)) {return "Expected a target and a nonzero offsetMm triple";}
        if j_get(row,"waypointsMm") && !cm_geo_access_points(row) {
            return "Expected 1 to 32 waypointsMm triples with no zero-length segments";
        }
        if !cm_geo_dimension(row,"minClearanceMm",0,0) {return "Invalid minClearanceMm";}
        if j_get(row,"movesWith") && !cm_req_names(j_get(row,"movesWith")) {return "Expected distinct names in movesWith";}
        return 0;
    }
    return m_cat("Unknown mechanical check type ",kind);
}

fn cm_geo_validate_checks(checks) {
    if !checks {return 0;}
    if j_kind(checks)!=3 {return "Expected an array of mechanical checks";}
    let seen=j_object();let row=pc_first(checks);
    while row {
        let id=j_string(row,"id");
        if !m_len(id) || j_get(seen,id) {return "Mechanical checks need unique nonempty IDs";}
        j_add(seen,id,j_number(1));
        let problem=cm_geo_validate_check(row);
        if problem {return m_cat(id,m_cat(" - ",problem));}
        row=load64(row+24);
    }
    return 0;
}

fn cm_geo_validate_policy(rule) {
    if (j_get(rule,"sweepJoints") && j_kind(j_get(rule,"sweepJoints"))!=5)
        || (j_get(rule,"requireJointSpecs") && j_kind(j_get(rule,"requireJointSpecs"))!=5) {
        return "sweepJoints and requireJointSpecs must be boolean";
    }
    let cables=j_get(rule,"minCableConnections");
    if cables && (j_kind(cables)!=1 || j_value(cables)<0) {return "Expected a non-negative minCableConnections integer";}
    if !cm_geo_dimension(rule,"minClearanceMm",0,0) || !cm_geo_dimension(rule,"toleranceMm",0,0) {
        return "Expected non-negative minClearanceMm and toleranceMm";
    }
    if j_get(rule,"animation") && !m_len(j_string(rule,"animation")) {return "Expected an animation name or ID";}
    if !cm_geo_valid_samples(rule) {return "Expected 2 to 4096 samples";}
    if j_get(rule,"samples") && !j_get(rule,"animation") && !j_value(j_get(rule,"sweepJoints")) {
        return "samples requires sweepJoints or animation";
    }
    return cm_geo_validate_checks(j_get(rule,"checks"));
}
