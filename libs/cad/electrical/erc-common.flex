// Electrical records are ordinary JSON trees. Never attach a source node to a
// report: j_add owns the node's sibling links. Index pointers stay private.
import "../studio/pcad-hierarchy.flex";

fn er_first(list) {
    if j_kind(list)==3 {return load64(list+16);}
    return 0;
}
fn er_list(o,key) {return er_first(pc_list(o,key,65536));}
fn er_key(a,b) {return m_cat(m_int(m_len(a)),m_cat(":",m_cat(a,b)));}
fn er_text(row,key) {
    if j_get(row,key) && j_kind(j_get(row,key))!=2 {
        cg_fail(m_cat("Expected electrical text: ",key));return "";
    }
    return j_string(row,key);
}
fn er_flag(row,key) {
    let v=j_get(row,key);
    if v && j_kind(v)!=5 {return cg_fail(m_cat("Expected an electrical boolean: ",key));}
    return j_value(v);
}
fn er_integer(row,key,lo,hi) {
    let field=j_get(row,key);
    if !field {return 0;}
    let v=j_value(field);
    if j_kind(field)!=1 || v<lo || v>hi {return cg_fail(m_cat("Invalid electrical integer: ",key));}
    return v;
}
fn er_report() {
    return j_parse("{\"status\":\"passed\",\"errorCount\":0,\"warningCount\":0,\"issues\":[]}");
}
fn er_issue(report,severity,code,message,cid,pid,nid) {
    if m_eq(severity,"ignore") {return 0;}
    let warn=m_eq(severity,"warning");
    let row=j_object();cg_j_text(row,"severity",severity);cg_j_text(row,"code",code);cg_j_text(row,"message",message);
    if m_len(cid) {cg_j_text(row,"componentId",cid);}
    if m_len(pid) {cg_j_text(row,"pinId",pid);}
    if m_len(nid) {cg_j_text(row,"netId",nid);}
    let field="errorCount";if warn {field="warningCount";}
    cg_j_int(report,field,j_integer(report,field)+1);
    let status="warnings";if j_integer(report,"errorCount") {status="errors";}
    cg_j_text(report,"status",status);
    j_add(j_get(report,"issues"),0,row);
    if j_integer(report,"errorCount")+j_integer(report,"warningCount")>=16384 {
        cg_fail("Electrical review exceeded the diagnostic budget");
    }
    return row;
}
fn er_failure(report) {
    if cg_error {
        cg_j_text(report,"error",cg_error);
        er_issue(report,"error","invalid_electrical_model",cg_error,0,0,0);
    }
    return report;
}
fn er_pin(component,id) {return pc_pin_identity(component,id);}
fn er_nc(pin) {return er_flag(pin,"no_connect") || m_eq(j_string(pin,"role"),"no_connect");}
fn er_index(rows,key,report,code) {
    let index=j_object();let row=er_first(rows);
    while row && !cg_error {
        let id=j_string(row,key);
        if !m_len(id) {
            er_issue(report,"error","missing_identity",m_cat("Missing identity for ",key),j_string(row,"id"),0,0);
        }else if j_get(index,id) {
            er_issue(report,"error",code,m_cat("Duplicate identity: ",id),j_string(row,"id"),0,0);
        }else {cg_j_int(index,id,row);}
        row=load64(row+24);
    }
    return index;
}
fn er_string_list_has(list,term) {
    let item=er_first(list);
    while item {
        if j_kind(item)==2 && m_eq(j_value(item),term) {return 1;}
        item=load64(item+24);
    }
    return 0;
}

// Bind a private evaluation copy. A local pin may have a different ID from
// its library pin. A footprint's pad list is expressed in library IDs.
fn er_library_defaults(e) {
    if !j_get(e,"component_definitions") {return e;}
    let c=er_first(j_get(e,"components"));
    let fields=j_parse("[\"role\",\"no_connect\",\"voltage_mv\",\"current_ma\",\"min_mv\",\"max_mv\",\"max_current_ma\",\"max_power_mw\",\"vih_mv\",\"vil_mv\",\"voh_mv\",\"vol_mv\"]");
    while c && !cg_error {
        let def=pl_pinned(e,c);
        if def {
            let map=er_first(j_get(j_get(c,"definition"),"pins"));let ids=j_object();
            while map && !cg_error {
                let local=j_string(map,"pin_id");let original=j_string(map,"definition_pin_id");
                let pin=er_pin(c,local);let base=er_pin(def,original);
                if !pin || !base {return cg_fail("Unresolved pin in component definition");}
                cg_j_text(ids,original,local);
                let key=er_first(fields);
                while key {
                    let k=j_value(key);
                    if !j_get(pin,k) && j_get(base,k) {j_add(pin,k,cg_json_copy(j_get(base,k)));}
                    key=load64(key+24);
                }
                map=load64(map+24);
            }
            let footprint=j_get(def,"footprint");
            if footprint && !j_get(c,"footprint") {
                let fp=cg_json_copy(footprint);let slot=er_first(j_get(fp,"pad_pins"));
                while slot {
                    if j_kind(slot)==2 {store64(slot+8,j_string(ids,j_value(slot)));}
                    slot=load64(slot+24);
                }
                j_add(c,"footprint",fp);
            }
        }
        c=load64(c+24);
    }
    return e;
}
fn er_resolved(electrical) {
    if !j_get(electrical,"modules") && !j_get(electrical,"component_definitions") {return electrical;}
    let project=j_object();j_add(project,"electrical",cg_json_copy(electrical));
    let resolved=pcad_resolve(project);if !resolved {return 0;}
    return er_library_defaults(j_get(resolved,"electrical"));
}
