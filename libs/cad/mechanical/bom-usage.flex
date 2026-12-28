// Compare purchasing quantities with installed occurrences, actual board
// placements and explicit allocations on assembly instances. Free-text notes
// and reference labels are not evidence of use.
fn cm_usage_issue(issues,id,owner,message) {
    let row=j_object();cg_j_text(row,"itemId",id);
    if m_len(owner) {cg_j_text(row,"instanceId",owner);}
    cg_j_text(row,"message",message);j_add(issues,0,row);
    return 0;
}

fn cm_usage_allocation(project,asm,inst,use,row,issues) {
    let id=j_string(use,"itemId");let owner=j_string(inst,"id");
    if !row || !j_integer(row,"custom") {return cm_usage_issue(issues,id,owner,"Unknown custom BOM item");}
    let qty=j_integer(use,"quantity");let method=j_string(use,"method");
    if qty<=0 || qty>1000000000 || !m_len(method) || !m_len(j_string(use,"role")) {
        return cm_usage_issue(issues,id,owner,"Expected a positive quantity, method and role");
    }
    if !m_eq(method,"part") && !m_eq(method,"connection") && !m_eq(method,"insert")
        && !m_eq(method,"route") && !m_eq(method,"kit") && !m_eq(method,"hardware")
        && !m_eq(method,"process") && !m_eq(method,"installation") && !m_eq(method,"seal") {
        return cm_usage_issue(issues,id,owner,"Unknown allocation method");
    }
    let pid=j_string(row,"part_id");
    if m_eq(method,"part") || m_len(pid) {
        if !m_eq(method,"part") || qty!=1 || !m_eq(pid,j_string(inst,"partId")) {
            return cm_usage_issue(issues,id,owner,"Allocation does not match the installed part");
        }
    }
    let instances=j_get(j_get(asm,"data"),"instances");
    let targets=j_get(use,"targets");let t=pc_first(targets);
    if (targets && j_kind(targets)!=3) || (!t && m_eq(method,"route")) {
        return cm_usage_issue(issues,id,owner,"Missing or invalid destination list");
    }
    while t {
        if j_kind(t)!=2 {return cm_usage_issue(issues,id,owner,"Expected a target instance ID");}
        let other=pc_find(instances,j_value(t));
        if !other || other==inst || j_value(j_get(other,"suppressed")) {
            return cm_usage_issue(issues,id,owner,m_cat("Unresolved target ",j_value(t)));
        }
        t=load64(t+24);
    }
    if m_eq(method,"connection") || m_eq(method,"insert") {
        let mech=cm_mrc_mechanical(project);
        let conn=pc_find(j_get(mech,"connections"),j_string(use,"connectionId"));
        let a=j_get(conn,"a");let b=j_get(conn,"b");
        let ia=j_string(a,"instanceId");let ib=j_string(b,"instanceId");
        let dest=j_value(pc_first(targets));
        if !conn || !m_eq(j_string(conn,"assemblyId"),j_string(asm,"id")) || cg_j_count(targets)!=1
            || !((m_eq(ia,owner) && m_eq(ib,dest)) || (m_eq(ib,owner) && m_eq(ia,dest))) {
            return cm_usage_issue(issues,id,owner,"Connection or endpoints do not match");
        }
        let iface=cm_mrc_find_iface(mech,j_string(pc_find(instances,ia),"partId"),j_string(a,"interface"));
        if qty!=cg_j_count(j_get(iface,"holes")) {
            return cm_usage_issue(issues,id,owner,"Allocation does not match the mounting hole count");
        }
        if m_eq(method,"connection") && !m_eq(j_string(conn,"fastener"),j_string(row,"part_number")) {
            return cm_usage_issue(issues,id,owner,"Fastener part number does not match the connection");
        }
    }
    return qty;
}

fn cm_usage_electrical_or_actuator(row,sources,data,elec,placements,issues) {
    let id=j_string(row,"id");let cid=j_string(row,"component_id");let aid=j_string(row,"actuator_id");
    let group=j_integer(sources,id);
    if !group {
        let source=0;
        if m_len(cid) {source=pc_find(j_get(elec,"components"),cid);}
        else {source=pc_find(j_get(data,"actuators"),aid);}
        if !source {return 0;}
        group=cg_array();cg_push(group,source);
    }
    let i=0;let count=0;
    while i<cg_count(group) {
        let obj=cg_at(group,i);
        if m_len(cid) {
            let places=j_integer(placements,j_string(obj,"id"));
            if places==1 {count=count+1;}
            else if places>1 {cm_usage_issue(issues,id,"",m_cat("Multiple placements for ",j_string(obj,"id")));}
        }else {
            let mate=pc_find(j_get(data,"mates"),j_string(obj,"mateId"));
            if mate && !j_value(j_get(mate,"suppressed")) {count=count+1;}
        }
        i=i+1;
    }
    return count;
}

fn cm_bom_usage(project,asm) {
    return cm_bom_usage_collect(project,asm,0);
}

fn cm_bom_usage_collect(project,asm,used) {
    let sources=j_object();let bom=cm_bom_build_with_sources(project,j_string(asm,"id"),sources);
    let data=j_get(asm,"data");let items=j_get(bom,"items");let rows=j_object();let issues=j_array();
    let row=pc_first(items);
    while row {
        let id=j_string(row,"id");
        if !m_len(id) || j_get(rows,id) {cm_usage_issue(issues,id,"","Missing or duplicate BOM item ID");}
        if j_integer(row,"custom") {
            let item=pc_find(j_get(j_get(project,"bom"),"items"),id);
            if j_get(item,"quantity") && j_integer(item,"quantity")<=0 {
                cm_usage_issue(issues,id,"","Expected a positive whole BOM quantity");
            }
        }
        cg_j_int(rows,id,row);row=load64(row+24);
    }
    let parts=j_object();let boards=j_object();let allocations=j_object();
    let inst=pc_first(j_get(data,"instances"));
    while inst {
        if !j_value(j_get(inst,"suppressed")) {
            let pid=j_string(inst,"partId");
            if !j_value(j_get(inst,"exclude_from_bom")) {
                cg_j_int(parts,pid,j_integer(parts,pid)+1);
                let part=cm_bom_find_item_rec(j_get(project,"items"),pid);
                let bid=j_string(part,"pcbBoardId");
                if m_len(bid) {cg_j_int(boards,bid,j_integer(boards,bid)+1);}
            }
            let uses=j_get(inst,"bomUses");let use=pc_first(uses);let linked=j_object();
            if uses && j_kind(uses)!=3 {cm_usage_issue(issues,"",j_string(inst,"id"),"Expected bomUses array");}
            while use {
                let key=j_string(use,"itemId");
                let qty=cm_usage_allocation(project,asm,inst,use,j_integer(rows,key),issues);
                if m_eq(j_string(use,"method"),"part") {
                    if j_get(linked,key) {cm_usage_issue(issues,key,j_string(inst,"id"),"Duplicate part allocation");}
                    cg_j_int(linked,key,1);
                }
                cg_j_int(allocations,key,j_integer(allocations,key)+qty);
                use=load64(use+24);
            }
        }
        inst=load64(inst+24);
    }
    let elec=cm_netlist_electrical(project);let placements=j_object();
    let board=pc_first(cm_pcb_boards(elec));
    while board {
        let place=pc_first(j_get(board,"placements"));
        if place && !j_get(boards,j_string(board,"id")) {cg_j_int(boards,j_string(board,"id"),1);}
        while place {
            let cid=j_string(place,"component_id");
            cg_j_int(placements,cid,j_integer(placements,cid)+1);place=load64(place+24);
        }
        board=load64(board+24);
    }
    let unused=j_array();let mismatch=j_array();let total=0;let allocated=0;
    row=pc_first(items);
    while row {
        let id=j_string(row,"id");let pid=j_string(row,"part_id");let bid=j_string(row,"board_id");
        let qty=j_integer(row,"quantity");let count=j_integer(allocations,id);
        if m_len(j_string(row,"component_id")) || m_len(j_string(row,"actuator_id")) {
            count=cm_usage_electrical_or_actuator(row,sources,data,elec,placements,issues);
        }else if m_len(bid) {count=j_integer(boards,bid);}
        else if m_len(pid) {
            let installed=j_integer(parts,pid);
            if j_get(allocations,id) && installed!=count {
                cm_usage_issue(issues,id,"","Explicit allocations differ from installed occurrences");
            }
            count=installed;
        }
        if used && count>0 {cg_j_int(used,id,1);}
        total=total+qty;allocated=allocated+count;
        if count!=qty {
            let detail=j_object();cg_j_text(detail,"itemId",id);cg_j_text(detail,"name",j_string(row,"name"));
            cg_j_int(detail,"required",qty);cg_j_int(detail,"allocated",count);
            if !count {j_add(unused,0,detail);}else {j_add(mismatch,0,detail);}
        }
        row=load64(row+24);
    }
    let report=j_object();cg_j_text(report,"assemblyId",j_string(asm,"id"));
    cg_j_int(report,"lines",cg_j_count(items));
    cg_j_int(report,"quantity",total);cg_j_int(report,"allocated",allocated);
    j_add(report,"unused",unused);j_add(report,"mismatches",mismatch);j_add(report,"issues",issues);
    return report;
}
