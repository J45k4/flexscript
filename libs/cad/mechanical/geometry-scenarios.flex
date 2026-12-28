// Runtime state stays in the parent arena. Only numeric observations are
// carried across scratch frames. Each record contains rule, result, two
// body indices (or a ground selection mask), min, max, failed, observations,
// and a count of intervals with relative motion.
fn cm_extra_error(issues,rec,code,msg,a,b) {
    let o=cm_mrc_add_issue(issues,"error",code,msg,"",a,b);
    cg_j_text(o,"checkId",j_string(load64(rec),"id"));
    store64(rec+48,1);
    return o;
}

fn cm_extra_observe(rec,gap) {
    if !load64(rec+56) || gap<load64(rec+32) {store64(rec+32,gap);}
    if !load64(rec+56) || gap>load64(rec+40) {store64(rec+40,gap);}
    store64(rec+56,load64(rec+56)+1);
    return 0;
}

fn cm_extra_number(rule,key) {
    let v=j_get(rule,key);if v {return cg_number(v);}
    return 0;
}

fn cm_extra_drives(rule,data) {
    let drives=cg_array();let d=pc_first(j_get(rule,"drives"));
    while d {
        let key=j_string(d,"mate");let mate=cm_sweep_mate(data,key);if !mate {return 0;}
        let kind=j_string(mate,"type");let mid=j_string(mate,"id");
        if !m_eq(kind,"prismatic") && !m_eq(kind,"revolute") {
            return cg_fail(m_cat("Missing or unavailable drive ",key));
        }
        let i=0;
        while i<cg_count(drives) {
            if m_eq(load64(cg_at(drives,i)),mid) {return cg_fail(m_cat("Repeated drive ",key));}
            i=i+1;
        }
        let lo=cg_number(j_get(d,"from"));let hi=cg_number(j_get(d,"to"));let limits=m_take(16);
        if j_get(mate,"limits") && (!cm_motion_mate_limits(mate,limits)
            || lo<load64(limits) || hi<load64(limits) || lo>load64(limits+8) || hi>load64(limits+8)) {
            return cg_fail(m_cat("Motion exceeds joint limits of ",key));
        }
        let range=j_get(pc_mate_servo(data,mid),"commandRange");
        if range {
            let low=cg_number(j_get(range,"minDeg"));let high=cg_number(j_get(range,"maxDeg"));
            if cg_error || lo<low || hi<low || lo>high || hi>high {return cg_fail(m_cat("Motion exceeds command range of ",key));}
        }
        cg_push(drives,cg_v(mid,lo,hi));d=load64(d+24);
    }
    return drives;
}

fn cm_extra_resolve(rule,rec,data,mech,asm_id,poses,bodies,issues) {
    let kind=j_string(rule,"type");let result=load64(rec+8);
    if m_eq(kind,"clearance") || m_eq(kind,"pinch") {
        let a=cm_access_named(data,bodies,j_string(rule,"a"));
        let b=cm_access_named(data,bodies,j_string(rule,"b"));
        if a<0 || b<0 || a==b {return cg_fail("Expected two different solid occurrences");}
        store64(rec+16,a);store64(rec+24,b);
    }else if m_eq(kind,"ground") {
        let n=cg_count(bodies);let mask=m_take(n);cad_clear_bytes(mask,n);
        let selected=j_get(rule,"targets");
        if !cm_access_mark(data,bodies,mask,selected,1)
            || !cm_access_mark(data,bodies,mask,j_get(rule,"exclude"),2) {return 0;}
        let i=0;let count=0;
        while i<n {
            let include=load8(mask+i)==1 || (!selected && !load8(mask+i));
            store8(mask+i,include);count=count+include;i=i+1;
        }
        if !count {return cg_fail("Ground check has no participating solids");}
        store64(rec+16,mask);cg_j_int(result,"bodyCount",count);
    }else if m_eq(kind,"motion") {
        let drives=cm_extra_drives(rule,data);if !drives || cg_error {return 0;}
        store64(rec+16,drives);
    }else if m_eq(kind,"toolAccess") {
        return cm_tool_check(rule,result,mech,asm_id,data,poses,bodies,issues);
    }else if m_eq(kind,"assemblyPath") {
        return cm_assembly_path(rule,result,data,bodies,issues);
    }else if m_eq(kind,"bearingFit") {
        return cm_bearing_fit(rule,result,data,bodies,issues);
    }else {
        return cm_access_path(rule,result,data,bodies,issues);
    }
    return 1;
}

fn cm_extra_prepare(plan,rules,mech,asm_id,data,poses,issues,res) {
    let checks=j_get(rules,"checks");let records=load64(plan+32);let bodies=load64(plan);
    let list=j_array();j_add(res,"checks",list);
    let problem=cm_geo_validate_checks(checks);
    if problem {
        cm_mrc_add_issue(issues,"error","invalid_geometry_rule",problem,"","","");
        return 0;
    }
    let rule=pc_first(checks);
    while rule {
        cg_begin();
        let rec=m_take(72);cad_clear_bytes(rec,72);let result=j_object();
        store64(rec,rule);store64(rec+8,result);
        cg_j_text(result,"id",j_string(rule,"id"));cg_j_text(result,"type",j_string(rule,"type"));
        j_add(list,0,result);cg_push(records,rec);
        let ok=cm_extra_resolve(rule,rec,data,mech,asm_id,poses,bodies,issues);
        if cg_error {
            cm_extra_error(issues,rec,"invalid_geometry_rule",cg_error,"","");
            if m_eq(j_string(rule,"type"),"motion") {store64(plan+56,load64(plan+56)+1);}
            cg_begin();
        }else if !ok {store64(rec+48,1);}
        rule=load64(rule+24);
    }
    return 1;
}

fn cm_extra_motion(plan,data,mech,asm_id,issues,hits,totals) {
    let records=load64(plan+32);let i=0;let source=0;
    while i<cg_count(records) {
        let rec=cg_at(records,i);let rule=load64(rec);let result=load64(rec+8);
        if !load64(rec+48) && m_eq(j_string(rule,"type"),"motion") {
            if !source {source=j_encode(data);}
            let desc=cg_v(j_string(rule,"id"),"progress",0);
            let start=load64(totals+8);let before=load64(issues+40);let hit=load64(hits+40);
            let saved=load64(plan+8);
            store64(plan+8,cm_geo_flags(cg_count(load64(plan)),saved));
            cm_sweep_run(source,mech,asm_id,plan,desc,load64(rec+16),j_integer(rule,"samples"),issues,hits,totals);
            store64(plan+8,saved);
            cg_j_int(result,"samples",load64(totals+8)-start);
            let problem=pc_first(issues);if before {problem=load64(before+24);}
            if problem {store64(rec+48,1);}
            while problem {
                if !j_get(problem,"checkId") {cg_j_text(problem,"checkId",load64(desc));}
                cg_j_text(problem,"motionId",load64(desc));problem=load64(problem+24);
            }
            if hit {hit=load64(hit+24);}else {hit=pc_first(hits);}
            while hit {cg_j_text(hit,"motionId",load64(desc));hit=load64(hit+24);}
        }
        i=i+1;
    }
    return 1;
}

fn cm_extra_ground(rec,body,gap,label,issues) {
    cm_extra_observe(rec,gap);
    let rule=load64(rec);let minimum=cg_number(j_get(rule,"minClearanceMm"));
    if gap<minimum && !load64(rec+48) {
        let name=load64(body+8);
        let msg=m_cat(name,m_cat(" is below the required ground clearance at ",label));
        let issue=cm_extra_error(issues,rec,"ground_clearance",msg,name,"");
        cg_j_text(issue,"pose",label);j_add(issue,"gapMm",cg_json_number(gap));
        j_add(issue,"minClearanceMm",cg_json_number(minimum));
    }
    return 1;
}

fn cm_extra_pair(rec,a,b,gap,label,issues) {
    cm_extra_observe(rec,gap);
    let rule=load64(rec);
    if m_eq(j_string(rule,"type"),"clearance") {
        let minimum=cg_number(j_get(rule,"minClearanceMm"));
        let stack=cm_extra_number(rule,"toleranceAMm")+cm_extra_number(rule,"toleranceBMm");
        if gap<minimum+stack && !load64(rec+48) {
            let issue=cm_geo_gap_issue(a,b,label,issues,gap,minimum,stack);
            cg_j_text(issue,"checkId",j_string(rule,"id"));store64(rec+48,1);
        }
    }
    return 1;
}

fn cm_extra_frame(plan,bodies,label,issues) {
    let records=load64(plan+32);let i=0;
    while i<cg_count(records) {
        let rec=cg_at(records,i);let rule=load64(rec);let kind=j_string(rule,"type");
        if !load64(rec+48) || load64(rec+56) {
            if m_eq(kind,"ground") {
                let ground=cm_extra_number(rule,"groundZMm");let mask=load64(rec+16);
                let j=0;let closest=0;
                while j<cg_count(bodies) {
                    let body=cg_at(bodies,j);
                    if load8(mask+j) && (!closest || load64(body+80)<load64(closest+80)) {closest=body;}
                    j=j+1;
                }
                if closest {cm_extra_ground(rec,closest,load64(closest+80)-ground,label,issues);}
            }else if m_eq(kind,"clearance") || m_eq(kind,"pinch") {
                let source=bodies;
                if cm_geo_rigid(plan,load64(rec+16),load64(rec+24)) {source=load64(plan);}
                let a=cg_at(source,load64(rec+16));let b=cg_at(source,load64(rec+24));
                cm_extra_pair(rec,a,b,cm_geo_gap(a,b,1000000000000),label,issues);
            }
        }
        i=i+1;
    }
    return 0;
}

fn cm_extra_ground_search(path,lo,hi,limit,evidence) {
    if hi-lo<2 || load64(evidence+16)>=CM_PATH_MAX_PROBES {return -1;}
    let mark=m_mark();let mid=(lo+hi)/2;let b=cm_path_pose(path,mid);
    if !b {m_reset(mark);return -1;}
    let z=load64(b+80);cm_path_release(path,b);m_reset(mark);
    store64(evidence+16,load64(evidence+16)+1);
    if z<limit {store64(evidence,mid);store64(evidence+8,z);return 1;}
    let reach=cm_path_bound(load64(path+40),hi-mid);
    if z>=limit+reach || reach<=500 {return 0;}
    let result=cm_extra_ground_search(path,lo,mid,limit,evidence);
    if result {return result;}
    return cm_extra_ground_search(path,mid,hi,limit,evidence);
}

// A pinch can open and close between two narrow endpoint gaps. A distance
// plus the remaining relative travel bounds every larger gap in the interval.
fn cm_extra_open_search(a,b,lo,hi,limit,evidence) {
    if hi-lo<2 || load64(evidence+16)>=CM_PATH_MAX_PROBES {return -1;}
    let mid=(lo+hi)/2;let mark=m_mark();
    let aa=cm_path_pose(a,mid);let bb=cm_path_pose(b,mid);let gap=-1;
    if aa && bb {gap=cm_geo_gap(aa,bb,1000000000000);}
    cm_path_release(a,aa);cm_path_release(b,bb);m_reset(mark);
    if gap<0 {return -1;}
    store64(evidence+16,load64(evidence+16)+1);
    if gap>=limit {store64(evidence,mid);store64(evidence+8,gap);return 1;}
    let reach=cm_path_bound(load64(a+16)+load64(b+16),hi-mid);
    if gap+reach<limit || reach<=500 {return 0;}
    let result=cm_extra_open_search(a,b,lo,mid,limit,evidence);
    if result {return result;}
    return cm_extra_open_search(a,b,mid,hi,limit,evidence);
}

fn cm_extra_interval(plan,paths,desc,from,to,issues) {
    let records=load64(plan+32);let i=0;
    while i<cg_count(records) {
        let rec=cg_at(records,i);let rule=load64(rec);let kind=j_string(rule,"type");
        let minimum=cm_extra_number(rule,"minClearanceMm");let failed=0;
        if !load64(rec+48) {
            if m_eq(kind,"ground") {
                let ground=cm_extra_number(rule,"groundZMm");let mask=load64(rec+16);
                let j=0;
                while j<cg_count(paths) && !load64(rec+48) && !failed {
                    let path=cg_at(paths,j);let body=load64(path);
                    if load8(mask+j) && load64(path+40) && load64(body+80)-load64(path+40)<ground+minimum {
                        let evidence=cg_v(0,0,0);
                        let found=cm_extra_ground_search(path,0,CM_PATH_ONE,ground+minimum,evidence);
                        store64(plan+40,load64(plan+40)+load64(evidence+16));
                        if found<0 {failed=1;}
                        else if found {
                            cm_extra_ground(rec,body,load64(evidence+8)-ground,cm_path_label(desc,from,to,load64(evidence)),issues);
                        }
                    }
                    j=j+1;
                }
            }else if m_eq(kind,"clearance") || m_eq(kind,"pinch") {
                let wa=cg_at(paths,load64(rec+16));let wb=cg_at(paths,load64(rec+24));
                let a=cm_path_relative(wa,wb);let b=cm_path_relative(wb,wa);
                let limit=minimum+cm_extra_number(rule,"toleranceAMm")+cm_extra_number(rule,"toleranceBMm");
                if m_eq(kind,"pinch") {limit=cg_number(j_get(rule,"minGapMm"));}
                if !cm_path_same(a,b) {
                    store64(rec+64,load64(rec+64)+1);
                    let need_open=m_eq(kind,"pinch") && load64(rec+40)<limit;
                    if need_open || (load64(rec+32)>=limit && cm_path_candidate(a,b,limit)) {
                        let evidence=cg_v(0,0,0);
                        let found=0;
                        if need_open {found=cm_extra_open_search(a,b,0,CM_PATH_ONE,limit,evidence);}
                        else {found=cm_path_search(a,b,0,CM_PATH_ONE,limit,evidence);}
                        store64(plan+40,load64(plan+40)+load64(evidence+16));
                        if found<0 {failed=1;}
                        else if found {
                            cm_extra_pair(rec,load64(a),load64(b),load64(evidence+8),cm_path_label(desc,from,to,load64(evidence)),issues);
                        }
                    }
                }
            }
        }
        if failed {
            cm_extra_error(issues,rec,"sweep_unverified","Cannot resolve the required clearance interval","","");
            store64(plan+56,load64(plan+56)+1);
        }
        i=i+1;
    }
    return 0;
}

fn cm_extra_finish(plan,issues) {
    let records=load64(plan+32);let i=0;let bodies=load64(plan);
    while i<cg_count(records) {
        let rec=cg_at(records,i);let rule=load64(rec);let result=load64(rec+8);
        if load64(rec+56) {
            j_add(result,"minObservedMm",cg_json_number(load64(rec+32)));
            if m_eq(j_string(rule,"type"),"clearance") {
                let stack=cm_extra_number(rule,"toleranceAMm")+cm_extra_number(rule,"toleranceBMm");
                j_add(result,"worstCaseGapMm",cg_json_number(load64(rec+32)-stack));
            }
            if m_eq(j_string(rule,"type"),"pinch") {
                let limit=cg_number(j_get(rule,"minGapMm"));
                let a=load64(cg_at(bodies,load64(rec+16))+8);let b=load64(cg_at(bodies,load64(rec+24))+8);
                j_add(result,"maxObservedMm",cg_json_number(load64(rec+40)));
                if !load64(rec+64) {
                    cm_extra_error(issues,rec,"pinch_unverified","Sweep a motion that changes the relative position of the pair",a,b);
                }else if load64(rec+32)<limit && load64(rec+40)>=limit {
                    let issue=cm_extra_error(issues,rec,"pinch_risk",m_cat(a,m_cat(" closes the specified gap to ",b)),a,b);
                    j_add(issue,"gapMm",cg_json_number(load64(rec+32)));
                    j_add(issue,"openGapMm",cg_json_number(load64(rec+40)));
                    j_add(issue,"minGapMm",cg_json_number(limit));
                }
            }
        }
        let status="passed";if load64(rec+48) {status="failed";}
        cg_j_text(result,"status",status);i=i+1;
    }
    return 1;
}
