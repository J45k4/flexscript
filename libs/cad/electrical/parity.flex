// Compare an independently authored board with the logical endpoints, not
// with its own copper netlist. Physical pad numbers can differ from pin IDs.
import "erc.flex";

fn ep_membership(e,components) {
    let membership=j_object();let net=er_first(j_get(e,"nets"));
    while net && !cg_error {
        let end=er_list(net,"endpoints");
        while end && !cg_error {
            let cid=j_string(end,"component_id");let pid=j_string(end,"pin_id");
            let pin=er_pin(j_integer(components,cid),pid);if pin {pid=j_string(pin,"id");}
            let key=er_key(cid,pid);
            cg_j_text(membership,key,j_string(net,"name"));
            end=load64(end+24);
        }
        net=load64(net+24);
    }
    return membership;
}
fn ep_map(component,mapping,count) {
    if j_kind(mapping)!=3 || cg_j_count(mapping)!=count {return 0;}
    let slots=j_object();let row=er_first(mapping);let slot=1;
    while row {
        let pin=0;
        if j_kind(row)==2 && m_len(j_value(row)) {
            pin=er_pin(component,j_value(row));if !pin {return 0;}
        }else if j_kind(row)!=0 && j_kind(row)!=2 {return 0;}
        cg_j_int(slots,m_int(slot),pin);
        row=load64(row+24);slot=slot+1;
    }
    return slots;
}
fn ep_pin(component,number,mapping) {
    if mapping {return j_integer(mapping,number);}
    let p=er_first(j_get(component,"pins"));
    while p {
        if m_eq(j_string(p,"number"),number) {return p;}
        p=load64(p+24);
    }
    return 0;
}
fn ep_compare_part(report,part,c,membership) {
    let cid=j_string(c,"id");let footprint=j_string(c,"footprint");let expected=j_get(c,"footprint");
    if j_kind(expected)==4 {footprint=j_string(expected,"kind");}
    if m_len(footprint) && !m_eq(j_string(part,"footprint"),footprint) {
        er_issue(report,"error","footprint_mismatch","Footprint differs from the schematic",cid,0,0);
    }
    if j_get(c,"value") && !m_eq(j_string(part,"value"),j_string(c,"value")) {
        er_issue(report,"error","value_mismatch","Value differs from the schematic",cid,0,0);
    }
    let pads=j_get(part,"pins");let mapping=j_get(part,"pad_pins");let wanted=j_get(expected,"pad_pins");
    if !mapping {mapping=wanted;}
    if mapping {
        let slots=ep_map(c,mapping,cg_j_count(pads));
        if !slots {
            er_issue(report,"error","pad_map_mismatch","Pad mapping has the wrong size or an unknown pin",cid,0,0);return 0;
        }
        if wanted && wanted!=mapping {
            let count=cg_j_count(pads);let other=ep_map(c,wanted,count);let i=1;let mismatch=!other;
            while i<=count && !mismatch {
                if j_integer(slots,m_int(i))!=j_integer(other,m_int(i)) {mismatch=1;}
                i=i+1;
            }
            if mismatch {er_issue(report,"error","pad_map_mismatch","Physical pad mapping differs from the pinned footprint",cid,0,0);}
        }
        mapping=slots;
    }
    let mapped=j_object();let pad=0;
    if j_kind(pads)!=4 {return cg_fail("Board parity requires physical pad assignments");}
    pad=load64(pads+16);
    while pad && !cg_error {
        let number=load64(pad+32);let label=number;let npth=0;
        if j_get(part,"landPattern") {
            let item=er_first(j_get(j_get(part,"landPattern"),"pads"));let index=1;
            while item && !m_eq(m_int(index),number) {index=index+1;item=load64(item+24);}
            if item {npth=!m_len(j_string(item,"number"));if !mapping {label=j_string(item,"number");}}
        }
        let pin=0;
        if !npth {pin=ep_pin(c,label,mapping);}
        else if mapping && j_integer(mapping,number) {
            er_issue(report,"error","pad_map_mismatch","Unplated drill is mapped to a schematic pin",cid,number,0);
        }
        let pid=j_string(pin,"id");let actual="";if j_kind(pad)==2 {actual=j_value(pad);}
        else if j_kind(pad)!=0 {return cg_fail("Pad net must be a net name or explicit null");}
        if !pin {
            if (!mapping && !npth) || j_kind(pad)!=0 {er_issue(report,"error","extra_pad","No schematic pin for physical pad",cid,number,0);}
        }else {
            cg_j_int(mapped,pid,1);
            let name=j_string(membership,er_key(cid,pid));
            if !m_eq(name,actual) {
                let row=er_issue(report,"error","pad_net_mismatch","PCB pad and schematic pin name different nets",cid,pid,0);
                cg_j_text(row,"expectedNet",name);cg_j_text(row,"actualNet",actual);cg_j_text(row,"pad",number);
            }
        }
        pad=load64(pad+24);
    }
    let pin=er_first(j_get(c,"pins"));
    while pin && !cg_error {
        if !j_get(mapped,j_string(pin,"id")) && !er_nc(pin) {
            er_issue(report,"error","missing_pad","Schematic pin has no physical pad",cid,j_string(pin,"id"),0);
        }
        pin=load64(pin+24);
    }
    return 0;
}
fn ep_compare(source,e,subset) {
    let report=er_report();
    if j_kind(j_get(source,"components"))!=3 || j_kind(j_get(source,"nets"))!=3 {
        cg_fail("Board parity requires physical component and net lists");return er_failure(report);
    }
    let refs=er_index(j_get(e,"components"),"reference",report,"duplicate_component_ref");
    let parts=pc_list(source,"components",8192);let placed=er_index(parts,"ref",report,"duplicate_footprint");
    let components=er_index(j_get(e,"components"),"id",report,"duplicate_component_id");
    let names=er_index(j_get(e,"nets"),"name",report,"duplicate_net_name");
    let net=er_list(source,"nets");
    while net && !cg_error {
        if j_kind(net)!=2 || !j_get(names,j_value(net)) {
            let issue=er_issue(report,"error","extra_board_net","PCB net is absent from the schematic",0,0,0);
            if j_kind(net)==2 {cg_j_text(issue,"actualNet",j_value(net));}
        }
        net=load64(net+24);
    }
    let membership=ep_membership(e,components);let part=er_first(parts);
    while part && !cg_error {
        let ref=j_string(part,"ref");let c=j_integer(refs,ref);
        if !c || er_flag(c,"exclude_from_board") {er_issue(report,"error","extra_footprint","Footprint has no matching schematic component",ref,0,0);}
        else {ep_compare_part(report,part,c,membership);}
        part=load64(part+24);
    }
    let component=er_first(j_get(e,"components"));
    while component && !cg_error && !subset {
        let refs=j_get(e,"board_refs");let ref=j_string(component,"reference");
        if (!refs || er_string_list_has(refs,ref)) && !er_flag(component,"exclude_from_board") && !j_get(placed,ref) {
            er_issue(report,"error","missing_footprint","Schematic component is absent from the PCB",j_string(component,"id"),0,0);
        }
        component=load64(component+24);
    }
    return er_failure(report);
}
fn pcb_parity(source,electrical) {
    cg_begin();
    electrical=er_resolved(electrical);if cg_error {return er_failure(er_report());}
    if j_kind(j_get(electrical,"components"))!=3 || j_kind(j_get(electrical,"nets"))!=3 {
        cg_fail("Board parity requires a schematic with components and nets");return er_failure(er_report());
    }
    return ep_compare(source,electrical,0);
}
fn ep_merge(report,erc,parity) {
    j_add(report,"erc",erc);j_add(report,"parity",parity);
    if j_integer(erc,"errorCount") || j_integer(parity,"errorCount") {cg_j_text(report,"status","violations");}
    else if (j_integer(erc,"warningCount") || j_integer(parity,"warningCount")) && m_eq(j_string(report,"status"),"checks_passed") {
        cg_j_text(report,"status","warnings");
    }
    return report;
}
