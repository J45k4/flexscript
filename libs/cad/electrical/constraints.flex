// All authored board dimensions are millimetres. Compiled profiles use
// integer micrometres except where the field carries an explicit unit.
import "layers.flex";
import "erc-common.flex";

fn pc_setting(o,key,fallback) {
    if !j_get(o,key) {return fallback;}
    return er_flag(o,key);
}
fn pc_default_int(o,key,fallback,low,high) {
    if !j_get(o,key) {return fallback;}
    return er_integer(o,key,low,high);
}
fn pc_fab_size(profile,input,key,fallback,low,high) {
    let v=pc_field(input,key,fallback,low,high);cg_j_int(profile,key,v);return v;
}
fn pc_fab_range(profile,min_key,max_key) {
    if j_integer(profile,min_key)>j_integer(profile,max_key) {
        return cg_fail(m_cat("Contradictory fabrication range: ",min_key));
    }
    return 1;
}
fn pc_board_rules(out,board) {
    let r=j_get(board,"rules");let fab=j_object();j_add(out,"fab",fab);
    let allowed="[\"minimum_width\",\"maximum_width\",\"min_drill\",\"max_drill\",\"min_annular_ring\",\"min_hole_spacing\",\"min_hole_to_copper\",\"min_via_diameter\",\"max_via_diameter\",\"min_microvia_drill\",\"min_microvia_diameter\",\"max_aspect_ratio\",\"min_edge_clearance\",\"min_drill_edge\",\"min_segment_length\",\"max_segment_length\",\"angle_step\",\"check_dangling\",\"remove_islands\",\"allow_blind\",\"allow_buried\",\"allow_microvias\",\"allow_via_in_pad\",\"require_centered_vias\",\"check_courtyards\",\"courtyard_clearance\",\"check_silkscreen\",\"silk_clearance\",\"min_text_height\",\"min_text_thickness\",\"mask_expansion\",\"min_mask_web\",\"tent_vias\",\"min_thermal_spokes\",\"max_diff_skew\",\"copper_um\",\"plating_um\",\"resistivity_nohm_m\",\"max_current_density_a_mm2\",\"max_vias\",\"max_width_mm\",\"max_height_mm\",\"forbidden_layers\",\"layer_rules\"]";
    if r && !pc_fields(r,allowed) {return 0;}
    let min_drill=pc_field(board,"minDrillMm",150,10,50000);
    let skew=pc_field(board,"maxDiffSkewMm",500,0,5000000);
    pc_fab_size(fab,r,"minimum_width",200,10,20000);
    pc_fab_size(fab,r,"maximum_width",20000,10,20000);
    pc_fab_size(fab,r,"min_drill",min_drill,10,50000);
    pc_fab_size(fab,r,"max_drill",50000,10,50000);
    pc_fab_size(fab,r,"min_annular_ring",150,0,5000);
    pc_fab_size(fab,r,"min_via_diameter",0,0,10000);
    pc_fab_size(fab,r,"max_via_diameter",10000,0,10000);
    pc_fab_size(fab,r,"min_microvia_drill",min_drill,10,8000);
    pc_fab_size(fab,r,"min_microvia_diameter",0,0,10000);
    pc_fab_size(fab,r,"max_aspect_ratio",0,0,1000000);
    let spacing=pc_fab_size(fab,r,"min_hole_spacing",0,0,100000);
    cg_j_int(out,"drill_spacing",spacing);
    pc_fab_size(fab,r,"min_hole_to_copper",0,0,100000);
    pc_fab_size(fab,r,"min_edge_clearance",0,0,100000);
    pc_fab_size(fab,r,"min_drill_edge",0,0,100000);
    pc_fab_size(fab,r,"min_segment_length",0,0,5000000);
    pc_fab_size(fab,r,"max_segment_length",5000000,0,5000000);
    pc_fab_size(fab,r,"courtyard_clearance",0,0,100000);
    pc_fab_size(fab,r,"mask_expansion",0,-1000,1000);
    pc_fab_size(fab,r,"min_mask_web",0,0,10000);
    pc_fab_size(fab,r,"silk_clearance",0,0,10000);
    pc_fab_size(fab,r,"min_text_height",0,0,10000);
    pc_fab_size(fab,r,"min_text_thickness",0,0,10000);
    pc_fab_size(fab,r,"max_diff_skew",skew,0,5000000);
    pc_fab_size(fab,r,"max_width_mm",1000000,5000,1000000);
    pc_fab_size(fab,r,"max_height_mm",1000000,5000,1000000);
    if cg_error {return 0;}
    pc_fab_range(fab,"minimum_width","maximum_width");pc_fab_range(fab,"min_drill","max_drill");
    pc_fab_range(fab,"min_via_diameter","max_via_diameter");pc_fab_range(fab,"min_segment_length","max_segment_length");
    let step=er_integer(r,"angle_step",0,90);
    if step && step!=45 && step!=90 {return cg_fail("Track angle_step must be 0, 45 or 90 degrees");}
    cg_j_int(fab,"angle_step",step);
    cg_j_int(fab,"min_thermal_spokes",pc_default_int(r,"min_thermal_spokes",2,1,4));
    cg_j_int(fab,"max_vias",pc_default_int(r,"max_vias",pc_hole_limit(),0,pc_hole_limit()));
    cg_j_int(fab,"copper_um",er_integer(r,"copper_um",1,1000));
    cg_j_int(fab,"plating_um",er_integer(r,"plating_um",1,1000));
    cg_j_int(fab,"resistivity_nohm_m",er_integer(r,"resistivity_nohm_m",1,10000));
    cg_j_int(fab,"max_current_density_a_mm2",er_integer(r,"max_current_density_a_mm2",1,1000000));
    cg_j_int(fab,"check_dangling",pc_setting(r,"check_dangling",1));
    cg_j_int(fab,"remove_islands",pc_setting(r,"remove_islands",0));
    cg_j_int(fab,"check_silkscreen",pc_setting(r,"check_silkscreen",1));
    cg_j_int(fab,"check_courtyards",pc_setting(r,"check_courtyards",1));
    cg_j_int(fab,"tent_vias",pc_setting(r,"tent_vias",1));
    cg_j_int(fab,"allow_via_in_pad",pc_setting(r,"allow_via_in_pad",1));
    cg_j_int(fab,"require_centered_vias",pc_setting(r,"require_centered_vias",0));
    cg_j_int(fab,"allow_blind",pc_setting(r,"allow_blind",1));
    cg_j_int(fab,"allow_buried",pc_setting(r,"allow_buried",1));
    cg_j_int(fab,"allow_microvias",pc_setting(r,"allow_microvias",1));
    let blocked=er_list(r,"forbidden_layers");let mask=0;
    while blocked && !cg_error {
        if j_kind(blocked)!=2 {return cg_fail("forbidden_layers needs copper layer names");}
        mask=mask|pc_layer(out,j_value(blocked));blocked=load64(blocked+24);
    }
    cg_j_int(fab,"forbidden_layers",mask);
    let layer_rules=j_object();j_add(fab,"layers",layer_rules);
    let stack=er_first(j_get(board,"stackup"));let layer_id=0;let count=j_integer(out,"layer_count");
    let explicit=j_object();
    while stack && !cg_error {
        let row=j_object();let name=pc_layer_name(count,layer_id);
        let foil=cg_number(j_get(stack,"thickness"));
        cg_j_int(row,"copper_um",foil/1000);cg_j_int(row,"maximum_width",20000);
        j_add(layer_rules,name,row);stack=load64(stack+24);
        if stack {stack=load64(stack+24);}
        layer_id=layer_id+1;
    }
    let rule=er_list(r,"layer_rules");let layer_gaps=cg_array();let largest=0;
    while rule && !cg_error {
        if !pc_fields(rule,"[\"layer\",\"minimum_width\",\"maximum_width\",\"clearance\",\"copper_um\",\"reference_height\",\"plane_spacing\",\"dielectric_milli\",\"delay_ps_per_mm\"]") {return 0;}
        let name=j_string(rule,"layer");let layer=pc_layer(out,name);
        if !layer || j_get(explicit,name) {return cg_fail("Layer profile needs one record per enabled layer");}
        cg_j_int(explicit,name,1);
        let row=j_get(layer_rules,name);let default_foil=j_integer(fab,"copper_um");
        if !row {row=j_object();j_add(layer_rules,name,row);}else {default_foil=j_integer(row,"copper_um");}
        pc_fab_size(row,rule,"minimum_width",0,0,20000);pc_fab_size(row,rule,"maximum_width",20000,10,20000);
        pc_fab_range(row,"minimum_width","maximum_width");pc_fab_size(row,rule,"clearance",0,0,10000);
        let gap=j_integer(row,"clearance");
        if gap {cg_push(layer_gaps,cg_v(layer,gap,0));largest=pc_max(largest,gap);}
        if j_integer(row,"maximum_width")<j_integer(fab,"minimum_width") || j_integer(row,"minimum_width")>j_integer(fab,"maximum_width") {
            return cg_fail("Layer and board track width ranges do not intersect");
        }
        cg_j_int(row,"copper_um",pc_default_int(rule,"copper_um",default_foil,1,1000));
        pc_fab_size(row,rule,"reference_height",0,0,10000);pc_fab_size(row,rule,"plane_spacing",0,0,10000);
        cg_j_int(row,"dielectric_milli",er_integer(rule,"dielectric_milli",1000,50000));
        cg_j_int(row,"delay_ps_per_mm",er_integer(rule,"delay_ps_per_mm",1,10000));
        rule=load64(rule+24);
    }
    cg_j_int(out,"layer_gaps",layer_gaps);cg_j_int(out,"largest_layer_gap",largest);
    return !cg_error;
}
// A via traverses several layers. Only the common layers can impose a
// spacing constraint between it and another via or pad.
fn pc_pair_margin(board,a,b) {
    let margin=pc_max(pc_rule_margin(board,a),pc_rule_margin(board,b));
    if j_integer(board,"largest_layer_gap")<=margin {return margin;}
    let both=j_integer(a,"layers")&j_integer(b,"layers");
    let gaps=j_integer(board,"layer_gaps");let i=0;
    while i<cg_count(gaps) {
        let rule=cg_at(gaps,i);
        if both&load64(rule) {margin=pc_max(margin,load64(rule+8));}
        i=i+1;
    }
    return margin;
}
fn pc_layer_profile(board,item) {
    return j_get(j_get(j_get(board,"fab"),"layers"),j_string(item,"layer"));
}
fn pc_apply_limits(board,item) {
    let fab=j_get(board,"fab");let layer=pc_layer_profile(board,item);
    if m_eq(j_string(item,"kind"),"track") {
        let minimum=j_integer(fab,"minimum_width");
        if minimum<j_integer(layer,"minimum_width") {minimum=j_integer(layer,"minimum_width");}
        if j_integer(item,"rule_minimum_width")<minimum {cg_j_int(item,"rule_minimum_width",minimum);}
    }
    if j_integer(item,"rule_clearance")<j_integer(layer,"clearance") {cg_j_int(item,"rule_clearance",j_integer(layer,"clearance"));}
    return 1;
}
