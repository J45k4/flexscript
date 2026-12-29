import "cad/electrical/review.flex";
fn rt_has(r,code) {
    let issue=er_first(j_get(r,"issues"));
    while issue {if m_eq(j_string(issue,"kind"),code) {return 1;}issue=load64(issue+24);}
    return 0;
}
fn rt_board() {
    let src=j_parse("{\"units\":\"mm\",\"nets\":[\"D_P\",\"D_N\"],\"board\":{\"size\":[50,30]}}");
    j_add(src,"components",j_parse("[{\"ref\":\"R1\",\"footprint\":\"SMD_1206_OVAL\",\"at\":[10,10],\"value\":\"1k\",\"rotation\":90,\"pins\":{\"1\":\"D_P\",\"2\":\"D_N\"}},{\"ref\":\"R2\",\"footprint\":\"SMD_1206_OVAL\",\"at\":[40,10],\"rotation\":90,\"value\":\"1k\",\"pins\":{\"1\":\"D_P\",\"2\":\"D_N\"}}]"));
    j_add(src,"tracks",j_parse("[{\"layer\":\"F.Cu\",\"net\":\"D_P\",\"start\":[10,10],\"end\":[40,10],\"width\":0.4},{\"layer\":\"F.Cu\",\"net\":\"D_N\",\"start\":[40,13],\"end\":[25,13],\"width\":0.4},{\"layer\":\"F.Cu\",\"net\":\"D_N\",\"start\":[25,13],\"end\":[10,13],\"width\":0.4}]"));
    return src;
}
fn rt_pairs() {
    let s=rt_board();let b=j_get(s,"board");
    let pair=j_parse("{\"positive\":\"D_P\",\"negative\":\"D_N\",\"min_gap\":2.6,\"max_gap\":2.6,\"max_skew\":0,\"max_uncoupled\":0}");
    let list=j_array();j_add(list,0,pair);j_add(b,"differential_pairs",list);
    j_add(b,"length_groups",j_parse("[{\"name\":\"bus\",\"nets\":[\"D_P\",\"D_N\"],\"max_skew\":0.1}]"));
    let r=pcb_check(s);let summary=er_first(j_get(r,"differential_pairs"));
    m_assert(m_eq(j_string(r,"status"),"checks_passed") && summary && !j_integer(summary,"uncoupled_positive_um")
        && !j_integer(summary,"uncoupled_negative_um") && !j_integer(summary,"skew_um"),j_encode(r));
    cg_j_set(pair,"min_gap",j_new(6,"2.601"));cg_j_set(pair,"max_gap",j_number(3));
    r=pcb_check(s);m_assert(rt_has(r,"diff_pair_min_gap"),j_encode(r));
    cg_j_set(pair,"min_gap",j_number(2));cg_j_set(pair,"max_gap",j_new(6,"2.599"));
    r=pcb_check(s);m_assert(rt_has(r,"diff_pair_uncoupled"),j_encode(r));
    cg_j_set(pair,"max_gap",j_number(3));
    let tracks=j_get(s,"tracks");let last=load64(tracks+40);
    cg_j_set(last,"end",j_parse("[11,13]"));
    r=pcb_check(s);summary=er_first(j_get(r,"differential_pairs"));
    m_assert(rt_has(r,"diff_pair_skew") && rt_has(r,"length_group_skew") && j_integer(summary,"uncoupled_positive_um")==1000,j_encode(r));
    cg_j_text(last,"layer","B.Cu");m_assert(rt_has(pcb_check(s),"diff_pair_layer_change"),"Layer change detected");
    cg_j_set(b,"differential_pairs",j_array());r=pcb_check(s);
    m_assert(rt_has(r,"diff_pair_skew"),"PuppyCAD name-based differential pair fallback");
    cg_j_set(b,"differential_pairs",j_parse("[{\"positive\":\"D_P\",\"negative\":\"missing\"}]"));
    m_assert(j_get(pcb_check(s),"error"),"Unknown differential net must fail");
}
fn rt_signals() {
    let s=rt_board();let b=j_get(s,"board");
    j_add(b,"rules",j_parse("{\"copper_um\":35,\"resistivity_nohm_m\":17,\"layer_rules\":[{\"layer\":\"F.Cu\",\"reference_height\":0.2,\"dielectric_milli\":4000}]}"));
    j_add(s,"net_rules",j_parse("[{\"net\":\"D_P\",\"current_ma\":300,\"max_current_density_a_mm2\":20,\"max_drop_mv\":10,\"target_ohm\":50,\"tolerance_ohm\":2,\"max_delay_ps\":160,\"rise_time_ps\":300,\"max_flight_permille\":500}]"));
    let r=pcb_check(s);let m=er_first(j_get(r,"routes"));
    m_assert(j_integer(m,"density_limited_ma")==280 && j_integer(m,"series_resistance_uohm")==36429
        && j_integer(m,"series_drop_mv")==11 && j_integer(m,"delay_ps")==161 && j_integer(m,"min_impedance_mohm")==45432,j_encode(r));
    m_assert(rt_has(r,"impedance_out_of_range") && rt_has(r,"propagation_delay") && rt_has(r,"flight_time_ratio")
        && rt_has(r,"voltage_drop") && rt_has(r,"current_density"),j_encode(r));
    let rule=er_first(j_get(s,"net_rules"));
    cg_j_int(rule,"current_ma",250);cg_j_int(rule,"tolerance_ohm",5);cg_j_int(rule,"max_delay_ps",161);cg_j_int(rule,"rise_time_ps",1000);
    r=pcb_check(s);m_assert(m_eq(j_string(r,"status"),"checks_passed"),j_encode(r));
    let limited=cg_json_copy(s);cg_j_int(j_get(j_get(limited,"board"),"rules"),"max_current_density_a_mm2",10);
    let constrained=pcb_check(limited);
    m_assert(rt_has(constrained,"current_density") && j_integer(er_first(j_get(constrained,"routes")),"density_limited_ma")==140,
        "A net rule cannot relax the manufacturer's current density constraint");
    cg_j_int(b,"layers",4);cg_j_text(er_first(j_get(s,"tracks")),"layer","In2.Cu");
    j_add(j_get(j_get(b,"rules"),"layer_rules"),0,j_parse("{\"layer\":\"In2.Cu\",\"plane_spacing\":0.6,\"dielectric_milli\":4000}"));
    r=pcb_check(s);m=er_first(j_get(r,"routes"));
    m_assert(j_integer(m,"min_impedance_mohm")==35000 && j_integer(m,"delay_ps")==201,j_encode(r));
    cg_j_set(b,"rules",j_object());r=pcb_check(s);
    m_assert(rt_has(r,"unknown_delay") && rt_has(r,"unknown_impedance") && rt_has(r,"unknown_conductor_section") && rt_has(r,"unknown_resistivity"),j_encode(r));
}
fn rt_limits() {
    let s=rt_board();
    j_add(s,"net_rules",j_parse("[{\"net\":\"D_P\",\"allowed_layers\":[\"B.Cu\"],\"max_length\":29,\"min_vias\":1,\"maximum_width\":0.39,\"delay_ps_per_mm\":6},{\"net\":\"D_N\",\"min_length\":31,\"delay_ps_per_mm\":7}]"));
    j_add(j_get(s,"board"),"differential_pairs",j_parse("[{\"positive\":\"D_P\",\"negative\":\"D_N\",\"max_skew_ps\":20}]"));
    let r=pcb_check(s);
    m_assert(rt_has(r,"route_too_short") && rt_has(r,"route_too_long") && rt_has(r,"too_few_vias") && rt_has(r,"maximum_track_width")
        && rt_has(r,"forbidden_layer") && rt_has(r,"diff_pair_delay_skew"),j_encode(r));
    let doc=j_parse(m_read_file("libs/cad/tests/fixtures/linked-boards.pcad"));let e=j_get(doc,"electrical");
    let net=er_first(j_get(e,"nets"));cg_j_text(net,"class_id","rail");cg_j_int(net,"voltage_mv",3300);cg_j_int(net,"current_ma",1000);
    j_add(e,"net_classes",j_parse("[{\"id\":\"rail\",\"name\":\"Power\",\"minimum_width\":0.4,\"clearance\":0.2,\"max_current_density_a_mm2\":10,\"max_drop_mv\":1}]"));
    let board=er_first(j_get(e,"boards"));j_add(board,"rules",j_parse("{\"copper_um\":35,\"resistivity_nohm_m\":17}"));
    let review=pcad_electrical_check(doc);r=j_get(er_first(j_get(review,"boards")),"drc");
    m_assert(rt_has(r,"current_density") && rt_has(r,"voltage_drop") && m_eq(j_string(review,"status"),"violations"),j_encode(review));
}
fn main() {rt_pairs();rt_signals();rt_limits();return 0;}
