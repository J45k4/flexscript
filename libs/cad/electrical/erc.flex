// Public entry points accept a netlist or a PCAD with electrical data.
// A physical route never establishes who drives a signal or powers a rail.
import "ratings.flex";
import "sheets.flex";

fn er_components(e,report) {
    let list=pc_list(e,"components",8192);
    let components=er_index(list,"id",report,"duplicate_component_id");
    er_index(list,"reference",report,"duplicate_component_ref");
    let component=er_first(list);let count=0;let active=0;let rated=0;
    while component && !cg_error {
        let id=j_string(component,"id");let pins=pc_list(component,"pins",4096);
        if !j_get(component,"pins") {return cg_fail("Component requires pins");}
        er_index(pins,"id",report,"duplicate_pin_id");
        er_text(component,"value");er_text(component,"board_id");er_flag(component,"exclude_from_board");
        let terminals=pc_list(component,"terminals",pc_pin_limit());
        er_index(terminals,"id",report,"duplicate_terminal_id");
        let contact=er_first(terminals);
        while contact && !cg_error {
            er_text(contact,"name");
            let pid=j_string(contact,"pin_id");
            if !er_pin(component,pid) {
                let issue=er_issue(report,"error","missing_terminal_pin","Terminal refers to an unknown pin",id,pid,0);
                cg_j_text(issue,"terminalId",j_string(contact,"id"));
            }
            contact=load64(contact+24);
        }
        let numbers=j_object();let pin=er_first(pins);
        while pin && !cg_error {
            let pid=j_string(pin,"id");let num=er_text(pin,"number");er_text(pin,"name");
            if m_len(num) && j_get(numbers,num) {
                er_issue(report,"error","duplicate_pin_number","Repeated physical pin number",id,pid,0);
            }
            if m_len(num) {cg_j_int(numbers,num,1);}
            let role=j_string(pin,"role");
            if j_get(pin,"role") && !pl_role(role) {er_issue(report,"error","unknown_pin_role","Unknown pin electrical type",id,pid,0);}
            if pl_role(role) && !m_eq(role,"passive") && !m_eq(role,"unspecified") && !er_nc(pin) {active=active+1;}
            if j_get(pin,"min_mv") || j_get(pin,"max_mv") || j_get(pin,"max_power_mw") || j_get(pin,"max_current_ma")
                || j_get(pin,"vih_mv") || j_get(pin,"vil_mv") || j_get(pin,"voh_mv") || j_get(pin,"vol_mv") {rated=rated+1;}
            er_ratings_valid(pin);
            count=count+1;pin=load64(pin+24);
        }
        component=load64(component+24);
    }
    cg_j_int(report,"componentCount",cg_j_count(list));cg_j_int(report,"pinCount",count);
    cg_j_int(report,"directionalPinCount",active);cg_j_int(report,"ratedPinCount",rated);
    return components;
}
fn er_net(net,components,assigned,classes,matrix,report) {
    let id=j_string(net,"id");let class=j_string(net,"class_id");
    // Validate every declaration even if another driver satisfies the net.
    let ext_power=er_flag(net,"externally_powered");let ext_driver=er_flag(net,"externally_driven");
    let pull_up=er_flag(net,"pull_up");let pull_down=er_flag(net,"pull_down");
    if j_get(net,"class_id") && !j_get(classes,class) {
        er_issue(report,"error","missing_net_class","Unknown net class",0,0,id);
    }
    let ends=pc_list(net,"endpoints",65536);let ep=er_first(ends);
    if !ep {er_issue(report,"warning","empty_net","Net has no pins",0,0,id);}
    else if !load64(ep+24) {er_issue(report,"warning","single_pin_net","Net has only one pin",0,0,id);}
    let roles=j_object();let pins=cg_array();let signal=0;let power=0;
    while ep && !cg_error {
        let cid=j_string(ep,"component_id");let pid=j_string(ep,"pin_id");
        let component=j_integer(components,cid);let pin=er_pin(component,pid);
        if !pin {
            er_issue(report,"error","dangling_endpoint","Net endpoint has no matching component pin",cid,pid,id);
        }else {
            pid=j_string(pin,"id");let key=er_key(cid,pid);
            let prev=j_integer(assigned,key);
            if prev {
                let code="multi_net_pin";if prev==net {code="duplicate_endpoint";}
                er_issue(report,"error",code,"Pin already belongs to a net",cid,pid,id);
            }else {
                cg_j_int(assigned,key,net);
                if er_nc(pin) {er_issue(report,"error","no_connect_connected","No-connect pin is wired",cid,pid,id);}
                let role=j_string(pin,"role");
                er_compare_roles(report,matrix,roles,role,cid,pid,id);
                if er_signal(role) {signal=1;}
                if m_eq(role,"power_out") {power=1;}
                cg_push_limit(pins,cg_v(pin,cid,0),65536);
            }
        }
        ep=load64(ep+24);
    }
    if !power && j_get(roles,"power_in") && !ext_power {
        er_issue(report,"warning","undriven_power_net","Power input has no declared power source",0,0,id);
    }
    if !signal && j_get(roles,"input") && !ext_driver && !ext_power
        && !pull_up && !pull_down {
        er_issue(report,"error","undriven_input","Signal input has no declared driver",0,0,id);
    }
    if (j_get(roles,"open_drain") || j_get(roles,"open_collector")) && !pull_up {
        er_issue(report,"warning","missing_pull_up","No pull-up declared for open-drain or open-collector output",0,0,id);
    }
    if j_get(roles,"open_emitter") && !pull_down {
        er_issue(report,"warning","missing_pull_down","No pull-down declared for open-emitter output",0,0,id);
    }
    return er_ratings(report,net,pins);
}
fn er_unconnected(e,assigned,report) {
    let c=er_first(j_get(e,"components"));
    while c && !cg_error {
        let cid=j_string(c,"id");let p=er_first(j_get(c,"pins"));
        while p && !cg_error {
            let pid=j_string(p,"id");
            if !er_nc(p) && !j_get(assigned,er_key(cid,pid)) {
                er_issue(report,"warning","unconnected_pin","Pin has no connection or explicit no-connect",cid,pid,0);
            }
            p=load64(p+24);
        }
        c=load64(c+24);
    }
    return 0;
}
fn er_check(e) {
    let report=er_report();let assigned=j_object();let total=0;
    j_add(report,"ratings",j_array());cg_j_int(report,"powerNetCount",0);
    if j_kind(j_get(e,"components"))!=3 || j_kind(j_get(e,"nets"))!=3 {
        cg_fail("Electrical review requires component and net arrays");return er_failure(report);
    }
    if j_get(e,"power_budget_mw") {cg_j_int(report,"power_budget_mw",er_integer(e,"power_budget_mw",0,1000000000));}
    let matrix=er_matrix(e);
    let components=er_components(e,report);let classes=pc_list(e,"net_classes",1024);
    let classmap=er_index(classes,"id",report,"duplicate_class_id");
    er_index(classes,"name",report,"duplicate_class_name");
    let nets=pc_list(e,"nets",8192);let by_id=er_index(nets,"id",report,"duplicate_net_id");
    er_index(nets,"name",report,"duplicate_net_name");
    cg_j_int(report,"netClassCount",cg_j_count(classes));cg_j_int(report,"netCount",cg_j_count(nets));
    let net=er_first(nets);
    while net && !cg_error {
        total=total+er_net(net,components,assigned,classmap,matrix,report);
        net=load64(net+24);
    }
    er_unconnected(e,assigned,report);
    if !j_integer(report,"errorCount") && j_get(e,"net_classes") {pnr_classes(e);}
    er_sheets(e,components,by_id,assigned,report);
    cg_j_int(report,"declared_power_mw",total);
    if j_get(e,"power_budget_mw") {
        let limit=j_integer(report,"power_budget_mw");
        if total>limit {er_rating_issue(report,"system_power_budget","Declared power exceeds the system budget (mW)",0,0,0,total,limit);}
        if !j_integer(report,"powerNetCount") {er_issue(report,"warning","unknown_power","No net has both a voltage and a load for the power budget",0,0,0);}
    }
    let issue=er_first(j_get(report,"issues"));
    while issue && !cg_error {
        let n=j_integer(by_id,j_string(issue,"netId"));
        if n {cg_j_text(issue,"netName",j_string(n,"name"));}
        issue=load64(issue+24);
    }
    return er_failure(report);
}
fn electrical_erc(electrical) {
    cg_begin();let e=er_resolved(electrical);
    if cg_error {return er_failure(er_report());}
    return er_check(e);
}
fn pcad_erc(document) {return electrical_erc(j_get(document,"electrical"));}
