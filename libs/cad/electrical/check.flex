// Headless layout checks. Include electrical intent for ERC and pin parity.
import "zones.flex";
import "sweep.flex";
import "mask.flex";
import "parity.flex";
import "routes.flex";
fn pc_root(parents,i) {
    let row=parents+i*8;let next=load64(row);
    while next!=i {
        let root=load64(parents+next*8);store64(row,root);
        i=root;row=parents+i*8;next=load64(row);
    }
    return i;
}
fn pc_join(parents,a,b) {
    store64(parents+pc_root(parents,b)*8,pc_root(parents,a));return 0;
}
fn pc_overlapping_drills(a,b) {
    let radius=j_integer(a,"drill")/2+j_integer(b,"drill")/2;
    return pc_close(pc_pad_bore(a),pc_pad_bore(b),radius,1);
}
fn pc_pair_clearance(a,b,margin) {
    return pc_close(a,b,j_integer(a,"radius")+j_integer(b,"radius")+margin,1);
}
fn pc_rule_margin(board,item) {
    return pc_max(j_integer(board,"clearance"),j_integer(item,"rule_clearance"));
}
fn pc_narrow_track(item) {
    return m_eq(j_string(item,"kind"),"track") && j_integer(item,"width")<j_integer(item,"rule_minimum_width");
}
fn pc_zone_connect(board,parents,count) {
    let total=count+j_integer(board,"zone_island_count");let i=count;
    while i<total {store64(parents+i*8,i);i=i+1;}
    let zone=load64(j_get(board,"zones")+16);
    while zone {
        let islands=j_integer(zone,"islands");i=0;
        while i<cg_count(islands) {
            let island=cg_at(islands,i);let indices=load64(island+8);let index=0;
            while index<cg_count(indices) {
                pc_join(parents,cg_at(indices,index)-1,count+load64(island+24));index=index+1;
            }
            i=i+1;
        }
        zone=load64(zone+24);
    }
    let links=j_get(board,"zone_links");let pair=0;
    if links {pair=load64(links+16);}
    while pair {
        let first=load64(pair+16);let next=load64(first+24);
        pc_join(parents,count+j_value(first),count+j_value(next));pair=load64(pair+24);
    }
    return 0;
}
fn pc_zone_issues(board,parents,pointers,count,issues) {
    let pad_roots=cg_zero_words((count+j_integer(board,"zone_island_count")+7)/8);let i=0;
    while i<count {
        let pad=load64(pointers+i*8);
        if m_eq(j_string(pad,"kind"),"pad") {store8(pad_roots+pc_root(parents,i),1);}
        i=i+1;
    }
    let zone=load64(j_get(board,"zones")+16);
    while zone {
        let islands=j_integer(zone,"islands");let id=j_string(zone,"id");i=0;
        if !cg_count(islands) {pc_issue(issues,"zone_empty",id,"");}
        let thermals=j_get(zone,"thermals");let row=0;if thermals {row=load64(thermals+16);}
        while row {
            let pad=j_string(row,"pad");
            if j_integer(row,"spokes")<j_integer(j_get(board,"fab"),"min_thermal_spokes") {pc_issue(issues,"zone_thermal_starved",id,pad);}
            if j_integer(row,"bypass") {pc_issue(issues,"zone_thermal_bypassed",id,pad);}
            row=load64(row+24);
        }
        while i<cg_count(islands) {
            let index=count+load64(cg_at(islands,i)+24);
            if !load8(pad_roots+pc_root(parents,index)) {pc_issue(issues,"isolated_zone_island",id,m_int(i+1));}
            i=i+1;
        }
        zone=load64(zone+24);
    }
    return 0;
}
fn pc_zone_report(board,out) {
    j_add(out,"zones",pcz_summary(board));
    let links=j_get(board,"zone_links");
    if links {j_add(out,"zone_links",cg_json_copy(links));}
    return 0;
}
fn pc_geometry_report(board) {
    let out=j_object();let issues=cg_json_array();let unrouted=cg_json_array();j_add(out,"issues",issues);j_add(out,"unrouted",unrouted);
    let zones=cg_j_count(j_get(board,"zones"));
    let scope=m_cat(m_int(j_integer(board,"layer_count"))," copper layers. Routing, drills, mask openings and placement.");
    if j_integer(j_get(board,"fab"),"check_silkscreen") {scope=m_cat(scope," Silkscreen uses text envelopes.");}
    if zones {
        if !pc_zone_fill(board) {return pc_error();}
        pc_zone_report(board,out);
        cg_j_int(out,"zone_grid_um",j_integer(board,"grid"));
        scope=m_cat(scope,m_cat(" Copper zones use a ",m_cat(m_int(j_integer(board,"grid"))," µm grid.")));
    }
    if j_integer(board,"quantized") {
        cg_j_int(out,"quantized_dimensions",j_integer(board,"quantized"));
        scope=m_cat(scope," Sub-micrometre coordinates rounded to micrometres. Odd trace widths use a conservative radius.");
    }
    cg_j_text(out,"scope",scope);
    let items=j_get(board,"copper");let total=cg_j_count(items);
    let pointers=m_take(total*8);let parents=m_take((total+j_integer(board,"zone_island_count"))*8);
    let p=load64(items+16);let count=0;let clearance=j_integer(board,"clearance");
    while p && !cg_error {store64(pointers+count*8,p);store64(parents+count*8,count);if pc_edge_clearance(board,p,pc_max(j_integer(j_get(board,"fab"),"min_edge_clearance"),pc_rule_margin(board,p))) {pc_issue(issues,"copper_edge_clearance",j_string(p,"id"),"outline");}
        if pc_narrow_track(p) {
            let row=pc_issue(issues,"minimum_track_width",j_string(p,"id"),j_string(p,"net"));
            cg_j_text(row,"unit","um");cg_j_int(row,"actual",j_integer(p,"width"));cg_j_int(row,"limit",j_integer(p,"rule_minimum_width"));
        }
        count=count+1;p=load64(p+24);
    }
    pc_pair_scan(board,parents,issues,0);
    pc_drill_scan(board,issues,j_integer(board,"drill_spacing"));
    pc_fabrication(board,issues);
    pc_placement_review(board,issues);
    pc_mask_review(board,issues);
    p=load64(j_get(board,"holes")+16);
    while p && !cg_error {cg_step();let radius=j_integer(p,"drill")/2;
        if pc_boundary_clearance(board,p,radius+pc_max(clearance,j_integer(j_get(board,"fab"),"min_drill_edge"))) {pc_issue(issues,"drill_edge_clearance",j_string(p,"id"),"outline");}
        if m_eq(j_string(p,"kind"),"mount") {let c=load64(items+16);while c && !cg_error {cg_step();if j_integer(c,"layers") && pc_mount_keepout(p,c,pc_rule_margin(board,c)) {pc_issue(issues,"mount_copper_clearance",j_string(p,"id"),j_string(c,"id"));}c=load64(c+24);}}
        p=load64(p+24);
    }
    if zones {pc_zone_connect(board,parents,count);pc_zone_issues(board,parents,pointers,count,issues);}
    if cg_error {return pc_error();}
    let needed=pc_connections(board,parents,pointers,count,issues,unrouted);
    pc_route_review(board,out,issues);
    cg_j_int(out,"connections_needed",needed);cg_j_text(out,"status",pc_drc_status(issues,needed));
    if cg_error {return pc_error();}
    return out;
}
fn pc_check(board) {
    return pc_check_intent(board,j_get(j_integer(board,"source_record"),"electrical"));
}
fn pc_check_intent(board,e) {
    let source=j_integer(board,"source_record");let erc=0;
    if e {
        e=er_resolved(e);if cg_error {return pc_error();}
        erc=er_check(e);if cg_error {return pc_error();}
        cg_j_int(board,"rating_context",erc);
    }
    let out=pc_geometry_report(board);
    if cg_error {return out;}
    if e {
        ep_merge(out,erc,ep_compare(source,e,0));
        if cg_error {return pc_error();}
        cg_j_text(out,"scope",m_cat(j_string(out,"scope")," Includes electrical pin roles, declared ratings and schematic parity."));
    }
    return out;
}
fn pcb_check(source) {let board=pc_compile(source);if cg_error {return pc_error();}return pc_check(board);}

// A spanning forest of actual touching shapes, indexed in native input order.
// Route tracing needs a path even when copper connects different intended nets.
fn pcb_copper_links(source) {return pc_copper_links(pc_compile(source));}
fn pc_copper_links(board) {
    if cg_error {return pc_error();}
    let links=cg_json_array();
    let count=cg_j_count(j_get(board,"copper"));
    let pointers=m_take(count*8);let parents=m_take(count*8);
    let item=load64(j_get(board,"copper")+16);
    let index=0;
    while item {
        if pc_edge_clearance(board,item,0) {
            cg_fail("Copper extends beyond this board's outline");
            return pc_error();
        }
        store64(pointers+index*8,item);
        store64(parents+index*8,index);
        index=index+1;
        item=load64(item+24);
    }
    let hole=load64(j_get(board,"holes")+16);
    while hole && !cg_error {
        if j_get(board,"outline_edges") && pc_boundary_clearance(board,hole,j_integer(hole,"drill")/2) {
            cg_fail(m_cat("A drill exceeds this board's outline: ",j_string(hole,"id")));
        }
        if m_eq(j_string(hole,"kind"),"mount") {
            let i=0;
            while i<count && !cg_error {
                cg_step();
                let shape=load64(pointers+i*8);
                if j_integer(shape,"layers") && pc_mount_clearance(hole,shape,0) {
                    cg_fail("A mounting hole intersects this board's copper");
                }
                i=i+1;
            }
        }
        hole=load64(hole+24);
    }
    pc_pair_scan(board,parents,0,links);
    if cg_error {return pc_error();}
    let result=j_object();
    cg_j_int(result,"count",count);
    j_add(result,"links",links);
    if cg_j_count(j_get(board,"zones")) {
        if !pc_zone_fill(board) {return pc_error();}
        pc_zone_report(board,result);
    }
    return result;
}


// One board's spacing pairs, indexed in the same order as the copper forest.
// Bit j on row i means shapes i and j are within the declared clearance.
// Copper is independent of intent here. Consumers compare the mapped net IDs.
fn pc_copper_spacing(board) {
    let field=j_get(board,"copper");let margins=j_array();
    let wide=cg_j_count(field)>63;let blocked_indices=j_array();let thin_indices=j_array();
    let pairs=j_array();let holes=j_array();let obstacles=0;let narrow=0;
    let copper=cg_zero_words(cg_j_count(field));let drills=cg_zero_words(cg_j_count(field));
    if !pc_spacing_scan(board,copper,drills) {return pc_error();}
    let a=load64(field+16);let i=0;
    while a && !cg_error {
        let margin=pc_rule_margin(board,a);
        j_add(margins,0,j_number(margin));
        if pc_narrow_track(a) {
            if wide {j_add(thin_indices,0,j_number(i));}else {narrow=narrow|(1<<i);}
        }
        j_add(pairs,0,pc_spacing_row(copper,i,wide));j_add(holes,0,pc_spacing_row(drills,i,wide));
        let mount=load64(j_get(board,"holes")+16);
        let blocked=pc_edge_clearance(board,a,margin);
        while mount && !blocked && !cg_error {
            cg_step();
            if j_integer(a,"layers") && m_eq(j_string(mount,"kind"),"mount") && pc_mount_keepout(mount,a,margin) {blocked=1;}
            mount=load64(mount+24);
        }
        if wide {
            if blocked {j_add(blocked_indices,0,j_number(i));}
        }else {
            if blocked {obstacles=obstacles|(1<<i);}
        }
        a=load64(a+24);i=i+1;
    }
    let out=j_object();j_add(out,"copper",pairs);j_add(out,"drills",holes);
    j_add(out,"margins",margins);
    if wide {
        cg_j_text(out,"encoding","index_lists");j_add(out,"obstacles",blocked_indices);j_add(out,"narrow",thin_indices);
    }else {cg_j_int(out,"obstacles",obstacles);cg_j_int(out,"narrow",narrow);}
    return out;
}
