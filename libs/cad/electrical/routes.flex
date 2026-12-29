// Route metrics describe all authored tracks and the actual vertical span
// of each via on a net. A branched net is an aggregate, not a path length.
import "pairs.flex";
import "signal.flex";

fn pc_route_index(board,rows) {
    let index=j_object();let net=er_first(j_get(board,"nets"));
    while net && !cg_error {
        let name=j_string(net,"name");let entry=j_object();let metrics=j_object();
        j_add(index,name,entry);cg_j_int(entry,"tracks",cg_array());cg_j_int(entry,"vias",cg_array());
        cg_j_int(entry,"metrics",metrics);cg_j_text(metrics,"net",name);j_add(rows,0,metrics);
        cg_j_int(metrics,"layers",0);cg_j_int(metrics,"trace_um",0);cg_j_int(metrics,"via_um",0);
        cg_j_int(metrics,"via_count",0);cg_j_int(metrics,"length_um",0);
        net=load64(net+24);
    }
    let item=er_first(j_get(board,"copper"));
    while item && !cg_error {
        let kind=j_string(item,"kind");
        if !m_eq(kind,"pad") {
            let data=j_get(index,j_string(item,"net"));let metrics=j_integer(data,"metrics");let len=0;
            if m_eq(kind,"track") {
                cg_push_limit(j_integer(data,"tracks"),item,pc_shape_limit());len=pc_trace_length(item);
                cg_j_int(metrics,"trace_um",j_integer(metrics,"trace_um")+len);
                cg_j_int(metrics,"layers",j_integer(metrics,"layers")|j_integer(item,"layers"));
            }else {
                cg_push_limit(j_integer(data,"vias"),item,pc_hole_limit());len=j_integer(item,"span_um");
                cg_j_int(metrics,"via_count",j_integer(metrics,"via_count")+1);cg_j_int(metrics,"via_um",j_integer(metrics,"via_um")+len);
            }
            cg_j_int(metrics,"length_um",j_integer(metrics,"length_um")+len);
        }
        item=load64(item+24);
    }
    let rated=er_first(j_get(j_integer(board,"rating_context"),"ratings"));
    while rated {
        let data=j_get(index,j_string(rated,"name"));
        if data && j_get(rated,"current_ma") {cg_j_int(data,"load_ma",j_integer(rated,"current_ma"));}
        rated=load64(rated+24);
    }
    return index;
}
fn pc_route_limits(board,entry,rule,issues) {
    let result=j_integer(entry,"metrics");let name=j_string(result,"net");let length=j_integer(result,"length_um");
    let count=j_integer(result,"via_count");let tracks=j_integer(entry,"tracks");let vias=j_integer(entry,"vias");
    let min=pc_field(rule,"min_length",0,0,5000000);let max=pc_field(rule,"max_length",5000000,0,5000000);
    let lo=er_integer(rule,"min_vias",0,pc_hole_limit());let hi=pc_default_int(rule,"max_vias",pc_hole_limit(),0,pc_hole_limit());
    let width=pc_field(rule,"maximum_width",20000,10,20000);
    let diameter=pc_field(rule,"min_via_diameter",0,0,10000);let max_dia=pc_field(rule,"max_via_diameter",10000,0,10000);
    let drill=pc_field(rule,"min_drill",0,0,10000);let ring=pc_field(rule,"min_annular_ring",0,0,5000);
    if lo>hi || min>max || diameter>max_dia || width<pc_field(rule,"minimum_width",0,0,20000) {
        return cg_fail("Inverted net routing constraint");
    }
    if length<min {pc_measure(issues,"route_too_short",name,"length_um",length,min);}
    if j_get(rule,"max_length") && length>max {pc_measure(issues,"route_too_long",name,"length_um",length,max);}
    if count<lo {pc_measure(issues,"too_few_vias",name,"vias",count,lo);}
    if count>hi {pc_measure(issues,"too_many_vias",name,"vias",count,hi);}
    let allowed=j_integer(board,"all_layers");
    if j_get(rule,"allowed_layers") {
        allowed=0;let layer=er_list(rule,"allowed_layers");
        while layer && !cg_error {
            if j_kind(layer)!=2 {return cg_fail("allowed_layers takes a list of active layer names");}
            allowed=allowed|pc_layer(board,j_value(layer));layer=load64(layer+24);
        }
        if !allowed {return cg_fail("Empty allowed_layers rule");}
        let zone=er_first(j_get(board,"zones"));
        while zone && !cg_error {
            if m_eq(j_string(zone,"net"),name) && !(allowed&j_integer(zone,"layers")) {
                pc_issue(issues,"forbidden_layer",j_string(zone,"id"),j_string(zone,"layer"));
            }
            zone=load64(zone+24);
        }
    }
    let i=0;
    while i<cg_count(tracks) && !cg_error {
        let t=cg_at(tracks,i);let actual=j_integer(t,"width");
        if actual>width {pc_measure(issues,"maximum_track_width",j_string(t,"id"),"width_um",actual,width);}
        if !(allowed&j_integer(t,"layers")) {pc_issue(issues,"forbidden_layer",j_string(t,"id"),j_string(t,"layer"));}
        i=i+1;
    }
    i=0;
    while i<count && !cg_error {
        let v=cg_at(vias,i);let d=j_integer(v,"drill");let size=j_integer(v,"radius")*2;let id=j_string(v,"id");
        let ends=pc_layer(board,j_string(v,"start_layer"))|pc_layer(board,j_string(v,"end_layer"));
        if (ends&allowed)!=ends {pc_issue(issues,"forbidden_layer",id,name);}
        if size<diameter {pc_measure(issues,"minimum_via_diameter",id,"diameter_um",size,diameter);}
        if size>max_dia {pc_measure(issues,"maximum_via_diameter",id,"diameter_um",size,max_dia);}
        if d<drill {pc_measure(issues,"min_drill_violation",id,"drill_um",d,drill);}
        if (size-d)/2<ring {pc_measure(issues,"annular_ring",id,"ring_um",(size-d)/2,ring);}
        i=i+1;
    }
    return !cg_error;
}
fn pc_route_review(board,out,issues) {
    let rows=j_array();let index=pc_route_index(board,rows);let net=er_first(j_get(board,"nets"));
    let fab=j_get(board,"fab");let show=j_get(board,"rules") || j_integer(fab,"copper_um") || cg_j_count(j_get(fab,"layers"));
    while net && !cg_error {
        let name=j_string(net,"name");let entry=j_get(index,name);let rule=j_integer(j_get(board,"rules"),name);
        if rule {pc_route_limits(board,entry,rule,issues);}
        if j_get(entry,"load_ma") {show=1;}
        pc_dc_route(board,entry,rule,issues);
        pc_signal_route(board,entry,rule,issues);
        net=load64(net+24);
    }
    if !cg_error {pc_pairs(board,index,out,issues);pc_length_groups(board,index,out,issues);}
    if show || j_get(out,"differential_pairs") || j_get(out,"length_groups") || j_integer(board,"layer_count")>2 {
        j_add(out,"routes",rows);
    }
    return !cg_error;
}
