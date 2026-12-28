fn cm_bom_cents(jval) {
    if !jval {return 0;}
    let saved=cg_error;cg_error=0;
    let n=cg_number(jval);
    if !cg_error {
        cg_error=saved;
        if n<=0 {return 0;}
        return (n+5000)/10000;
    }
    cg_error=saved;
    if j_kind(jval)==2 {
        let s=j_value(jval);
        let parsed=j_parse(s);
        if parsed {return cm_bom_cents(parsed);}
    }
    return 0;
}

fn cm_bom_cents_text(cents) {
    if cents<0 {cents=0;}
    let dollars=cents/100;
    let rem=cents%100;
    let frac=m_int(rem);
    if rem<10 {frac=m_cat("0",frac);}
    return m_cat(m_int(dollars),m_cat(".",frac));
}

// --- Recursive Native Item & Target Lookup ---
fn cm_bom_find_item_rec(items,wanted) {
    if !items || !wanted || !m_len(wanted) {return 0;}
    let it=pc_first(items);
    while it {
        if m_eq(j_string(it,"kind"),"folder") {
            let sub=cm_bom_find_item_rec(j_get(it,"items"),wanted);
            if sub {return sub;}
        }else {
            if m_eq(j_string(it,"id"),wanted) || m_eq(j_string(it,"name"),wanted) {return it;}
        }
        it=load64(it+24);
    }
    return 0;
}

fn cm_bom_collect_items_rec(items,want_type,out_arr) {
    if !items {return 0;}
    let it=pc_first(items);
    while it {
        if m_eq(j_string(it,"kind"),"folder") {
            cm_bom_collect_items_rec(j_get(it,"items"),want_type,out_arr);
        }else {
            if !want_type || !m_len(want_type) || m_eq(j_string(it,"type"),want_type) {
                cg_push(out_arr,it);
            }
        }
        it=load64(it+24);
    }
    return 1;
}

// --- Unified BOM Row Construction & Aggregation ---
fn cm_bom_make_row(id,kind,cat,qty,refs,name,val,fp,mat,proc,mfg,mpn,sup,sku,cents,desc,ds,notes,pid,aid,cid,bid,editable) {
    let row=j_object();
    cg_j_text(row,"id",id);
    cg_j_text(row,"kind",kind);
    if m_len(cat) {cg_j_text(row,"category",cat);}
    if qty<=0 {qty=1;}
    cg_j_int(row,"quantity",qty);
    cg_j_text(row,"references",refs);
    cg_j_text(row,"name",name);
    if m_len(val) {cg_j_text(row,"value",val);}
    if m_len(fp) {cg_j_text(row,"footprint",fp);}
    if m_len(mat) {cg_j_text(row,"material",mat);}
    if !m_len(proc) {proc="purchased";}
    cg_j_text(row,"procurement",proc);
    cg_j_text(row,"manufacturer",mfg);
    cg_j_text(row,"part_number",mpn);
    if m_len(sup) {cg_j_text(row,"supplier",sup);}
    if m_len(sku) {cg_j_text(row,"supplier_sku",sku);}
    let identity="unresolved";
    if m_len(mfg) && m_len(mpn) {identity="declared";}
    cg_j_text(row,"purchasing_identity",identity);
    let ext_cents=cents*qty;
    if cents>0 {
        cg_j_set(row,"unit_cost",cg_json_number(cents*10000));
        cg_j_text(row,"unit_cost_text",cm_bom_cents_text(cents));
        cg_j_set(row,"extended_cost",cg_json_number(ext_cents*10000));
        cg_j_text(row,"extended_cost_text",cm_bom_cents_text(ext_cents));
    }
    if m_len(desc) {cg_j_text(row,"description",desc);}
    if m_len(ds) {cg_j_text(row,"datasheet",ds);}
    if m_len(notes) {cg_j_text(row,"notes",notes);}
    if m_len(pid) {cg_j_text(row,"part_id",pid);}
    if m_len(aid) {cg_j_text(row,"actuator_id",aid);}
    if m_len(cid) {cg_j_text(row,"component_id",cid);}
    if m_len(bid) {cg_j_text(row,"board_id",bid);}
    cg_j_int(row,"_cents",ext_cents);
    cg_j_int(row,"_custom",editable);
    return row;
}

fn cm_bom_studio_source(project,src_row) {
    let cid=j_string(src_row,"component_id");
    if m_len(cid) {return cm_netlist_find_component(j_get(project,"electrical"),cid);}
    let bid=j_string(src_row,"board_id");
    if m_len(bid) {return cm_pcb_find_board(j_get(project,"electrical"),bid);}
    let pid=j_string(src_row,"part_id");
    if m_len(pid) {return pc_find(j_get(project,"parts"),pid);}
    return 0;
}

fn cm_bom_append_summary(raw_arr,currency,scope) {
    let out=j_object();
    cg_j_text(out,"format","puppycad-bom-1");
    cg_j_text(out,"scope",scope);
    cg_j_text(out,"currency",currency);

    let items=j_array();
    let total_qty=0;
    let mech_n=0;let act_n=0;let pcb_n=0;let elec_n=0;let hw_n=0;
    let decl_n=0;let unres_n=0;let total_cents=0;

    let i=0;let cnt=cg_count(raw_arr);
    while i<cnt {
        let row=cg_at(raw_arr,i);
        cg_j_int(row,"item_number",i+1);
        let ext_cents=j_integer(row,"_cents");
        let is_custom=j_integer(row,"_custom");
        cm_j_remove(row,"_cents");
        cm_j_remove(row,"_custom");
        if is_custom {cg_j_int(row,"custom",1);}

        let qty=j_integer(row,"quantity");
        let kd=j_string(row,"kind");
        total_qty=total_qty+qty;
        total_cents=total_cents+ext_cents;
        if m_eq(j_string(row,"purchasing_identity"),"declared") {decl_n=decl_n+1;}
        else {unres_n=unres_n+1;}

        if m_eq(kd,"mechanical") {mech_n=mech_n+1;}
        else if m_eq(kd,"actuator") {act_n=act_n+1;}
        else if m_eq(kd,"pcb-assembly") {pcb_n=pcb_n+1;}
        else if m_eq(kd,"electrical") {elec_n=elec_n+1;}
        else {hw_n=hw_n+1;}

        j_add(items,0,row);
        i=i+1;
    }

    let sum=j_object();
    cg_j_int(sum,"lineCount",cnt);
    cg_j_int(sum,"totalQuantity",total_qty);
    cg_j_int(sum,"mechanicalLines",mech_n);
    cg_j_int(sum,"actuatorLines",act_n);
    cg_j_int(sum,"pcbLines",pcb_n);
    cg_j_int(sum,"electricalLines",elec_n);
    cg_j_int(sum,"hardwareLines",hw_n);
    cg_j_int(sum,"declaredSourcingCount",decl_n);
    cg_j_int(sum,"unresolvedSourcingCount",unres_n);
    cg_j_set(sum,"totalCost",cg_json_number(total_cents*10000));
    cg_j_text(sum,"totalCostText",cm_bom_cents_text(total_cents));

    j_add(out,"summary",sum);
    j_add(out,"items",items);
    return out;
}

fn cm_bom_build(project,assembly_filter) {
    return cm_bom_build_with_sources(project,assembly_filter,0);
}

// A usage check needs each original design object in grouped rows. Keep this
// ephemeral index out of the public bill and its exports.
fn cm_bom_build_with_sources(project,assembly_filter,sources) {
    if !project {return 0;}
    let raw=cg_array();
    let currency="USD";
    let scope=j_string(project,"name");
    if !m_len(scope) && !cad_project_is_studio(project) {scope=j_string(cad_project_item(project),"name");}

    if !m_len(scope) {scope="Design";}

    if cad_project_is_studio(project) {
        let asm=j_get(project,"assembly");
        if asm && m_len(j_string(asm,"name")) {scope=j_string(asm,"name");}
        let resolved=pcad_resolve(j_parse(j_encode(project)));
        if resolved {
            let sbom=pdb_product(resolved);
            if sbom && !j_get(sbom,"error") {
                let srow=pc_first(j_get(sbom,"items"));
                while srow {
                    let sk=j_string(srow,"kind");
                    let kd="hardware";
                    if m_eq(sk,"mechanical-occurrence") {kd="mechanical";}
                    else if m_eq(sk,"pcb-assembly") {kd="pcb-assembly";}
                    else if m_eq(sk,"electrical-component") {kd="electrical";}
                    let src=cm_bom_studio_source(project,srow);
                    let proc=j_string(srow,"procurement");
                    if !m_len(proc) && src {proc=j_string(src,"procurement");}
                    if !m_len(proc) {
                        if m_eq(kd,"mechanical") || m_eq(kd,"pcb-assembly") {proc="manufactured";}
                        else {proc="purchased";}
                    }
                    let nm=j_string(srow,"name");
                    let val=j_string(srow,"value");
                    if !m_len(nm) {nm=val;}
                    if !m_len(nm) {nm=j_string(srow,"id");}
                    let refs=j_string(srow,"reference");
                    if !m_len(refs) {refs=j_string(srow,"occurrence");}
                    let mfg=j_string(srow,"manufacturer");
                    let mpn=j_string(srow,"part_number");
                    let sup="";let sku="";let cat="";let desc="";let ds="";let notes="";let fp="";
                    let cents=0;
                    if src {
                        if !m_len(mfg) {mfg=j_string(src,"manufacturer");}
                        if !m_len(mpn) {mpn=j_string(src,"part_number");}
                        sup=j_string(src,"supplier");sku=j_string(src,"supplier_sku");
                        cat=j_string(src,"category");desc=j_string(src,"description");
                        ds=j_string(src,"datasheet");notes=j_string(src,"notes");
                        fp=j_string(src,"footprint");
                        cents=cm_bom_cents(j_get(src,"unit_cost"));
                    }
                    cg_push(raw,cm_bom_make_row(
                        j_string(srow,"id"),kd,cat,j_integer(srow,"quantity"),refs,nm,val,fp,
                        j_string(srow,"material"),proc,mfg,mpn,sup,sku,cents,desc,ds,notes,
                        j_string(srow,"part_id"),"",j_string(srow,"component_id"),j_string(srow,"board_id"),0));
                    srow=load64(srow+24);
                }
                return cm_bom_append_summary(raw,currency,scope);
            }
        }
        cg_error=0;
        return cm_bom_append_summary(raw,currency,scope);
    }

    // Native v4 path
    let bom_obj=j_get(project,"bom");
    if bom_obj && m_len(j_string(bom_obj,"currency")) {currency=j_string(bom_obj,"currency");}

    let target_asm=0;
    let all_asms=cg_array();
    cm_bom_collect_items_rec(j_get(project,"items"),"assembly",all_asms);
    if assembly_filter && m_len(assembly_filter) {
        target_asm=cm_bom_find_item_rec(j_get(project,"items"),assembly_filter);
        if target_asm && !m_eq(j_string(target_asm,"type"),"assembly") {target_asm=0;}
    }
    if !target_asm {
        let active=cad_project_item(project);
        if active && m_eq(j_string(active,"type"),"assembly") {target_asm=active;}
    }
    if !target_asm && cg_count(all_asms)>0 {target_asm=cg_at(all_asms,0);}
    if target_asm && m_len(j_string(target_asm,"name")) {scope=j_string(target_asm,"name");}

    // Track custom BOM cross-links so linked 3D parts / actuators / electrical components aren't double-counted.
    let linked_parts=j_object();
    let linked_acts=j_object();
    let linked_comps=j_object();
    if bom_obj {
        let crow=pc_first(j_get(bom_obj,"items"));
        while crow {
            let pid=j_string(crow,"part_id");if m_len(pid) {cg_j_int(linked_parts,pid,1);}
            let aid=j_string(crow,"actuator_id");if m_len(aid) {cg_j_int(linked_acts,aid,1);}
            let cid=j_string(crow,"component_id");if m_len(cid) {cg_j_int(linked_comps,cid,1);}
            crow=load64(crow+24);
        }
    }
    // Also suppress duplicate mechanical row if an actuator explicitly references its 3D STEP part via part_id.
    if target_asm {
        let act=pc_first(j_get(j_get(target_asm,"data"),"actuators"));
        while act {
            let apid=j_string(act,"part_id");
            if m_len(apid) && !j_value(j_get(act,"exclude_from_bom")) {cg_j_int(linked_parts,apid,1);}
            act=load64(act+24);
        }
    }

    // 1. Collect mechanical parts / assembly occurrences + board instance counts
    let all_parts=cg_array();
    cm_bom_collect_items_rec(j_get(project,"items"),"part",all_parts);
    let elec=cm_netlist_electrical(project);
    let board_qty=j_object();

    if target_asm {
        let part_qty=j_object();
        let part_refs=j_object();
        let part_order=cg_array();
        let inst=pc_first(j_get(j_get(target_asm,"data"),"instances"));
        while inst {
            if !j_value(j_get(inst,"suppressed")) && !j_value(j_get(inst,"exclude_from_bom")) {
                let pid=j_string(inst,"partId");
                if m_len(pid) {
                    let q=j_integer(part_qty,pid);
                    if q==0 {cg_push(part_order,pid);}
                    cg_j_int(part_qty,pid,q+1);
                    let rn=j_string(inst,"name");if !m_len(rn) {rn=j_string(inst,"id");}
                    let prev=j_string(part_refs,pid);
                    if m_len(prev) {cg_j_text(part_refs,pid,m_cat(prev,m_cat(", ",rn)));}
                    else {cg_j_text(part_refs,pid,rn);}
                }
            }
            inst=load64(inst+24);
        }
        let pi=0;
        while pi<cg_count(part_order) {
            let pid=cg_at(part_order,pi);
            let pt=cm_bom_find_item_rec(j_get(project,"items"),pid);
            let qty=j_integer(part_qty,pid);
            if pt && !j_value(j_get(pt,"exclude_from_bom")) {
                let bid=j_string(pt,"pcbBoardId");
                if m_len(bid) && elec && cm_pcb_find_board(elec,bid) {
                    cg_j_int(board_qty,bid,j_integer(board_qty,bid)+qty);
                }else if !j_get(linked_parts,pid) {
                    let proc=j_string(pt,"procurement");
                    if !m_len(proc) {proc="manufactured";}
                    let kd="mechanical";
                    if m_eq(proc,"purchased") {kd="hardware";}
                    cg_push(raw,cm_bom_make_row(
                        m_cat("part/",pid),kd,j_string(pt,"category"),qty,
                        j_string(part_refs,pid),j_string(pt,"name"),"","",
                        cad_part_material(pt),proc,
                        j_string(pt,"manufacturer"),j_string(pt,"part_number"),
                        j_string(pt,"supplier"),j_string(pt,"supplier_sku"),
                        cm_bom_cents(j_get(pt,"unit_cost")),
                        j_string(pt,"description"),j_string(pt,"datasheet"),j_string(pt,"notes"),
                        pid,"","","",0));
                }
            }
            pi=pi+1;
        }
    }else {
        let pi=0;
        while pi<cg_count(all_parts) {
            let pt=cg_at(all_parts,pi);
            let pid=j_string(pt,"id");
            if !j_value(j_get(pt,"exclude_from_bom")) {
                let bid=j_string(pt,"pcbBoardId");
                if m_len(bid) && elec && cm_pcb_find_board(elec,bid) {
                    cg_j_int(board_qty,bid,j_integer(board_qty,bid)+1);
                }else if !j_get(linked_parts,pid) {
                    let proc=j_string(pt,"procurement");
                    if !m_len(proc) {proc="manufactured";}
                    let kd="mechanical";
                    if m_eq(proc,"purchased") {kd="hardware";}
                    cg_push(raw,cm_bom_make_row(
                        m_cat("part/",pid),kd,j_string(pt,"category"),1,
                        j_string(pt,"name"),j_string(pt,"name"),"","",
                        cad_part_material(pt),proc,
                        j_string(pt,"manufacturer"),j_string(pt,"part_number"),
                        j_string(pt,"supplier"),j_string(pt,"supplier_sku"),
                        cm_bom_cents(j_get(pt,"unit_cost")),
                        j_string(pt,"description"),j_string(pt,"datasheet"),j_string(pt,"notes"),
                        pid,"","","",0));
                }
            }
            pi=pi+1;
        }
    }

    // 2. Actuators / Smart Servos (grouped by mfg + part_number + display name)
    if target_asm {
        let act_groups=j_object();
        let act_keys=cg_array();
        let act=pc_first(j_get(j_get(target_asm,"data"),"actuators"));
        while act {
            let aid=j_string(act,"id");
            if !j_value(j_get(act,"exclude_from_bom")) && !j_get(linked_acts,aid) {
                let aname=j_string(act,"name");
                if !m_len(aname) {
                    let atype=j_string(act,"type");if !m_len(atype) {atype="servo";}
                    aname=m_cat("Servo Actuator (",m_cat(atype,")"));
                }
                let mfg=j_string(act,"manufacturer");
                let mpn=j_string(act,"part_number");
                let gkey=m_cat(mfg,m_cat("|",m_cat(mpn,m_cat("|",aname))));
                let grp=j_integer(act_groups,gkey);
                if !grp {
                    grp=cg_array();
                    cg_j_int(act_groups,gkey,grp);
                    cg_push(act_keys,gkey);
                }
                cg_push(grp,act);
            }
            act=load64(act+24);
        }
        let gi=0;
        while gi<cg_count(act_keys) {
            let gkey=cg_at(act_keys,gi);
            let grp=j_integer(act_groups,gkey);
            let first=cg_at(grp,0);
            let qty=cg_count(grp);
            let refs="";let ri=0;
            while ri<qty {
                let rname=j_string(cg_at(grp,ri),"id");
                if m_len(refs) {refs=m_cat(refs,m_cat(", ",rname));}else {refs=rname;}
                ri=ri+1;
            }
            let aname=j_string(first,"name");
            if !m_len(aname) {
                if m_len(j_string(first,"part_number")) {aname=j_string(first,"part_number");}
                else {aname=m_cat("Servo ",j_string(first,"id"));}
            }
            let cat=j_string(first,"category");if !m_len(cat) {cat="Actuator";}
            let proc=j_string(first,"procurement");if !m_len(proc) {proc="purchased";}
            let row_id=m_cat("actuator/",j_string(first,"id"));
            if sources {cg_j_int(sources,row_id,grp);}
            cg_push(raw,cm_bom_make_row(
                row_id,"actuator",cat,qty,refs,aname,"","",
                j_string(first,"material"),proc,
                j_string(first,"manufacturer"),j_string(first,"part_number"),
                j_string(first,"supplier"),j_string(first,"supplier_sku"),
                cm_bom_cents(j_get(first,"unit_cost")),
                j_string(first,"description"),j_string(first,"datasheet"),j_string(first,"notes"),
                j_string(first,"part_id"),j_string(first,"id"),"","",0));
            gi=gi+1;
        }
    }

    // 3. PCB Boards
    let purchased_boards=j_object();
    if elec {
        let bs=cm_pcb_boards(elec);
        let b=pc_first(bs);
        while b {
            let bid=j_string(b,"id");
            if !j_value(j_get(b,"exclude_from_bom")) {
                let qty=j_integer(board_qty,bid);
                if qty<=0 {qty=1;}
                let proc=j_string(b,"procurement");
                if !m_len(proc) {proc="manufactured";}
                if m_eq(proc,"purchased") {cg_j_int(purchased_boards,bid,1);}
                let desc=j_string(b,"description");
                if !m_len(desc) {
                    let wh=m_take(16);cm_pcb_board_size_um(b,wh);
                    let wmm=load64(wh)/1000;let hmm=load64(wh+8)/1000;
                    desc=m_cat(m_int(wmm),m_cat("x",m_cat(m_int(hmm)," mm, 2-layer FR-4")));
                }
                let bname=j_string(b,"name");if !m_len(bname) {bname=bid;}
                cg_push(raw,cm_bom_make_row(
                    m_cat("pcb/",bid),"pcb-assembly","PCB",qty,bname,bname,"","","FR-4",proc,
                    j_string(b,"manufacturer"),j_string(b,"part_number"),
                    j_string(b,"supplier"),j_string(b,"supplier_sku"),
                    cm_bom_cents(j_get(b,"unit_cost")),
                    desc,j_string(b,"datasheet"),j_string(b,"notes"),
                    "","","",bid,0));
            }
            b=load64(b+24);
        }

        // Determine if any component sits exclusively on a purchased board (collapse if so)
        let comp_board=j_object();
        let comp_unpurchased=j_object();
        let brd=pc_first(bs);
        while brd {
            let is_pur=j_get(purchased_boards,j_string(brd,"id"))!=0;
            let pl=pc_first(j_get(brd,"placements"));
            while pl {
                let cid=j_string(pl,"component_id");
                if !is_pur {cg_j_int(comp_unpurchased,cid,1);}
                cg_j_int(comp_board,cid,1);
                pl=load64(pl+24);
            }
            brd=load64(brd+24);
        }

        // 4. Electrical Components (grouped by value + footprint + mfg + part_number)
        let el_groups=j_object();
        let el_keys=cg_array();
        let comp=pc_first(j_get(elec,"components"));
        while comp {
            let cid=j_string(comp,"id");
            let on_only_pur=j_get(comp_board,cid) && !j_get(comp_unpurchased,cid);
            if !j_value(j_get(comp,"exclude_from_bom")) && !j_get(linked_comps,cid) && !on_only_pur {
                let val=j_string(comp,"value");
                let fp=j_string(comp,"footprint");
                let mfg=j_string(comp,"manufacturer");
                let mpn=j_string(comp,"part_number");
                let gkey=m_cat(val,m_cat("|",m_cat(fp,m_cat("|",m_cat(mfg,m_cat("|",mpn))))));
                if !m_len(val) && !m_len(fp) && !m_len(mpn) {
                    gkey=m_cat(gkey,m_cat("|",j_string(comp,"reference")));
                }
                let grp=j_integer(el_groups,gkey);
                if !grp {
                    grp=cg_array();
                    cg_j_int(el_groups,gkey,grp);
                    cg_push(el_keys,gkey);
                }
                cg_push(grp,comp);
            }
            comp=load64(comp+24);
        }
        let ei=0;
        while ei<cg_count(el_keys) {
            let gkey=cg_at(el_keys,ei);
            let grp=j_integer(el_groups,gkey);
            let first=cg_at(grp,0);
            let qty=cg_count(grp);
            let refs="";let ri=0;
            while ri<qty {
                let rref=j_string(cg_at(grp,ri),"reference");
                if !m_len(rref) {rref=j_string(cg_at(grp,ri),"id");}
                if m_len(refs) {refs=m_cat(refs,m_cat(", ",rref));}else {refs=rref;}
                ri=ri+1;
            }
            let val=j_string(first,"value");
            let fp=j_string(first,"footprint");
            let nm=val;if !m_len(nm) {nm=j_string(first,"part_number");}if !m_len(nm) {nm=refs;}
            let proc=j_string(first,"procurement");if !m_len(proc) {proc="purchased";}
            let cat=j_string(first,"category");if !m_len(cat) {cat="Electronic";}
            let row_id=m_cat("comp/",j_string(first,"id"));
            if sources {cg_j_int(sources,row_id,grp);}
            cg_push(raw,cm_bom_make_row(
                row_id,"electrical",cat,qty,refs,nm,val,fp,
                j_string(first,"material"),proc,
                j_string(first,"manufacturer"),j_string(first,"part_number"),
                j_string(first,"supplier"),j_string(first,"supplier_sku"),
                cm_bom_cents(j_get(first,"unit_cost")),
                j_string(first,"description"),j_string(first,"datasheet"),j_string(first,"notes"),
                j_string(first,"part_id"),"",j_string(first,"id"),"",0));
            ei=ei+1;
        }
    }

    // 5. Custom off-the-shelf hardware / extra BOM lines (`doc.bom.items`)
    if bom_obj {
        let row=pc_first(j_get(bom_obj,"items"));
        while row {
            if !j_value(j_get(row,"exclude_from_bom")) {
                let kd=j_string(row,"kind");if !m_len(kd) {kd="hardware";}
                let proc=j_string(row,"procurement");if !m_len(proc) {proc="purchased";}
                let qty=j_integer(row,"quantity");if qty<=0 {qty=1;}
                let nm=j_string(row,"name");if !m_len(nm) {nm=j_string(row,"id");}
                cg_push(raw,cm_bom_make_row(
                    j_string(row,"id"),kd,j_string(row,"category"),qty,
                    j_string(row,"references"),nm,j_string(row,"value"),j_string(row,"footprint"),
                    j_string(row,"material"),proc,
                    j_string(row,"manufacturer"),j_string(row,"part_number"),
                    j_string(row,"supplier"),j_string(row,"supplier_sku"),
                    cm_bom_cents(j_get(row,"unit_cost")),
                    j_string(row,"description"),j_string(row,"datasheet"),j_string(row,"notes"),
                    j_string(row,"part_id"),j_string(row,"actuator_id"),j_string(row,"component_id"),"",1));
            }
            row=load64(row+24);
        }
    }

    return cm_bom_append_summary(raw,currency,scope);
}

// --- JSON & Schema Helpers ---
fn cm_netlist_electrical(project) {
    if !project || j_kind(project)!=4 {return 0;}
    let elec=j_get(project,"electrical");
    if elec && j_kind(elec)==4 {return elec;}
    return 0;
}

fn cm_netlist_arr(elec,key) {
    if !elec {return 0;}
    let a=j_get(elec,key);
    if a && j_kind(a)==3 {return a;}
    return 0;
}

fn cm_netlist_find_component(elec,wanted) {
    if !elec || !wanted || !m_len(wanted) {return 0;}
    let c=pc_first(cm_netlist_arr(elec,"components"));
    while c {
        if m_eq(j_string(c,"id"),wanted) || m_eq(j_string(c,"reference"),wanted) {return c;}
        c=load64(c+24);
    }
    return 0;
}

// --- Unit Conversion & Schema Accessors ---
fn cm_pcb_mm_to_um(jval,fallback_um) {
    if !jval {return fallback_um;}
    let saved=cg_error;cg_error=0;
    let nm=cg_number(jval);
    if cg_error {cg_error=saved;return fallback_um;}
    cg_error=saved;
    return nm/1000;
}

fn cm_pcb_boards(elec) {
    if !elec {return 0;}
    let bs=j_get(elec,"boards");
    if bs && j_kind(bs)==3 && pc_first(bs) {return bs;}
    let single=j_get(elec,"pcb");
    if single && j_kind(single)==4 {
        let arr=j_array();
        j_add(arr,0,j_parse(j_encode(single)));
        return arr;
    }
    if bs && j_kind(bs)==3 {return bs;}
    return 0;
}

fn cm_pcb_find_board(elec,wanted) {
    let bs=cm_pcb_boards(elec);
    if !bs {return 0;}
    if !wanted || !m_len(wanted) {return pc_first(bs);}
    let b=pc_first(bs);
    while b {
        if m_eq(j_string(b,"id"),wanted) || m_eq(j_string(b,"name"),wanted) {return b;}
        b=load64(b+24);
    }
    return 0;
}

fn cm_pcb_board_size_um(board,out_wh) {
    let w_um=60000;let h_um=40000;
    if board {
        let sz=j_get(board,"size");
        if sz && j_kind(sz)==3 && cg_j_count(sz)>=2 {
            let p0=pc_first(sz);let p1=load64(p0+24);
            let sw=cm_pcb_mm_to_um(p0,60000);
            let sh=cm_pcb_mm_to_um(p1,40000);
            if sw>0 {w_um=sw;}
            if sh>0 {h_um=sh;}
        }else {
            let bw=cm_pcb_mm_to_um(j_get(board,"width"),0);
            let bh=cm_pcb_mm_to_um(j_get(board,"height"),0);
            if bw>0 && bh>0 {w_um=bw;h_um=bh;}
            else {
                let ol=j_get(board,"outline");
                if ol && j_kind(ol)==3 && cg_j_count(ol)>=3 {
                    let pt=pc_first(ol);let mx=0;let my=0;
                    while pt {
                        let q0=pc_first(pt);
                        if q0 && load64(q0+24) {
                            let vx=cm_pcb_mm_to_um(q0,0);
                            let vy=cm_pcb_mm_to_um(load64(q0+24),0);
                            if vx>mx {mx=vx;}
                            if vy>my {my=vy;}
                        }
                        pt=load64(pt+24);
                    }
                    if mx>0 {w_um=mx;}
                    if my>0 {h_um=my;}
                }
            }
        }
    }
    store64(out_wh,w_um);store64(out_wh+8,h_um);
    return 1;
}
