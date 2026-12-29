import "cad/electrical/kicad.flex";
fn fab_has(r,code) {
    let item=er_first(j_get(r,"issues"));
    while item {
        if m_eq(j_string(item,"kind"),code) {return 1;}
        item=load64(item+24);
    }
    return 0;
}
fn fab_source() {
    return j_parse("{\"units\":\"mm\",\"nets\":[\"D\"],\"board\":{\"size\":[50,30]},\"components\":[{\"ref\":\"R1\",\"footprint\":\"SMD_1206_OVAL\",\"at\":[10,10],\"value\":\"1k\",\"rotation\":90,\"pins\":{\"1\":\"D\",\"2\":null}},{\"ref\":\"R2\",\"footprint\":\"SMD_1206_OVAL\",\"at\":[40,10],\"rotation\":90,\"value\":\"1k\",\"pins\":{\"1\":\"D\",\"2\":null}}],\"tracks\":[{\"layer\":\"F.Cu\",\"net\":\"D\",\"start\":[10,10],\"end\":[40,10],\"width\":0.4},{\"layer\":\"B.Cu\",\"net\":\"D\",\"start\":[20,10],\"end\":[21,10],\"width\":0.4}],\"vias\":[{\"at\":[20,10],\"net\":\"D\",\"diameter\":0.6,\"drill\":0.3},{\"at\":[21,10],\"net\":\"D\",\"diameter\":0.6,\"drill\":0.3}]}");
}
fn fab_limits() {
    let s=fab_source();let b=j_get(s,"board");
    let rules=j_parse("{\"min_drill\":0.3,\"max_drill\":0.3,\"min_annular_ring\":0.15,\"min_hole_spacing\":0.7,\"max_aspect_ratio\":5.334,\"minimum_width\":0.4,\"maximum_width\":0.4,\"angle_step\":90,\"max_vias\":2,\"min_segment_length\":1,\"max_segment_length\":30,\"max_width_mm\":50}");
    j_add(b,"rules",rules);let r=pcb_check(s);
    m_assert(m_eq(j_string(r,"status"),"checks_passed"),j_encode(r));
    cg_j_set(b,"rules",j_parse("{\"min_drill\":0.31,\"min_via_diameter\":0.7,\"min_annular_ring\":0.151,\"min_hole_spacing\":0.701,\"max_aspect_ratio\":5.333,\"maximum_width\":0.39,\"max_segment_length\":29,\"max_width_mm\":49,\"max_vias\":1,\"forbidden_layers\":[\"F.Cu\"]}"));
    r=pcb_check(s);
    m_assert(fab_has(r,"min_drill_violation") && fab_has(r,"annular_ring") && fab_has(r,"hole_to_hole_clearance")
        && fab_has(r,"minimum_via_diameter") && fab_has(r,"drill_aspect_ratio") && fab_has(r,"maximum_track_width")
        && fab_has(r,"long_segment") && fab_has(r,"board_size") && fab_has(r,"too_many_vias") && fab_has(r,"forbidden_layer"),j_encode(r));
    cg_j_set(b,"rules",j_parse("{\"layer_rules\":[{\"layer\":\"F.Cu\",\"minimum_width\":0.42}],\"max_drill\":0.29,\"max_via_diameter\":0.59,\"angle_step\":45,\"min_segment_length\":35,\"allow_via_in_pad\":false}"));
    cg_j_set(er_first(j_get(s,"tracks")),"end",j_parse("[40,10.1]"));
    cg_j_set(er_first(j_get(s,"vias")),"at",j_parse("[10,10]"));
    r=pcb_check(s);
    m_assert(fab_has(r,"track_angle") && fab_has(r,"minimum_track_width") && fab_has(r,"via_in_pad")
        && fab_has(r,"short_segment") && fab_has(r,"max_drill_violation") && fab_has(r,"maximum_via_diameter"),j_encode(r));
    cg_j_set(b,"rules",j_parse("{\"min_drill\":0.5,\"max_drill\":0.4}"));m_assert(j_get(pcb_check(s),"error"),"Contradictory constraints rejected");
    cg_j_set(b,"rules",j_parse("{\"unknown_constraint\":0.2}"));m_assert(j_get(pcb_check(s),"error"),"Never ignore unknown profile rules");
    cg_j_set(b,"rules",j_parse("{\"allow_blind\":false,\"allow_buried\":false,\"allow_microvias\":false}"));
    cg_j_int(b,"layers",4);
    let via=er_first(j_get(s,"vias"));j_add(via,"layers",j_parse("[\"F.Cu\",\"In1.Cu\"]"));
    j_add(load64(via+24),"layers",j_parse("[\"In1.Cu\",\"In2.Cu\"]"));
    m_assert(fab_has(pcb_check(s),"via_type_not_allowed"),"Board profile rejects blind and buried vias");
    cg_j_text(via,"type","micro");m_assert(fab_has(pcb_check(s),"via_type_not_allowed"),"Microvias can be forbidden independently");
}

fn fab_placement() {
    let source=fab_source();let b=j_get(source,"board");let p=er_first(j_get(source,"components"));let second=load64(p+24);
    let regions=j_parse("[{\"name\":\"channel\",\"kind\":\"track\",\"min\":[17,9],\"max\":[18,11],\"layer\":\"B.Cu\"},{\"name\":\"far\",\"kind\":\"component\",\"min\":[9,9],\"max\":[11,11],\"excludeRef\":\"R1\"}]");
    j_add(b,"keepouts",regions);
    j_add(b,"registrationChecks",j_parse("[{\"refA\":\"R1\",\"refB\":\"R2\",\"expectedDeltaMm\":[30,0]}]"));
    let r=pcb_check(source);m_assert(m_eq(j_string(r,"status"),"checks_passed"),j_encode(r));
    cg_j_text(er_first(regions),"layer","F.Cu");
    cg_j_set(second,"at",j_parse("[11.9,10]"));
    r=pcb_check(source);
    m_assert(fab_has(r,"courtyard_overlap") && fab_has(r,"keepout_violation") && fab_has(r,"mezzanine_misaligned"),j_encode(r));
    cg_j_text(second,"side","back");r=pcb_check(source);
    m_assert(!fab_has(r,"courtyard_overlap"),"Opposite sides do not share courtyards");
    cg_j_set(second,"courtyard",j_parse("{\"min\":[-0.1,-0.1],\"max\":[1,1]}"));
    m_assert(fab_has(pcb_check(source),"courtyard_excludes_pad"),"Authored courtyard must cover its pads");
    source=fab_source();b=j_get(source,"board");
    cg_j_set(source,"tracks",j_array());cg_j_set(source,"vias",j_array());
    j_add(source,"zones",j_parse("[{\"id\":\"plane\",\"net\":\"D\",\"layer\":\"F.Cu\",\"outline\":[[0,0],[50,0],[50,30],[0,30]]}]"));
    r=pcb_check(source);m_assert(!j_integer(r,"connections_needed"),j_encode(r));
    j_add(b,"keepouts",j_parse("[{\"kind\":\"zone\",\"min\":[24,0],\"max\":[26,30]}]"));
    r=pcb_check(source);
    m_assert(j_integer(r,"connections_needed")==1 && cg_j_count(j_get(er_first(j_get(r,"zones")),"islands"))==2,j_encode(r));
}
fn fab_print() {
    let s=fab_source();let b=j_get(s,"board");
    j_add(b,"texts",j_parse("[{\"id\":\"tag\",\"text\":\"U\",\"at\":[10,10],\"layer\":\"B.SilkS\"}]"));
    let tag=er_first(j_get(b,"texts"));let r=pcb_check(s);
    m_assert(!fab_has(r,"silk_over_pad"),"Back-side text does not clip a front SMD opening");
    cg_j_text(tag,"layer","F.SilkS");
    j_add(j_get(b,"texts"),0,j_parse("{\"text\":\"U\",\"at\":[10,10]}"));j_add(j_get(b,"texts"),0,j_parse("{\"text\":\"Edge\",\"at\":[0,0]}"));
    j_add(b,"rules",j_parse("{\"min_text_height\":1.3,\"min_text_thickness\":0.25,\"mask_expansion\":0.25,\"tent_vias\":false,\"min_mask_web\":0.1}"));
    r=pcb_check(s);
    m_assert(fab_has(r,"silk_off_board") && fab_has(r,"silk_over_pad") && fab_has(r,"silk_overlap")
        && fab_has(r,"silk_text_height") && fab_has(r,"silk_text_thickness") && fab_has(r,"mask_web"),j_encode(r));
    cg_j_set(j_get(b,"rules"),"mask_expansion",j_new(6,"0.81"));
    m_assert(fab_has(pcb_check(s),"mask_bridge"),"Different pad nets share a mask opening");
    cg_j_set(j_get(b,"rules"),"mask_expansion",j_new(6,"-0.8"));
    m_assert(fab_has(pcb_check(s),"mask_aperture_too_small"),"Negative expansion must leave an opening");
}
fn main(argc,argv) {fab_limits();fab_placement();fab_print();return 0;}
