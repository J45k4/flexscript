// Match named assembly members to the indexed mechanical bodies.

// Listing the model may consume an entire geometry deadline. Start each
// independent report with the time allowance of its assembly.
fn cm_assembly_report_begin(item) {
    let budget=j_string(j_get(item,"data"),"meshBudget");
    cg_begin();
    if m_eq(budget,"large") {cg_deadline=m_now()+15000;}
    else if m_eq(budget,"xl") {cg_deadline=m_now()+30000;}
    return 0;
}

fn cm_mrc_find_body(bodies,id) {
    if !bodies {return 0;}
    let i=0;let n=cg_count(bodies);
    while i<n {
        let rec=cg_at(bodies,i);
        if m_eq(load64(rec),id) {return rec;}
        i=i+1;
    }
    return 0;
}

fn cm_req_match(rows,name) {
    let found=0;let row=pc_first(rows);
    while row {
        if m_eq(j_string(row,"id"),name) || m_eq(j_string(row,"name"),name) {
            if found {return cg_fail(m_cat("Ambiguous instance ",name));}
            found=row;
        }
        row=load64(row+24);
    }
    if !found {return cg_fail(m_cat("Missing instance ",name));}
    if j_value(j_get(found,"suppressed")) {return cg_fail(m_cat("Suppressed instance ",name));}
    return found;
}

// Resolve a role to exactly one physical body in the evaluated assembly.
fn cm_req_body(data,bodies,name) {
    let inst=cm_req_match(j_get(data,"instances"),name);
    if !inst {return 0;}
    if !cm_mrc_find_body(bodies,j_string(inst,"id")) {return cg_fail(m_cat("Missing geometry for ",name));}
    return inst;
}

fn cm_req_members(data,bodies,names,group) {
    let row=pc_first(names);
    while row {
        let inst=cm_req_body(data,bodies,j_value(row));if !inst {return 0;}
        // An ID and a display name can refer to the very same occurrence.
        // A single installed item cannot satisfy two required members.
        let k=0;
        while k<cg_count(group) {
            if cg_at(group,k)==inst {return cg_fail(m_cat("Repeated instance ",j_value(row)));}
            k=k+1;
        }
        // A solver or work-budget failure must not silently shorten the
        // requested chain, motion group or list of required purchases.
        if !cg_push(group,inst) {return 0;}
        row=load64(row+24);
    }
    return 1;
}

// --- Live Command Helpers ---
fn cm_ok() {
    let o=j_object();j_add(o,"ok",j_new(5,1));return o;
}

fn cm_err(msg) {
    if !msg || !m_len(msg) {msg="Command failed";}
    let o=j_object();j_add(o,"ok",j_new(5,0));cg_j_text(o,"error",msg);return o;
}

fn cm_find_item_by_id_or_name(items,wanted) {
    if !items || !wanted || !m_len(wanted) {return 0;}
    let item=pc_first(items);
    while item {
        if m_eq(j_string(item,"id"),wanted) || m_eq(j_string(item,"name"),wanted) {return item;}
        if m_eq(j_string(item,"kind"),"folder") {
            let found=cm_find_item_by_id_or_name(j_get(item,"items"),wanted);
            if found {return found;}
        }
        item=load64(item+24);
    }
    return 0;
}

fn cm_add_bounds(out,lo,hi) {
    j_add(out,"minMm",cad_mm_vector(load64(lo),load64(lo+8),load64(lo+16)));
    j_add(out,"maxMm",cad_mm_vector(load64(hi),load64(hi+8),load64(hi+16)));
    j_add(out,"sizeMm",cad_mm_vector(load64(hi)-load64(lo),load64(hi+8)-load64(lo+8),load64(hi+16)-load64(lo+16)));
    return out;
}

// Extended live bridge helpers & operations for `--live` CLI and MCP agents.
// Kept separate from `live-bridge.flex` so transport/UI glue and CAD ops stay modular.

// --- Vector & lookup helpers ---
fn cm_vec3(arr) {
    if !arr || j_kind(arr)!=3 || cg_j_count(arr)!=3 {cg_fail("Expected [x, y, z] array");return 0;}
    let p0=pc_first(arr);let p1=load64(p0+24);let p2=load64(p1+24);
    let x=cg_number(p0);let y=cg_number(p1);let z=cg_number(p2);
    if cg_error {return 0;}
    return cg_v(x,y,z);
}

fn cm_j_remove(obj,key) {
    if j_kind(obj)!=4 {return 0;}
    // Keep the JSON tail valid when a final field (e.g. editHistory) is reattached.
    return pc_remove_field(obj,key);
}
