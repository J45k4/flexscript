// Check the editable sheet's independent wiring against the logical nets.
// Identical labels never create a connection as a side effect of this pass.
import "erc-common.flex";

fn er_sheet_issue(report,sheet,code,message,nid) {
    let row=er_issue(report,"error",code,message,0,0,nid);
    cg_j_text(row,"sheetId",j_string(sheet,"id"));return row;
}
fn er_sheet_pin(end,symbols,components,assigned) {
    let placed=j_integer(symbols,j_string(end,"symbol_id"));
    let cid=j_string(placed,"component_id");let pin=er_pin(j_integer(components,cid),j_string(end,"pin_id"));
    if !pin {return 0;}
    return j_integer(assigned,er_key(cid,j_string(pin,"id")));
}
fn er_sheet_wiring(sheet,components,nets,assigned,global_labels,report) {
    er_text(sheet,"name");let placements=pc_list(sheet,"placements",pc_part_limit());
    let symbols=er_index(placements,"id",report,"duplicate_symbol_id");let sym=er_first(placements);
    while sym && !cg_error {
        if !j_get(components,j_string(sym,"component_id")) {
            er_sheet_issue(report,sheet,"missing_symbol_component","Symbol refers to an unknown component",0);
        }
        sym=load64(sym+24);
    }
    let link=er_list(sheet,"connections");let wires=j_object();
    while link && !cg_error {
        let id=er_text(link,"id");
        if m_len(id) {
            if j_get(wires,id) {er_sheet_issue(report,sheet,"duplicate_wire_id","Duplicate wire identity",j_string(link,"net_id"));}
            cg_j_int(wires,id,1);
        }
        let ends=j_get(link,"ends");let a=er_first(ends);let b=0;
        if a {b=load64(a+24);}
        let left=er_sheet_pin(a,symbols,components,assigned);let right=er_sheet_pin(b,symbols,components,assigned);
        if !left || !right || cg_j_count(ends)!=2 {
            er_sheet_issue(report,sheet,"dangling_wire","Wire requires two connected symbol pins",j_string(link,"net_id"));
        }else if m_eq(j_string(a,"symbol_id"),j_string(b,"symbol_id")) && m_eq(j_string(a,"pin_id"),j_string(b,"pin_id")) {
            er_sheet_issue(report,sheet,"wire_self_connection","Wire ends on its own pin",j_string(left,"id"));
        }else if left!=right || (j_get(link,"net_id") && !m_eq(j_string(left,"id"),j_string(link,"net_id"))) {
            er_sheet_issue(report,sheet,"wire_net_mismatch","Wire endpoints disagree with the logical net",j_string(left,"id"));
        }
        link=load64(link+24);
    }
    let local=j_object();let label=er_list(sheet,"labels");
    while label && !cg_error {
        let name=j_string(label,"name");let id=j_string(label,"net_id");let index=local;
        if m_eq(er_text(label,"scope"),"global") {index=global_labels;}
        let anchor=j_get(label,"anchor");let net=j_integer(nets,id);
        if !net || !m_len(name) || (anchor && er_sheet_pin(anchor,symbols,components,assigned)!=net) {
            er_sheet_issue(report,sheet,"dangling_label","Label has no matching net or anchor",id);
        }else if j_get(index,name) && !m_eq(j_string(index,name),id) {
            er_sheet_issue(report,sheet,"label_net_conflict","Label identifies different nets in one scope",id);
        }else {cg_j_text(index,name,id);}
        label=load64(label+24);
    }
    let note=er_list(sheet,"notes");
    while note && !cg_error {
        if j_kind(note)!=4 {return cg_fail("Schematic notes must be records");}
        er_text(note,"id");er_text(note,"text");
        let anchor=j_get(note,"anchor");
        if anchor && !er_sheet_pin(anchor,symbols,components,assigned) {
            er_sheet_issue(report,sheet,"dangling_label","Schematic annotation references an unconnected pin",0);
        }
        note=load64(note+24);
    }
    return 0;
}
fn er_buses(sheet,nets,aliases,outer,report) {
    let groups=pc_list(sheet,"buses",1024);let buses=er_index(groups,"id",report,"duplicate_bus");
    let bus=er_first(groups);
    while bus && !cg_error {
        let members=pc_list(bus,"net_ids",8192);let p=er_first(members);let seen=j_object();
        if !p {er_sheet_issue(report,sheet,"empty_bus","Bus requires member nets",0);}
        while p && !cg_error {
            if j_kind(p)!=2 || !j_get(nets,j_value(p)) {
                er_sheet_issue(report,sheet,"unknown_bus_net","Bus references an unknown net",0);
            }else if j_get(seen,j_value(p)) {
                er_sheet_issue(report,sheet,"duplicate_bus_member","Repeated net in a bus",j_value(p));
            }else {cg_j_int(seen,j_value(p),1);}
            p=load64(p+24);
        }
        let alias=er_text(bus,"alias");
        if m_len(alias) {
            let signature=j_encode(members);
            if j_get(aliases,alias) && !m_eq(j_string(aliases,alias),signature) {
                er_sheet_issue(report,sheet,"bus_alias_conflict","Bus alias has different ordered members",0);
            }else {cg_j_text(aliases,alias,signature);}
        }
        bus=load64(bus+24);
    }
    let entry=er_list(sheet,"bus_entries");
    while entry && !cg_error {
        let key=j_string(entry,"bus_id");let id=j_string(entry,"net_id");let group=j_integer(buses,key);
        if !group {group=j_integer(outer,key);}
        if !er_string_list_has(j_get(group,"net_ids"),id) {
            er_sheet_issue(report,sheet,"bus_entry_mismatch","Bus entry is not a member of its bus",id);
        }
        entry=load64(entry+24);
    }
    return buses;
}
fn er_sheet_ports(sheet,sheets,nets,report) {
    let list=pc_list(sheet,"ports",1024);let ports=er_index(list,"name",report,"duplicate_sheet_port");
    let parent=j_integer(sheets,j_string(sheet,"parent_id"));let chain=parent;let depth=0;
    if j_get(sheet,"parent_id") && !parent {er_sheet_issue(report,sheet,"missing_parent_sheet","Missing parent sheet",0);}
    while chain && !cg_error {
        if chain==sheet || depth>=cg_j_count(sheets) {
            er_sheet_issue(report,sheet,"sheet_cycle","Cycle in sheet hierarchy",0);return 0;
        }
        chain=j_integer(sheets,j_string(chain,"parent_id"));depth=depth+1;
    }
    let port=er_first(list);
    while port && !cg_error {
        let id=j_string(port,"net_id");let matches=0;let pin=er_list(parent,"sheet_pins");
        while pin && !cg_error {
            if m_eq(j_string(pin,"sheet_id"),j_string(sheet,"id")) && m_eq(j_string(pin,"name"),j_string(port,"name"))
                && m_eq(j_string(pin,"net_id"),id) {matches=matches+1;}
            pin=load64(pin+24);
        }
        if !j_get(nets,id) || (parent && matches!=1) {
            er_sheet_issue(report,sheet,"sheet_port_mismatch","Port must match exactly one parent sheet pin on the same net",id);
        }
        port=load64(port+24);
    }
    let pin=er_list(sheet,"sheet_pins");
    while pin && !cg_error {
        let child=j_integer(sheets,j_string(pin,"sheet_id"));let p=er_list(child,"ports");let found=0;
        while p && !cg_error {
            if m_eq(j_string(p,"name"),j_string(pin,"name")) && m_eq(j_string(p,"net_id"),j_string(pin,"net_id")) {found=1;}
            p=load64(p+24);
        }
        if !found || !m_eq(j_string(child,"parent_id"),j_string(sheet,"id")) {
            er_sheet_issue(report,sheet,"sheet_pin_mismatch","Sheet pin has no matching child port",j_string(pin,"net_id"));
        }
        pin=load64(pin+24);
    }
    return 0;
}
fn er_sheets(e,components,nets,assigned,report) {
    let list=pc_list(e,"sheets",1024);let index=er_index(list,"id",report,"duplicate_sheet_id");
    let aliases=j_object();let labels=j_object();let names=j_object();
    let buses=er_buses(e,nets,aliases,0,report);let sheet=er_first(list);
    while sheet && !cg_error {
        let name=j_string(sheet,"name");let key=er_key(j_string(sheet,"parent_id"),name);
        if m_len(name) && j_get(names,key) {er_sheet_issue(report,sheet,"duplicate_sheet_name","Duplicate sibling sheet name",0);}
        cg_j_int(names,key,1);
        er_sheet_wiring(sheet,components,nets,assigned,labels,report);
        er_sheet_ports(sheet,index,nets,report);
        er_buses(sheet,nets,aliases,buses,report);
        sheet=load64(sheet+24);
    }
    return 0;
}
