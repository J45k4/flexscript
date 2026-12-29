import "cad/electrical/kicad.flex";

fn zt_source() {
    let source=j_parse("{\"units\":\"mm\",\"nets\":[\"D\",\"R\"],\"board\":{\"size\":[30,20],\"zone_grid\":0.1,\"layers\":4,\"rules\":{\"remove_islands\":true}}}");
    let parts=j_array();j_add(source,"components",parts);
    j_add(parts,0,j_parse("{\"ref\":\"J1\",\"footprint\":\"HEADER_1X02_P2_54\",\"at\":[5,8],\"value\":\"IO\",\"pins\":{\"1\":\"D\",\"2\":\"R\"}}"));
    j_add(parts,0,j_parse("{\"ref\":\"J2\",\"footprint\":\"HEADER_1X02_P2_54\",\"at\":[5,14],\"reference_offset\":[0,3],\"value\":\"IO\",\"pins\":{\"1\":\"D\",\"2\":\"R\"}}"));
    j_add(source,"zones",j_parse("[{\"id\":\"data\",\"layer\":\"In1.Cu\",\"net\":\"D\",\"outline\":[[0,0],[20,0],[20,20],[0,20]]},{\"id\":\"return\",\"layer\":\"In2.Cu\",\"net\":\"R\",\"outline\":[[0,0],[20,0],[20,20],[0,20]]}]"));
    return source;
}
fn zt_issue(r,code) {
    let p=er_first(j_get(r,"issues"));
    while p {if m_eq(j_string(p,"kind"),code) {return 1;}p=load64(p+24);}
    return 0;
}
fn zt_islands() {
    let s=zt_source();let b=j_get(s,"board");
    j_add(b,"keepouts",j_parse("[{\"kind\":\"zones\",\"layer\":\"In1.Cu\",\"min\":[10,0],\"max\":[11,20]}]"));
    let zones=j_get(s,"zones");
    j_add(zones,0,j_parse("{\"id\":\"attached\",\"layer\":\"In1.Cu\",\"net\":\"D\",\"outline\":[[8,1],[9,1],[9,5],[8,5]]}"));
    let snapshot=j_encode(s);let result=pcb_kicad(s);let r=j_get(result,"checks");
    m_assert(m_eq(j_string(r,"status"),"checks_passed") && j_integer(r,"zone_grid_um")==100,j_encode(r));
    let first=er_first(j_get(r,"zones"));let last=load64(j_get(r,"zones")+40);
    m_assert(j_integer(first,"removed_islands")==1 && cg_j_count(j_get(first,"islands"))==1
        && cg_j_count(j_get(last,"islands"))==1 && cg_j_count(j_get(r,"zone_links"))==1,"Preserve copper joined through a same-net pour");
    m_assert(m_eq(j_encode(s),snapshot),"Island removal changes the computed fill only");
    cg_j_set(j_get(b,"rules"),"remove_islands",j_new(5,0));
    m_assert(zt_issue(pcb_check(s),"isolated_zone_island"),"Report retained unconnected islands");
    last=load64(zones+40);cg_j_text(last,"net","R");
    m_assert(zt_issue(pcb_check(s),"zone_priority_conflict"),"Conflicting same-priority zone polygons");
    cg_j_int(last,"priority",1);
    m_assert(!zt_issue(pcb_check(s),"zone_priority_conflict"),"Higher priority resolves the conflict");
    cg_j_set(last,"outline",j_parse("[[24,1],[26,1],[26,5],[24,5]]"));cg_j_int(last,"priority",0);
    m_assert(!zt_issue(pcb_check(s),"zone_priority_conflict"),"Disjoint polygons can share a priority");
    cg_j_set(b,"zone_grid",j_new(6,"0.07"));m_assert(j_get(pcb_check(s),"error"),"Unsupported fill grid");
}
fn zt_thermal() {
    let s=zt_source();let b=j_get(s,"board");let z=er_first(j_get(s,"zones"));
    j_add(z,"thermal",j_parse("{\"gap\":0.1,\"spoke_width\":0.3}"));
    let r=pcb_check(s);let t=j_get(er_first(j_get(r,"zones")),"thermals");
    m_assert(cg_j_count(t)==2 && j_integer(er_first(t),"spokes")==4 && !zt_issue(r,"zone_thermal_starved"),j_encode(r));
    cg_j_int(j_get(b,"rules"),"min_thermal_spokes",4);
    j_add(b,"keepouts",j_parse("[{\"kind\":\"zone\",\"layer\":\"In1.Cu\",\"min\":[2,7],\"max\":[3.9,9]}]"));
    r=pcb_check(s);m_assert(zt_issue(r,"zone_thermal_starved"),j_encode(r));
    cg_j_set(j_get(z,"thermal"),"spoke_width",j_new(6,"0.25"));
    m_assert(j_get(pcb_check(s),"error"),"Reject spoke widths that cannot fit the grid");
    cg_j_set(b,"zone_grid",j_new(6,"0.05"));r=pcb_kicad(s);
    m_assert(!j_get(r,"error"),j_string(r,"error"));
}
fn zt_layers() {
    let s=zt_source();let b=j_get(s,"board");cg_j_set(s,"zones",j_array());
    j_add(j_get(b,"rules"),"layer_rules",j_parse("[{\"layer\":\"In1.Cu\",\"clearance\":0.5}]"));
    let vias=j_parse("[{\"at\":[20,10],\"net\":\"D\",\"diameter\":0.6,\"drill\":0.3},{\"at\":[21,10],\"net\":\"R\",\"diameter\":0.6,\"drill\":0.3}]");
    j_add(s,"vias",vias);let r=pcb_check(s);
    m_assert(zt_issue(r,"copper_clearance") && zt_issue(r,"via_dangling"),"Via-to-via limits include all common layers");
    j_add(er_first(vias),"layers",j_parse("[\"In2.Cu\",\"B.Cu\"]"));
    m_assert(!zt_issue(pcb_check(s),"copper_clearance"),"Exclude layer outside the shared span");
    j_add(load64(vias+40),"layers",j_parse("[\"F.Cu\",\"In1.Cu\"]"));
    cg_j_set(load64(vias+40),"at",j_parse("[20,10]"));
    r=pcb_check(s);m_assert(!zt_issue(r,"overlapping_drills") && !zt_issue(r,"short_circuit"),"Disjoint physical via spans");
    cg_j_set(load64(vias+40),"layers",j_parse("[\"F.Cu\",\"In2.Cu\"]"));
    r=pcb_check(s);m_assert(zt_issue(r,"overlapping_drills") && zt_issue(r,"short_circuit"),"Short and hole overlap on a shared layer");
}
fn zt_dense() {
    let source=zt_source();let board=j_get(source,"board");
    j_add(j_get(board,"rules"),"min_edge_clearance",j_new(6,"0.5"));
    let holes=j_array();j_add(board,"holes",holes);
    cg_j_set(board,"size",j_parse("[70,60]"));let i=0;
    while i<340 {
        let row=j_object();let xy=j_array();
        j_add(xy,0,j_number(10+(i%20)*3));j_add(xy,0,j_number(4+(i/20)*3));
        j_add(row,"at",xy);j_add(row,"diameter",j_new(6,"0.8"));j_add(holes,0,row);i=i+1;
    }
    let zone=er_first(j_get(source,"zones"));
    cg_j_set(zone,"outline",j_parse("[[0,0],[70,0],[70,60],[0,60]]"));
    let out=pcb_kicad(source);
    m_assert(!j_get(out,"error"),j_string(out,"error"));
    m_assert(m_eq(j_string(j_get(out,"checks"),"status"),"checks_passed"),"Fill a 340-hole plane");
    return out;
}
fn main(argc,argv) {
    zt_islands();zt_thermal();zt_layers();
    let result=zt_dense();
    if argc==2 {m_print(1,j_string(result,"text"));}
    return 0;
}
