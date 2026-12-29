import "cad/electrical/kicad.flex";
import "cad/electrical/render.flex";
import "cad/electrical/cad.flex";

fn pattern_source() {
    let source=j_parse("{\"units\":\"mm\",\"nets\":[\"D\"],\"board\":{\"size\":[40,30],\"layers\":4,\"thickness\":1.6}}");
    let board=j_get(source,"board");
    j_add(board,"stackup",j_parse("[{\"thickness\":0.035},{\"thickness\":0.165,\"type\":\"prepreg\",\"material\":\"FR4\",\"epsilonR\":4.2},{\"thickness\":0.035},{\"thickness\":1.13,\"type\":\"core\"},{\"thickness\":0.035},{\"thickness\":0.165,\"type\":\"prepreg\"},{\"thickness\":0.035}]"));
    j_add(board,"rules",j_parse("{\"min_mask_web\":0.1,\"mask_expansion\":0.025,\"tent_vias\":false,\"layer_rules\":[{\"layer\":\"B.Cu\",\"minimum_width\":0.3,\"clearance\":0.27}]}"));
    j_add(board,"texts",j_parse("[{\"text\":\"Mixed connector\",\"at\":[36,24],\"align\":\"right\",\"size\":1.2,\"thickness\":0.2},{\"text\":\"B\",\"at\":[34,10],\"layer\":\"B.SilkS\",\"rotation\":90}]"));
    j_add(board,"keepouts",j_parse("[{\"name\":\"RF\",\"kind\":\"all\",\"min\":[3,3],\"max\":[6,6],\"layer\":\"F.Cu\"},{\"name\":\"Socket\",\"kind\":\"component\",\"min\":[22,10],\"max\":[26,20],\"layer\":\"back\",\"excludeRef\":\"J1\"}]"));
    let parts=j_array();j_add(source,"components",parts);
    let part=j_parse("{\"ref\":\"J1\",\"footprint\":\"Mixed\",\"value\":\"Test\",\"at\":[24,15],\"rotation\":90,\"side\":\"back\",\"reference_offset\":[6,0],\"pins\":{\"1\":\"D\",\"2\":\"D\",\"3\":null}}");
    let pattern=j_parse("{\"footprint\":\"Mixed\",\"min\":[-4.5,-2],\"max\":[5.5,2],\"height\":3.5,\"pads\":[]}");
    let pads=j_get(pattern,"pads");
    j_add(pads,0,j_parse("{\"number\":\"A1\",\"at\":[-3,0],\"shape\":\"rect\",\"size\":[2,1]}"));
    j_add(pads,0,j_parse("{\"number\":\"A1\",\"at\":[0,0],\"shape\":\"oval\",\"size\":[3,1.6],\"drillXY\":[1.9,0.8]}"));
    j_add(pads,0,j_parse("{\"number\":\"\",\"at\":[4,0],\"shape\":\"oval\",\"size\":[1.8,1.2],\"drillXY\":[1.8,1.2]}"));
    j_add(part,"landPattern",pattern);j_add(parts,0,part);
    j_add(source,"net_rules",j_parse("[{\"net\":\"D\",\"minimum_width\":0.301,\"maximum_width\":0.35,\"clearance\":0.33}]"));
    j_add(source,"tracks",j_parse("[{\"net\":\"D\",\"start\":[24,18],\"end\":[24,15],\"width\":0.301,\"layer\":\"B.Cu\"}]"));
    return source;
}
fn pattern_has(text,term) {
    let count=m_len(text);let n=m_len(term);let i=0;
    while i+n<=count {
        let j=0;while j<n && load8(text+i+j)==load8(term+j) {j=j+1;}
        if j==n {return 1;}i=i+1;
    }
    return 0;
}
fn pattern_status(r,key) {
    let issue=er_first(j_get(r,"issues"));
    while issue {if m_eq(j_string(issue,"kind"),key) {return 1;}issue=load64(issue+24);}
    return 0;
}
fn pattern_verify() {
    let s=pattern_source();let snapshot=j_encode(s);let board=pc_compile(s);m_assert(!cg_error,cg_error);
    let rect=er_first(j_get(board,"copper"));let plated=load64(rect+24);let hole=er_first(j_get(board,"holes"));
    m_assert(j_integer(rect,"layers")==2 && j_integer(rect,"rect")==1 && j_integer(rect,"ax")==23500
        && j_integer(rect,"by")==19000 && pc_point_close(23500,19000,rect,0,0),"Back-side rectangular pad corners");
    m_assert(j_integer(plated,"layers")==15 && j_integer(plated,"width")==1600 && j_integer(plated,"height")==3000
        && j_integer(hole,"ring_um")==400 && j_integer(hole,"drill")==800,"Rotated plated slot and annular ring");
    m_assert(cg_j_count(j_get(board,"holes"))==2 && j_integer(load64(hole+24),"footprint_hole"),"NPTH counted once");
    let r=pcb_kicad_project(s);let report=j_get(r,"checks");let text=j_string(r,"text");
    m_assert(m_eq(j_string(report,"status"),"checks_passed"),j_encode(r));
    m_assert(pattern_has(text,"(pad \"A1\" smd rect") && pattern_has(text,"(pad \"A1\" thru_hole oval")
        && pattern_has(text,"(drill oval 0.800000 1.900000)") && pattern_has(text,"(width 0.301000)")
        && pattern_has(text,"np_thru_hole oval") && !pattern_has(text,"(footprint \"Mount\""),"Export uses physical pad numbers and dimensions");
    m_assert(pattern_has(text,"(keepout (tracks not_allowed)") && pattern_has(text,"(gr_text \"Mixed connector\"")
        && pattern_has(text,"(stackup") && pattern_has(text,"(epsilon_r 4.200000)") && pattern_has(text,"(tenting")
        && pattern_has(j_string(r,"rules_text"),"(min 0.301000mm)") && j_parse(j_string(r,"project_text")),"Portable setup, constraints and graphics");
    let pixels=pcb_render_rgb(s,416,316,"B.Cu");m_assert(pixels,cg_error);
    m_assert(load8(pixels+(151*416+248)*3)==0xf7 && load8(pixels+(119*416+252)*3)==0x71,"Slot void and rectangular copper rendered");
    m_assert(j_get(pc_cad(board,"connector"),"error"),"Reject a mechanical approximation of a plated slot");
    m_assert(m_eq(snapshot,j_encode(s)),"Pattern compilation and checks leave the design unchanged");
    let fp=j_get(er_first(j_get(s,"components")),"landPattern");
    j_add(fp,"courtyard",j_parse("[-2,-1,2,1]"));
    m_assert(pattern_status(pcb_check(s),"courtyard_excludes_pad"),"Check an embedded pattern courtyard");
    cg_j_text(j_get(er_first(j_get(s,"components")),"pins"),"3","D");
    m_assert(j_get(pcb_check(s),"error"),"NPTH has no electrical pin");
    s=pattern_source();cg_j_text(j_get(er_first(j_get(s,"components")),"landPattern"),"footprint","Wrong");
    m_assert(j_get(pcb_check(s),"error"),"Reject mismatched authored footprints");
}
fn pattern_faults() {
    let s=pattern_source();let netlist=pcb_netlist(s);
    let part=er_first(j_get(netlist,"components"));let pad=er_first(j_get(part,"pins"));
    m_assert(pad && m_eq(j_string(pad,"number"),"A1") && m_eq(j_string(load64(pad+24),"number"),"A1")
        && m_eq(j_string(load64(pad+24),"slot"),"2"),j_encode(netlist));
    cg_j_set(j_get(er_first(j_get(s,"components")),"pins"),"2",j_new(0,0));
    m_assert(pattern_status(pcb_check(s),"conflicting_pad_nets"),"One physical pad number must have one net");
    s=pattern_source();let tracks=j_get(s,"tracks");let rules=j_get(j_get(s,"board"),"rules");
    j_add(tracks,0,j_parse("{\"net\":\"D\",\"start\":[24,16],\"end\":[30,16],\"width\":0.301,\"layer\":\"B.Cu\"}"));
    let report=pcb_check(s);m_assert(pattern_status(report,"track_dangling") && !j_integer(report,"connections_needed"),j_encode(report));
    j_add(rules,"check_dangling",j_new(5,0));m_assert(!pattern_status(pcb_check(s),"track_dangling"),"Dangling copper policy");
    j_add(j_get(s,"nets"),0,j_text("short"));
    j_add(tracks,0,j_parse("{\"net\":\"short\",\"start\":[26,16],\"end\":[26,16],\"width\":0.3,\"layer\":\"B.Cu\"}"));
    report=pcb_check(s);
    m_assert(pattern_status(report,"short_circuit") && pattern_status(report,"zero_length_track"),j_encode(report));
}
fn main(argc,argv) {
    pattern_verify();pattern_faults();
    if argc==2 {
        let r=pcb_kicad_project(pattern_source());m_assert(!j_get(r,"error"),j_string(r,"error"));
        m_print(1,j_string(r,load64(argv+8)));
    }
    return 0;
}
