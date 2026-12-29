// Worst-case declared DC operating point. No inferred device data or
// automatic current sharing. Voltages are mV, currents mA, powers mW.
import "erc-common.flex";

fn er_driver(role) {return m_eq(role,"power_out") || m_eq(role,"output");}
fn er_open(role) {return m_eq(role,"open_drain") || m_eq(role,"open_collector");}
fn er_signal(role) {
    return er_driver(role) || er_open(role) || m_eq(role,"open_emitter")
        || m_eq(role,"bidirectional") || m_eq(role,"tri_state");
}
fn er_conflict(a,b) {
    if er_driver(a) && er_driver(b) {return "error";}
    if er_driver(a) && (er_open(b) || m_eq(b,"open_emitter")) {return "error";}
    if er_driver(b) && (er_open(a) || m_eq(a,"open_emitter")) {return "error";}
    if (er_open(a) && m_eq(b,"open_emitter")) || (er_open(b) && m_eq(a,"open_emitter")) {return "error";}
    if (er_driver(a) && m_eq(b,"tri_state")) || (er_driver(b) && m_eq(a,"tri_state")) {return "warning";}
    return "ignore";
}
fn er_matrix(e) {
    let matrix=j_object();let rule=er_list(e,"pin_conflicts");
    while rule && !cg_error {
        let a=j_string(rule,"a");let b=j_string(rule,"b");let severity=j_string(rule,"severity");
        if !pl_role(a) || !pl_role(b) || j_get(matrix,er_key(a,b))
            || (!m_eq(severity,"ignore") && !m_eq(severity,"error") && !m_eq(severity,"warning")) {
            return cg_fail("Pin conflict rules need distinct role pairs and error, warning or ignore");
        }
        cg_j_text(matrix,er_key(a,b),severity);cg_j_text(matrix,er_key(b,a),severity);
        rule=load64(rule+24);
    }
    return matrix;
}
fn er_compare_roles(report,matrix,roles,role,cid,pid,nid) {
    if !m_len(role) || !pl_role(role) {return 0;}
    let prior=load64(roles+16);
    while prior {
        let other=load64(prior+32);let name=er_key(role,other);
        let severity=j_string(matrix,name);
        if !m_len(severity) {severity=er_conflict(role,other);}
        if !m_eq(severity,"ignore") {
            let code="pin_conflict";if er_driver(role) && er_driver(other) {code="driver_conflict";}
            let issue=er_issue(report,severity,code,m_cat("Conflicting pin roles: ",m_cat(other,m_cat(" and ",role))),cid,pid,nid);
            cg_j_text(issue,"otherComponentId",j_string(prior,"component"));
            cg_j_text(issue,"otherPinId",j_string(prior,"pin"));
        }
        prior=load64(prior+24);
    }
    if !j_get(roles,role) {
        let first=j_object();cg_j_text(first,"component",cid);cg_j_text(first,"pin",pid);j_add(roles,role,first);
    }
    return 0;
}
fn er_ratings_valid(pin) {
    let lower=er_integer(pin,"min_mv",-1000000,1000000);
    let upper=er_integer(pin,"max_mv",-1000000,1000000);
    if j_get(pin,"min_mv") && j_get(pin,"max_mv") && lower>upper {return cg_fail("Inverted pin voltage range");}
    er_integer(pin,"voltage_mv",-1000000,1000000);
    er_integer(pin,"current_ma",0,1000000);
    er_integer(pin,"max_current_ma",0,1000000);
    er_integer(pin,"max_power_mw",0,1000000000);
    er_integer(pin,"vih_mv",-1000000,1000000);er_integer(pin,"vil_mv",-1000000,1000000);
    er_integer(pin,"voh_mv",-1000000,1000000);er_integer(pin,"vol_mv",-1000000,1000000);
    if j_get(pin,"voh_mv") && j_get(pin,"vol_mv") && j_integer(pin,"voh_mv")<j_integer(pin,"vol_mv") {
        return cg_fail("Inverted output logic levels");
    }
    if j_get(pin,"vih_mv") && j_get(pin,"vil_mv") && j_integer(pin,"vih_mv")<j_integer(pin,"vil_mv") {
        return cg_fail("Inverted input thresholds");
    }
    return !cg_error;
}
fn er_rating_issue(report,kind,reason,component,pin,nid,observed,limit) {
    let issue=er_issue(report,"error",kind,reason,component,pin,nid);
    cg_j_int(issue,"actual",observed);cg_j_int(issue,"limit",limit);return 0;
}
fn er_ratings(report,net,pins) {
    let nid=j_string(net,"id");let voltage=j_get(net,"voltage_mv");let current=0;let known=0;
    let high=j_get(net,"voh_mv");let low=j_get(net,"vol_mv");let i=0;
    let missing_loads=0;let budget=j_get(report,"power_budget_mw");
    if !er_ratings_valid(net) {return 0;}
    while i<cg_count(pins) && !cg_error {
        let endpoint=cg_at(pins,i);let pin=load64(endpoint);let cid=load64(endpoint+8);let pid=j_string(pin,"id");
        let role=j_string(pin,"role");
        if er_signal(role) {
            let v=j_get(pin,"voltage_mv");
            if v {
                if voltage && j_value(voltage)!=j_value(v) {
                    er_rating_issue(report,"voltage_conflict","Driven voltage disagrees with this rail (mV)",cid,pid,nid,j_value(v),j_value(voltage));
                }else {voltage=v;}
            }
            let h=j_get(pin,"voh_mv");let l=j_get(pin,"vol_mv");
            if h && (!high || j_value(h)<j_value(high)) {high=h;}
            if l && (!low || j_value(l)>j_value(low)) {low=l;}
        }
        if j_get(pin,"current_ma") {current=current+j_integer(pin,"current_ma");known=1;}
        else if m_eq(role,"power_in") {missing_loads=missing_loads+1;}
        i=i+1;
    }
    if j_get(net,"current_ma") {
        if j_integer(net,"current_ma")<current {
            er_rating_issue(report,"load_underestimated","Declared current is below summed loads (mA)",0,0,nid,current,j_integer(net,"current_ma"));
        }else {current=j_integer(net,"current_ma");}
        // An explicit net load covers receivers without individual figures.
        known=1;missing_loads=0;
    }
    let mv=j_value(voltage);let power=(cg_abs(mv)*current+999)/1000;
    if j_get(net,"max_current_ma") && current>j_integer(net,"max_current_ma") {
        er_rating_issue(report,"current_budget","Net exceeds its current limit (mA)",0,0,nid,current,j_integer(net,"max_current_ma"));
    }
    if j_get(net,"max_power_mw") && power>j_integer(net,"max_power_mw") {
        er_rating_issue(report,"power_budget","Net exceeds its power limit (mW)",0,0,nid,power,j_integer(net,"max_power_mw"));
    }
    if voltage && j_get(net,"min_mv") && mv<j_integer(net,"min_mv") {
        er_rating_issue(report,"net_undervoltage","Net below its operating range (mV)",0,0,nid,mv,j_integer(net,"min_mv"));
    }
    if voltage && j_get(net,"max_mv") && mv>j_integer(net,"max_mv") {
        er_rating_issue(report,"net_overvoltage","Net above its operating range (mV)",0,0,nid,mv,j_integer(net,"max_mv"));
    }
    let needs_v=j_get(net,"max_power_mw") || j_get(net,"min_mv") || j_get(net,"max_mv") || known;let needs_i=j_get(net,"max_current_ma") || j_get(net,"max_power_mw");
    i=0;
    while i<cg_count(pins) && !cg_error {
        let endpoint=cg_at(pins,i);let pin=load64(endpoint);let cid=load64(endpoint+8);let pid=j_string(pin,"id");
        let lo=j_get(pin,"min_mv");let hi=j_get(pin,"max_mv");
        if lo || hi {needs_v=1;}
        if voltage && lo && mv<j_value(lo) {
            er_rating_issue(report,"undervoltage","Pin below operating range (mV)",cid,pid,nid,mv,j_value(lo));
        }
        if voltage && hi && mv>j_value(hi) {
            er_rating_issue(report,"overvoltage","Pin above operating range (mV)",cid,pid,nid,mv,j_value(hi));
        }
        if !high && j_get(pin,"vih_mv") {er_issue(report,"warning","unknown_logic_high","No guaranteed output high for input threshold",cid,pid,nid);}
        if !low && j_get(pin,"vil_mv") {er_issue(report,"warning","unknown_logic_low","No guaranteed output low for input threshold",cid,pid,nid);}
        if high && j_get(pin,"vih_mv") && j_value(high)<j_integer(pin,"vih_mv") {
            er_rating_issue(report,"logic_high","Guaranteed high below input threshold (mV)",cid,pid,nid,j_value(high),j_integer(pin,"vih_mv"));
        }
        if low && j_get(pin,"vil_mv") && j_value(low)>j_integer(pin,"vil_mv") {
            er_rating_issue(report,"logic_low","Guaranteed low above input threshold (mV)",cid,pid,nid,j_value(low),j_integer(pin,"vil_mv"));
        }
        let load=j_integer(pin,"current_ma");
        if er_signal(j_string(pin,"role")) {
            load=current;
            if j_get(pin,"max_current_ma") || j_get(pin,"max_power_mw") {needs_i=1;}
        }
        else if !j_get(pin,"current_ma") && (j_get(pin,"max_current_ma") || j_get(pin,"max_power_mw")) {
            er_issue(report,"warning","unknown_pin_current","Pin rating needs a declared load",cid,pid,nid);
        }
        if j_get(pin,"max_current_ma") && load>j_integer(pin,"max_current_ma") {
            er_rating_issue(report,"pin_overcurrent","Pin exceeds its current rating (mA)",cid,pid,nid,load,j_integer(pin,"max_current_ma"));
        }
        if j_get(pin,"max_power_mw") {
            needs_v=1;
            let mw=(cg_abs(mv)*load+999)/1000;
            if mw>j_integer(pin,"max_power_mw") {
                er_rating_issue(report,"pin_overpower","Pin exceeds its power rating (mW)",cid,pid,nid,mw,j_integer(pin,"max_power_mw"));
            }
        }
        i=i+1;
    }
    if missing_loads && (budget || needs_i || known) {
        if budget {needs_v=1;}
        if known {
            let item=er_issue(report,"warning","partial_load","Declared current excludes power inputs with no load specified",0,0,nid);
            cg_j_int(item,"missingLoads",missing_loads);
        }else {needs_i=1;}
    }
    if needs_v && !voltage {er_issue(report,"warning","unknown_voltage","Voltage required for rating checks",0,0,nid);}
    if needs_i && !known {er_issue(report,"warning","unknown_current","Load current required for rating checks",0,0,nid);}
    if voltage || known || high || low || needs_v || needs_i {
        let row=j_object();cg_j_text(row,"netId",nid);cg_j_text(row,"name",j_string(net,"name"));
        if voltage {cg_j_int(row,"voltage_mv",mv);}
        if known {cg_j_int(row,"current_ma",current);}
        if missing_loads {cg_j_int(row,"unspecified_load_count",missing_loads);}
        if high {cg_j_int(row,"voh_mv",j_value(high));}
        if low {cg_j_int(row,"vol_mv",j_value(low));}
        if voltage && known {cg_j_int(row,"power_mw",power);cg_j_int(report,"powerNetCount",j_integer(report,"powerNetCount")+1);}
        j_add(j_get(report,"ratings"),0,row);
    }
    return power;
}
