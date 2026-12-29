// Optional KiCad sidecars. Keep the board usable on its own and expose the
// portable subset of the Flexscript limits for an independent DRC run.
fn pc_kproject(board) {
    let p=j_parse("{\"board\":{\"design_settings\":{\"meta\":{\"version\":2}}},\"meta\":{\"version\":3,\"filename\":\"board.kicad_pro\"},\"net_settings\":{\"meta\":{\"version\":5},\"classes\":[{\"name\":\"Default\",\"priority\":2147483647}]}}");
    let r=j_object();let f=j_get(board,"fab");let margin=j_integer(board,"clearance");
    j_add(j_get(j_get(p,"board"),"design_settings"),"rules",r);
    j_add(er_first(j_get(j_get(p,"net_settings"),"classes")),"clearance",pc_mm(margin));
    j_add(r,"min_clearance",pc_mm(margin));
    j_add(r,"min_track_width",pc_mm(j_integer(f,"minimum_width")));
    j_add(r,"min_through_hole_diameter",pc_mm(j_integer(f,"min_drill")));
    j_add(r,"min_via_annular_width",pc_mm(j_integer(f,"min_annular_ring")));
    j_add(r,"min_via_diameter",pc_mm(j_integer(f,"min_via_diameter")));
    j_add(r,"min_microvia_diameter",pc_mm(j_integer(f,"min_microvia_diameter")));
    j_add(r,"min_microvia_drill",pc_mm(j_integer(f,"min_microvia_drill")));
    j_add(r,"min_hole_clearance",pc_mm(j_integer(f,"min_hole_to_copper")));
    j_add(r,"min_hole_to_hole",pc_mm(j_integer(f,"min_hole_spacing")));
    j_add(r,"min_copper_edge_clearance",pc_mm(pc_max(margin,j_integer(f,"min_edge_clearance"))));
    j_add(r,"min_silk_clearance",pc_mm(j_integer(f,"silk_clearance")));
    j_add(r,"min_text_height",pc_mm(j_integer(f,"min_text_height")));
    j_add(r,"min_text_thickness",pc_mm(j_integer(f,"min_text_thickness")));
    cg_j_int(r,"min_resolved_spokes",j_integer(f,"min_thermal_spokes"));
    j_add(r,"use_height_for_length_calcs",j_new(5,1));
    return j_encode(p);
}
// KiCad conditions interpret wildcards and quoted expressions. Do not turn
// a literal net into a wildcard pattern or interpolate executable syntax.
fn pc_kliteral(text) {
    let i=0;
    while i<m_len(text) {
        let c=load8(text+i);
        if c<32 || c==34 || c==39 || c==42 || c==63 || c==92 {return 0;}
        i=i+1;
    }
    return 1;
}
fn pc_kconstraint(b,name,condition,layer,key,lo,hi) {
    m_text(b,"(rule ");m_text(b,pc_quoted(name));
    if m_len(layer) {m_text(b," (layer ");m_text(b,pc_quoted(layer));m_text(b,")");}
    if m_len(condition) {m_text(b," (condition ");m_text(b,pc_quoted(condition));m_text(b,")");}
    m_text(b," (constraint ");m_text(b,key);
    if lo {m_text(b," (min ");m_text(b,pc_number(lo));m_text(b,"mm)");}
    if hi {m_text(b," (max ");m_text(b,pc_number(hi));m_text(b,"mm)");}
    m_text(b,"))\n");return 0;
}
fn pc_kwidths(b,board,row,name,condition) {
    let f=j_get(board,"fab");let lo=j_integer(f,"minimum_width");let hi=j_integer(f,"maximum_width");
    if row {
        lo=pc_max(lo,pc_field(row,"minimum_width",lo,10,20000));
        hi=pc_min(hi,pc_field(row,"maximum_width",20000,10,20000));
    }
    if row || hi<20000 {pc_kconstraint(b,m_cat(name," width"),condition,"","track_width",lo,hi);}
    let layers=j_get(f,"layers");let layer=load64(layers+16);
    while layer && !cg_error {
        let id=load64(layer+32);let a=pc_max(lo,j_integer(layer,"minimum_width"));
        let z=pc_min(hi,j_integer(layer,"maximum_width"));
        if a!=lo || z!=hi {
            pc_kconstraint(b,m_cat(name,m_cat(" width on ",id)),condition,id,"track_width",a,z);
        }
        layer=load64(layer+24);
    }
    return 0;
}
fn pc_kgap(list,name,condition,layer,minimum) {
    let item=m_take(32);store64(item,minimum);store64(item+8,name);store64(item+16,condition);store64(item+24,layer);
    cg_push(list,item);return 1;
}
fn pc_karea_rules(b,board) {
    let list=j_integer(board,"keepouts");let i=0;let count=j_integer(board,"layer_count");
    while i<cg_count(list) {
        let box=cg_at(list,i);let j=0;let mask=load64(box+32);let flags=load64(box+56);
        if pc_kdraw_only(box) {
            let ref=j_string(load64(box+48),"excludeRef");
            if !pc_kliteral(ref) {return cg_fail("Cannot express a wildcard reference exemption in KiCad");}
            while j<count {
                if mask&pc_layer_bit(count,j) {
                    let name=pc_karea(i,j);let layer=pc_layer_name(count,j);
                    let inside=m_cat(" && A.intersectsArea('",m_cat(name,"')"));
                    if flags&1 {
                        let query=m_cat("A.Type == 'Footprint' && A.Reference != '",m_cat(ref,m_cat("'",inside)));
                        pc_kconstraint(b,m_cat(name," component"),query,layer,"disallow footprint",0,0);
                    }
                    if flags&8 {
                        let query=m_cat("A.Type == 'Pad' && !A.memberOfFootprint('",m_cat(ref,m_cat("')",inside)));
                        pc_kconstraint(b,m_cat(name," pads"),query,layer,"disallow pad",0,0);
                    }
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    return 1;
}
fn pc_krules(board,skipped) {
    let b=m_buffer();m_text(b,"(version 1)\n");
    let gaps=cg_array();let margin=j_integer(board,"clearance");let fab=j_get(board,"fab");
    let rule_set=j_get(board,"rules");let entry=0;if rule_set {entry=load64(rule_set+16);}
    pc_kwidths(b,board,0,"Board","");
    let layer=load64(j_get(fab,"layers")+16);
    while layer {
        let id=load64(layer+32);let gap=j_integer(layer,"clearance");
        if gap>margin {pc_kgap(gaps,id,"",id,gap);}
        layer=load64(layer+24);
    }
    while entry && !cg_error {
        let net=j_value(entry);let name=j_string(net,"net");
        if pc_kliteral(name) {
            let condition=m_cat("A.NetName == '",m_cat(name,"'"));
            if j_get(net,"minimum_width") || j_get(net,"maximum_width") {pc_kwidths(b,board,net,name,condition);}
            if j_get(net,"clearance") {
                let gap=pc_clearance_rule(net);
                if gap>margin {pc_kgap(gaps,name,m_cat(condition,m_cat(" || B.NetName == '",m_cat(name,"'"))),"",gap);}
            }
        }else {j_add(skipped,0,j_text(name));}
        entry=load64(entry+24);
    }
    // Later matching rules win in KiCad. Put the largest clearance last.
    let n=cg_count(gaps);let i=0;
    if n {pc_sort_bounds(load64(gaps+16),m_take(n*8),0,n);}
    while i<n && !cg_error {
        let g=cg_at(gaps,i);
        pc_kconstraint(b,m_cat(load64(g+8)," clearance"),load64(g+16),load64(g+24),"clearance",load64(g),0);i=i+1;
    }
    pc_karea_rules(b,board);
    return m_data(b);
}
fn pc_kbundle(board,out) {
    let skipped=j_array();
    cg_j_text(out,"project_filename","board.kicad_pro");cg_j_text(out,"project_text",pc_kproject(board));
    cg_j_text(out,"rules_filename","board.kicad_dru");cg_j_text(out,"rules_text",pc_krules(board,skipped));
    if er_first(skipped) {j_add(out,"skipped_rule_nets",skipped);}
    return !cg_error;
}
