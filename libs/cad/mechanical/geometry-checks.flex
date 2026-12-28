// One byte per unordered pair. Connections are resolved once, outside the
// O(n^2) frame loop. Keep the first witness for each defect, even on return
// strokes. A clearance failure must never suppress a later collision.
global CM_GEO_EXEMPT=1;
global CM_GEO_CONTACT=2;
global CM_GEO_SMALL_GAP=4;
global CM_GEO_HIT=8;
global CM_GEO_FASTEN=16;
global CM_GEO_HOME_SEEN=32;
global CM_GEO_HOME_HIT=64;
global CM_GEO_HOME_ZERO=128;

// Physical clearance is a surface distance, not a bounding-box gap. AABB tests
// below only discard pairs that cannot violate the rule. All lengths are nm.
fn cm_geo_overlap(a,b,tol) {
    return cm_col_mesh_pair_overlap_xform(a,0,a+64,b,0,b+64,tol);
}

fn cm_geo_near(a,b,margin) {
    return load64(a+88)+margin>load64(b+64) && load64(b+88)+margin>load64(a+64)
        && load64(a+96)+margin>load64(b+72) && load64(b+96)+margin>load64(a+72)
        && load64(a+104)+margin>load64(b+80) && load64(b+104)+margin>load64(a+80);
}

fn cm_geo_gap(a,b,limit) {
    if !cm_geo_near(a,b,limit) {return limit;}
    if cm_geo_overlap(a,b,0) {return 0;}
    return cm_geo_surface_gap(a,b,limit);
}

fn cm_geo_surface_gap(a,b,limit) {
    return cm_col_surface_distance_nm(load64(a+16),load64(a+32),load64(a+48),
        load64(b+16),load64(b+32),load64(b+48),limit,0);
}

fn cm_geo_index(bodies,id) {
    let i=0;
    while i<cg_count(bodies) {
        if m_eq(load64(cg_at(bodies,i)),id) {return i;}
        i=i+1;
    }
    return -1;
}

fn cm_geo_pair(plan,i,j) {
    let rows=load64(plan+8);
    if i>j {return load64(rows+j*8)+i-j-1;}
    return load64(rows+i*8)+j-i-1;
}

// Each independently named motion gets its own witnesses, even if a
// previous motion already exposed the same pair. Preserve pair policy.
fn cm_geo_flags(n,source) {
    let rows=m_take(n*8);let i=0;
    while i<n {
        let row=m_take(n-i);store64(rows+i*8,row);
        if source {
            let old=load64(source+i*8);let j=0;
            while j<n-i-1 {
                store8(row+j,load8(old+j)&(CM_GEO_EXEMPT|CM_GEO_CONTACT|CM_GEO_FASTEN));
                j=j+1;
            }
        }else {cad_clear_bytes(row,n-i);}
        i=i+1;
    }
    return rows;
}

// A rigidly attached pair retains its home separation. Measuring two
// independently rounded world transforms can turn an exact fit at the
// specified limit into a false failure. Keep the actual home measurement
// for those pairs, except across connector frames animated by a clip.
fn cm_geo_group_root(groups,i) {
    while load64(groups+i*8)!=i {i=load64(groups+i*8);}
    return i;
}

fn cm_geo_fixed_groups(plan,data,edited) {
    if !data {return 0;}
    let bodies=load64(plan);let n=cg_count(bodies);let groups=m_take(n*8);let i=0;
    while i<n {store64(groups+i*8,i);i=i+1;}
    let mate=pc_first(j_get(data,"mates"));
    while mate {
        if m_eq(j_string(mate,"type"),"fasten") && !j_value(j_get(mate,"suppressed")) {
            let left=j_get(mate,"a");let right=j_get(mate,"b");
            let a=cm_geo_index(bodies,j_string(left,"instanceId"));
            let b=cm_geo_index(bodies,j_string(right,"instanceId"));
            if a>=0 && b>=0 && a!=b {
                if !edited {store8(cm_geo_pair(plan,a,b),CM_GEO_FASTEN);}
                if !edited || (!j_get(edited,j_string(left,"connectorId")) && !j_get(edited,j_string(right,"connectorId"))) {
                    store64(groups+cm_geo_group_root(groups,b)*8,cm_geo_group_root(groups,a));
                }
            }
        }
        mate=load64(mate+24);
    }
    i=0;
    while i<n {store64(groups+i*8,cm_geo_group_root(groups,i));i=i+1;}
    return groups;
}

fn cm_geo_rigid(plan,i,j) {
    let groups=load64(plan+64);
    return groups && load64(groups+i*8)==load64(groups+j*8);
}

// Plan layout: home bodies, triangular flags, nominal clearance, per-side
// tolerance, extra checks, probes, intervals, unresolved paths, rigid groups,
// installed screw/pilot contacts.
fn cm_geo_plan(bodies,mech,asm_id,rules,data) {
    let plan=m_take(80);cad_clear_bytes(plan,80);
    let rows=cm_geo_flags(cg_count(bodies),0);
    store64(plan,bodies);store64(plan+8,rows);store64(plan+32,cg_array());
    if j_get(rules,"minClearanceMm") {store64(plan+16,cg_number(j_get(rules,"minClearanceMm")));}
    if j_get(rules,"toleranceMm") {store64(plan+24,cg_number(j_get(rules,"toleranceMm")));}
    store64(plan+64,cm_geo_fixed_groups(plan,data,0));
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if m_eq(j_string(c,"assemblyId"),asm_id) || !m_len(j_string(c,"assemblyId")) {
            let a=cm_geo_index(bodies,j_string(j_get(c,"a"),"instanceId"));
            let b=cm_geo_index(bodies,j_string(j_get(c,"b"),"instanceId"));
            if a>=0 && b>=0 && a!=b {
                let key=cm_geo_pair(plan,a,b);let kind=j_string(c,"kind");
                // Mating surfaces have their own seating and pivot checks.
                let seated=m_eq(kind,"bolted") || m_eq(kind,"revolute_joint") || m_eq(kind,"prismatic_joint");
                if cm_mrc_rule_bool(c,"allowContact",seated) {store8(key,load8(key)|CM_GEO_CONTACT);}
                else if j_get(c,"allowContact") {store8(key,load8(key)&(255-CM_GEO_FASTEN));}
                if j_value(j_get(c,"allowOverlap")) && !m_eq(kind,"thread_engagement") {store8(key,load8(key)|CM_GEO_EXEMPT);}
            }
        }
        c=load64(c+24);
    }
    return plan;
}

fn cm_geo_collision(a,b,label,issues,hits) {
    let na=load64(a+8);let nb=load64(b+8);
    let vec=m_take(24);let depth=cm_mrc_aabb_overlap_nm(a,b,vec);
    let message=m_buffer();
    m_text(message,"3D mesh collision (");m_text(message,label);m_text(message,"): ");
    m_text(message,na);m_text(message," intersects ");m_text(message,nb);
    m_text(message," (box overlap ");m_text(message,cm_mrc_fmt_mm(depth));m_text(message,")");
    let issue=cm_mrc_add_issue(issues,"error","mesh_collision",m_data(message),"",na,nb);
    let row=j_object();cg_j_text(row,"instanceA",na);cg_j_text(row,"instanceB",nb);
    let i=0;
    while i<2 {
        let o=issue;if i {o=row;}
        cg_j_text(o,"pose",label);j_add(o,"overlapMm",cg_json_number(depth));
        j_add(o,"overlapBoxMm",cad_mm_vector(load64(vec),load64(vec+8),load64(vec+16)));
        i=i+1;
    }
    j_add(hits,0,row);
    return issue;
}

// Preserve the two-place display for ordinary dimensions. Extra digits
// distinguish near-threshold failures and running fits from actual contact.
fn cm_geo_gap_text(nm) {
    if !(nm%10000) {return cm_mrc_fmt_mm(nm);}
    let value=j_encode(cg_json_number(nm));let n=m_len(value);
    while n>0 && load8(value+n-1)==48 {n=n-1;}
    return m_cat(m_slice(value,n)," mm");
}

fn cm_geo_gap_issue(a,b,label,issues,gap,minimum,stack) {
    let na=load64(a+8);let nb=load64(b+8);
    let code="insufficient_clearance";if gap>=minimum {code="tolerance_clearance";}
    let message=m_buffer();m_text(message,na);m_text(message," / ");m_text(message,nb);
    m_text(message," at ");m_text(message,label);m_text(message," have ");
    m_text(message,cm_geo_gap_text(gap));m_text(message," clearance, need ");
    m_text(message,cm_geo_gap_text(minimum+stack));
    if stack {m_text(message," including tolerances");}
    let issue=cm_mrc_add_issue(issues,"error",code,m_data(message),"",na,nb);
    cg_j_text(issue,"pose",label);j_add(issue,"gapMm",cg_json_number(gap));
    j_add(issue,"minClearanceMm",cg_json_number(minimum));
    j_add(issue,"toleranceStackMm",cg_json_number(stack));
    j_add(issue,"worstCaseGapMm",cg_json_number(gap-stack));
    return issue;
}

// The timeline needs a hit count and smallest measured gap at every pose.
// When both bodies retain their original meshes, an earlier overlap test
// is still valid. Reuse zero gaps directly and recompute positive gaps only
// when they could improve the minimum in this frame.
fn cm_geo_visit(key,a,b,label,issues,hits,home,stats,minimum,stack) {
    let flags=load8(key);
    if flags&CM_GEO_EXEMPT {return 0;}
    if !stats && (flags&CM_GEO_HIT) {return 1;}
    let limit=minimum+stack;let search=limit;
    if stats && load64(stats)>search && !(flags&CM_GEO_CONTACT) {search=load64(stats);}
    if !cm_geo_near(a,b,search) {return 1;}
    if stats && home && (flags&CM_GEO_HOME_SEEN) {
        if flags&CM_GEO_HOME_HIT {store64(stats+8,load64(stats+8)+1);store64(stats,0);return 1;}
        if flags&CM_GEO_HOME_ZERO {store64(stats,0);return 1;}
        if !load64(stats) || (flags&CM_GEO_CONTACT) {return 1;}
    }else {
        if home && stats {flags=flags|CM_GEO_HOME_SEEN;store8(key,flags);}
        if cm_geo_overlap(a,b,CM_PATH_TOL) {
            if stats {store64(stats,0);store64(stats+8,load64(stats+8)+1);}
            if !(flags&CM_GEO_HIT) {cm_geo_collision(a,b,label,issues,hits);}
            if home && stats {flags=flags|CM_GEO_HOME_HIT;}
            store8(key,flags|CM_GEO_HIT);
            return 1;
        }
    }
    if !search || (flags&CM_GEO_CONTACT) || (!stats && (flags&CM_GEO_SMALL_GAP)) {return 1;}
    // Only shallow box overlaps could have been rejected by the collision
    // tolerance. All other pairs have already had their solid test above.
    let gap=0;
    if cm_geo_near(a,b,-CM_PATH_TOL) || !cm_geo_overlap(a,b,0) {
        gap=cm_geo_surface_gap(a,b,search);
    }
    if home && !gap && (flags&CM_GEO_FASTEN) {store8(key,flags|CM_GEO_CONTACT);return 1;}
    if stats && gap<load64(stats) {store64(stats,gap);}
    if home && stats && !gap {flags=flags|CM_GEO_HOME_ZERO;}
    if gap<limit && !(flags&CM_GEO_SMALL_GAP) {
        cm_geo_gap_issue(a,b,label,issues,gap,minimum,stack);
        flags=flags|CM_GEO_SMALL_GAP;
    }
    store8(key,flags);
    return 1;
}

// A full frame can amortize a parallel AABB test. A sparse motion pass
// already visits only moving bodies, so keep that shortcut in auto mode.
fn cm_geo_masks(bodies,home,stats,limit) {
    if !home && !stats && cg_compute_mode!=2 {return 0;}
    let n=cg_count(bodies);let job=cg_pair_job(n,1);
    if !job {return 0;}
    if stats && load64(stats)>limit {limit=load64(stats);}
    let i=0;
    while i<n {
        let body=cg_at(bodies,i);
        cg_compute_copy(load64(job)+i*48,body+64,48);i=i+1;
    }
    return cg_pair_run(job,n,1,limit);
}

fn cm_geo_frame(plan,bodies,poses,label,issues,hits,home,stats) {
    let n=cg_count(bodies);let i=0;let pairs=0;let base=load64(plan);
    let threads=load64(plan+72);
    let minimum=load64(plan+16);let stack=load64(plan+24)*2;
    let all=home || stats;
    let masks=cm_geo_masks(bodies,home,stats,minimum+stack);
    while i<n {
        let current=cg_at(bodies,i);
        // Most sweeps move only a few of the assembly's occurrences.
        // Unchanged pairs were already covered by the static pass.
        if load64(current+56) && (all || current!=cg_at(base,i)) {
            let j=0;if all {j=i+1;}
            while j<n {
                let other=cg_at(bodies,j);
                if load64(other+56) && (j>i || (j<i && other==cg_at(base,j))) {
                    let original=home || (stats && current==cg_at(base,i) && other==cg_at(base,j));
                    let a=current;let b=other;
                    if !original && cm_geo_rigid(plan,i,j) {
                        a=cg_at(base,i);b=cg_at(base,j);original=1;
                    }
                    if j<i {let tmp=a;a=b;b=tmp;}
                    let key=cm_geo_pair(plan,i,j);
                    // A moving-box rejection cannot rule out a rigid pair at its home pose.
                    // Coaxial withdrawal must stay inside the proven stroke.
                    if threads && cm_thread_pair(threads,i,j)
                        && (original || cm_thread_stroke(threads,i,j,bodies,poses,0,0)) {
                        pairs=pairs+1;
                    }else if masks && (home || !original) && !cg_pair_bit(masks,n,0,i,j) {
                        if !(load8(key)&CM_GEO_EXEMPT) {pairs=pairs+1;}
                    }else {
                        pairs=pairs+cm_geo_visit(key,a,b,label,issues,hits,original,stats,minimum,stack);
                    }
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    cm_extra_frame(plan,bodies,label,issues);
    return pairs;
}

// A mate ID on a different pair is not evidence that these two parts are
// physically joined. Match by the two endpoints and, when present, the ID.
fn cm_geo_linked_mate(data,c,kind) {
    let a=j_string(j_get(c,"a"),"instanceId");let b=j_string(j_get(c,"b"),"instanceId");
    let id=j_string(c,"mateId");let m=pc_first(j_get(data,"mates"));let found=0;
    while m {
        if m_eq(j_string(m,"type"),kind) && (!m_len(id) || m_eq(id,j_string(m,"id")))
            && !j_value(j_get(m,"suppressed")) {
            let ma=j_string(j_get(m,"a"),"instanceId");let mb=j_string(j_get(m,"b"),"instanceId");
            if (m_eq(a,ma) && m_eq(b,mb)) || (m_eq(a,mb) && m_eq(b,ma)) {
                if found {return 0;}
                found=m;
            }
        }
        m=load64(m+24);
    }
    return found;
}

fn cm_geo_joint_connection(data,mech,asm_id,mate,kind) {
    let c=pc_first(j_get(mech,"connections"));
    while c {
        let scope=j_string(c,"assemblyId");
        if (!m_len(scope) || m_eq(scope,asm_id)) && m_eq(j_string(c,"kind"),kind)
            && cm_geo_linked_mate(data,c,j_string(mate,"type"))==mate {return c;}
        c=load64(c+24);
    }
    return 0;
}

fn cm_geo_check_guide(data,c,poses,oa,ob,wa,wb,tol,issues,name,na,nb) {
    let mate=cm_geo_linked_mate(data,c,"prismatic");
    if !mate {
        cm_mrc_add_issue(issues,"error","missing_prismatic_mate",m_cat(name," needs a matching prismatic mate"),name,na,nb);
        return 1;
    }
    let ref=j_get(mate,"a");let owner=j_string(ref,"instanceId");let frame=pc_pose_frame(pc_connector(data,ref),"position");
    let parent=cm_mrc_pose_for(poses,owner);
    if parent {frame=ca_product(parent,frame);}
    let axis=cg_v(load64(frame+16),load64(frame+40),load64(frame+64));
    let along=0;let a=0;let b=0;let i=0;
    while i<24 {
        let v=load64(axis+i);
        along=along+v*(load64(ob+i)-load64(oa+i));
        a=a+load64(wa+i)*v;b=b+load64(wb+i)*v;i=i+8;
    }
    let p=m_take(24);i=0;
    while i<24 {store64(p+i,load64(oa+i)+(along/1000000)*load64(axis+i)/1000000);i=i+8;}
    let offset=cm_mrc_dist_nm(p,ob);
    if cg_abs(a)<985000000000 || cg_abs(b)<985000000000 || offset>tol {
        let issue=cm_mrc_add_issue(issues,"error","guide_misaligned",
            m_cat(name," guide axes or transverse offset disagree with the slider"),name,na,nb);
        j_add(issue,"transverseOffsetMm",cg_json_number(offset));
        return 1;
    }
    return 0;
}

fn cm_geo_joint_coverage(data,mech,asm_id,rules,issues,res) {
    let coverage=j_object();let instances=j_get(data,"instances");let k=0;
    while k<2 {
        let kind="revolute";let flag="checkRevoluteJoints";
        if k {kind="prismatic";flag="checkPrismaticJoints";}
        let spec=m_cat(kind,"_joint");let required=cm_mrc_rule_bool(rules,flag,0);
        let count=0;let missing=j_array();let m=pc_first(j_get(data,"mates"));
        while m {
            if m_eq(j_string(m,"type"),kind) && !j_value(j_get(m,"suppressed")) {
                count=count+1;
                if !cm_geo_joint_connection(data,mech,asm_id,m,spec) {
                    let name=j_string(m,"name");if !m_len(name) {name=j_string(m,"id");}
                    j_add(missing,0,j_text(name));
                    if required {
                        let a=j_string(j_get(m,"a"),"instanceId");let b=j_string(j_get(m,"b"),"instanceId");
                        let ia=pc_find(instances,a);let ib=pc_find(instances,b);
                        if m_len(j_string(ia,"name")) {a=j_string(ia,"name");}
                        if m_len(j_string(ib,"name")) {b=j_string(ib,"name");}
                        cm_mrc_add_issue(issues,"error",m_cat("unspecified_",spec),
                            m_cat(name,m_cat(" has no matching mechanical ",spec)),name,a,b);
                    }
                }
            }
            m=load64(m+24);
        }
        let row=j_object();cg_j_int(row,"total",count);cg_j_int(row,"specified",count-cg_j_count(missing));
        j_add(row,"required",j_new(5,required));j_add(row,"missing",missing);j_add(coverage,kind,row);
        k=k+1;
    }
    j_add(res,"jointCoverage",coverage);
    let count=0;let c=pc_first(j_get(mech,"connections"));
    while c {
        let scope=j_string(c,"assemblyId");
        if (!m_len(scope) || m_eq(scope,asm_id)) && m_eq(j_string(c,"kind"),"cable") {count=count+1;}
        c=load64(c+24);
    }
    cg_j_int(res,"cableConnections",count);
    if count<j_integer(rules,"minCableConnections") {
        cm_mrc_add_issue(issues,"error","missing_cable_connections","Too few declared mechanical cable connections","","","");
    }
    return 1;
}

// Merge stronger, external acceptance criteria without modifying the design.
fn cm_geo_rules(project,policy) {
    let saved=j_get(cm_mrc_mechanical(project),"rules");let out=cm_mrc_default_rules();
    // Older projects without a declared minimum retain collision-only checks.
    cg_j_int(out,"minClearanceMm",0);
    if j_kind(saved)==4 {
        let field=load64(saved+16);
        while field {cg_j_set(out,load64(field+32),j_parse(j_encode(field)));field=load64(field+24);}
    }
    if j_value(j_get(policy,"requireJointSpecs")) {
        cg_j_set(out,"checkRevoluteJoints",j_new(5,1));
        cg_j_set(out,"checkPrismaticJoints",j_new(5,1));
    }
    if j_integer(policy,"minCableConnections")>j_integer(out,"minCableConnections") {
        cg_j_int(out,"minCableConnections",j_integer(policy,"minCableConnections"));
    }
    if j_integer(out,"minCableConnections")>0 {cg_j_set(out,"checkCables",j_new(5,1));}
    let k=0;
    while k<2 {
        let key="minClearanceMm";if k {key="toleranceMm";}
        let node=j_get(policy,key);
        if node && (!j_get(out,key) || cg_number(node)>cg_number(j_get(out,key))) {
            cg_j_set(out,key,cg_json_number(cg_number(node)));
        }
        k=k+1;
    }
    let checks=j_get(policy,"checks");
    if checks {
        let combined=j_get(out,"checks");
        if !combined {combined=j_array();j_add(out,"checks",combined);}
        // A pinned copy of an identical saved check is the same obligation.
        // A different check with the same ID must still fail validation.
        let by_id=j_object();let row=pc_first(combined);
        while row {j_add(by_id,j_string(row,"id"),j_text(j_encode(row)));row=load64(row+24);}
        row=pc_first(checks);
        while row {
            let text=j_encode(row);
            if !m_eq(j_string(by_id,j_string(row,"id")),text) {j_add(combined,0,j_parse(text));}
            row=load64(row+24);
        }
    }
    return out;
}
