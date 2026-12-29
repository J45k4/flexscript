import "cad/electrical/review.flex";
fn er_test_code(report,code) {
    let row=er_first(j_get(report,"issues"));
    while row {
        if m_eq(j_string(row,"code"),code) {return 1;}
        row=load64(row+24);
    }
    return 0;
}
fn er_test_power() {
    let doc=j_parse(m_read_file("libs/cad/tests/fixtures/linked-boards.pcad"));
    let e=j_get(doc,"electrical");let comp=er_first(j_get(e,"components"));
    let first=er_first(j_get(comp,"pins"));let second=er_first(j_get(load64(comp+24),"pins"));
    cg_j_text(first,"role","power_out");cg_j_text(second,"role","power_in");
    let before=j_encode(doc);let report=pcad_erc(doc);
    m_assert(m_eq(j_string(report,"status"),"passed") && m_eq(before,j_encode(doc)),j_encode(report));
    cg_j_text(second,"role","power_out");report=pcad_erc(doc);
    m_assert(er_test_code(report,"driver_conflict") && j_integer(report,"errorCount")==1,j_encode(report));
    cg_j_text(first,"role","power_in");cg_j_text(second,"role","power_in");report=pcad_erc(doc);
    m_assert(er_test_code(report,"undriven_power_net") && j_integer(report,"warningCount")==1,j_encode(report));
    cg_j_text(first,"role","power_out");cg_j_int(first,"voltage_mv",5000);cg_j_int(first,"max_current_ma",80);
    cg_j_int(second,"max_mv",3600);cg_j_int(second,"current_ma",120);cg_j_int(e,"power_budget_mw",500);
    report=pcad_erc(doc);
    m_assert(er_test_code(report,"pin_overcurrent") && er_test_code(report,"overvoltage")
        && er_test_code(report,"system_power_budget") && j_integer(report,"declared_power_mw")==600,j_encode(report));
}
fn er_test_legacy() {
    er_test_power();
    let sensor=pcad_erc(j_parse(m_read_file("libs/cad/tests/fixtures/sensor-continuity.pcad")));
    m_assert(m_eq(j_string(sensor,"status"),"passed"),j_encode(sensor));
    return 0;
}

fn er_test_signals() {
    let e=j_parse("{\"components\":[{\"id\":\"a\",\"reference\":\"A\",\"pins\":[{\"id\":\"q\",\"role\":\"input\"}]},{\"id\":\"b\",\"reference\":\"B\",\"pins\":[{\"id\":\"p\",\"role\":\"input\",\"vih_mv\":2400,\"vil_mv\":800}]}],\"nets\":[{\"id\":\"d\",\"name\":\"D\",\"endpoints\":[{\"component_id\":\"a\",\"pin_id\":\"q\"},{\"component_id\":\"b\",\"pin_id\":\"p\"}]}]}");
    let a=er_first(j_get(e,"components"));let pin=er_first(j_get(a,"pins"));let net=er_first(j_get(e,"nets"));
    m_assert(er_test_code(electrical_erc(e),"undriven_input"),"Two inputs do not drive a net");
    cg_j_text(pin,"role","open_drain");
    m_assert(er_test_code(electrical_erc(e),"missing_pull_up"),"Open drain requires an explicit pull-up");
    j_add(net,"pull_up",j_new(5,1));cg_j_int(pin,"voh_mv",2100);cg_j_int(pin,"vol_mv",900);
    let r=electrical_erc(e);
    m_assert(er_test_code(r,"logic_high") && er_test_code(r,"logic_low") && !er_test_code(r,"missing_pull_up"),j_encode(r));
    cg_j_int(pin,"voh_mv",2400);cg_j_int(pin,"vol_mv",800);
    j_add(e,"pin_conflicts",j_parse("[{\"a\":\"input\",\"b\":\"open_drain\",\"severity\":\"warning\"}]"));
    r=electrical_erc(e);m_assert(er_test_code(r,"pin_conflict") && j_integer(r,"warningCount")==1,j_encode(r));
    j_add(pin,"no_connect",j_new(5,1));cg_j_text(net,"class_id","bad");
    j_add(j_get(net,"endpoints"),0,j_parse("{\"component_id\":\"missing\",\"pin_id\":\"q\"}"));
    j_add(j_get(e,"nets"),0,j_parse("{\"id\":\"d2\",\"name\":\"D\",\"endpoints\":[{\"component_id\":\"a\",\"pin_id\":\"q\"}]}"));
    r=electrical_erc(e);
    m_assert(er_test_code(r,"missing_net_class") && er_test_code(r,"no_connect_connected") && er_test_code(r,"duplicate_net_name")
        && er_test_code(r,"multi_net_pin") && er_test_code(r,"dangling_endpoint") && er_test_code(r,"single_pin_net"),j_encode(r));
}
fn er_test_sheets() {
    let doc=j_parse(m_read_file("libs/cad/tests/fixtures/sensor-continuity.pcad"));let e=j_get(doc,"electrical");
    let parent=er_first(j_get(e,"sheets"));let child=j_parse("{\"id\":\"child\",\"parent_id\":\"sensor-system\",\"ports\":[{\"name\":\"V\",\"net_id\":\"supply\"}]}");
    j_add(j_get(e,"sheets"),0,child);
    j_add(parent,"sheet_pins",j_parse("[{\"name\":\"V\",\"net_id\":\"supply\",\"sheet_id\":\"child\"}]"));
    j_add(e,"buses",j_parse("[{\"id\":\"data\",\"alias\":\"D\",\"net_ids\":[\"supply\"]}]"));
    j_add(child,"bus_entries",j_parse("[{\"bus_id\":\"data\",\"net_id\":\"supply\"}]"));
    let report=pcad_electrical_check(doc);
    m_assert(m_eq(j_string(report,"status"),"checks_passed"),j_encode(report));
    cg_j_text(er_first(j_get(child,"ports")),"name","wrong");
    cg_j_text(er_first(j_get(child,"bus_entries")),"net_id","unknown");
    j_add(child,"buses",j_parse("[{\"id\":\"childdata\",\"alias\":\"D\",\"net_ids\":[\"missing\"]}]"));
    cg_j_text(er_first(j_get(parent,"connections")),"net_id","wrong");
    cg_j_text(parent,"parent_id","child");
    let r=pcad_erc(doc);
    m_assert(er_test_code(r,"bus_entry_mismatch") && er_test_code(r,"bus_alias_conflict") && er_test_code(r,"wire_net_mismatch")
        && er_test_code(r,"sheet_cycle"),j_encode(r));
    cg_j_text(parent,"parent_id","unknown");r=pcad_erc(doc);
    m_assert(er_test_code(r,"sheet_port_mismatch") && er_test_code(r,"sheet_pin_mismatch"),j_encode(r));
}
fn er_test_projection() {
    let doc=j_parse(m_read_file("libs/cad/tests/fixtures/linked-boards.pcad"));
    let e=j_get(doc,"electrical");let comp=er_first(j_get(e,"components"));
    let pin=er_first(j_get(comp,"pins"));let pin2=er_first(j_get(load64(comp+24),"pins"));
    cg_j_text(pin,"role","power_out");cg_j_text(pin2,"role","power_out");
    let release=cad_pcad_linked_boards(doc,0);m_assert(release,cg_error);
    let source=j_get(er_first(j_get(release,"boards")),"source");
    let r=pcb_check(source);
    m_assert(m_eq(j_string(r,"status"),"violations") && er_test_code(j_get(r,"erc"),"driver_conflict"),j_encode(r));
    cg_j_text(pin,"role","power_in");cg_j_text(pin2,"role","power_in");
    r=pcad_electrical_check(doc);
    m_assert(m_eq(j_string(r,"status"),"warnings") && er_test_code(j_get(r,"erc"),"undriven_power_net"),j_encode(r));
    cg_j_text(pin,"role","power_out");cg_j_text(comp,"footprint","AXIAL_P7_62");
    let part=er_first(j_get(source,"components"));cg_j_set(j_get(part,"pins"),"1",j_new(0,0));
    let check=pcb_design_check(source,e);let parity=j_get(check,"parity");
    m_assert(er_test_code(parity,"pad_net_mismatch") && er_test_code(parity,"missing_footprint") && er_test_code(parity,"footprint_mismatch"),j_encode(check));
    cg_j_text(part,"ref","R99");m_assert(er_test_code(pcb_parity(source,e),"extra_footprint"),"Extra footprint");
}
fn er_test_required() {
    let doc=j_parse(m_read_file("libs/cad/tests/fixtures/sensor-continuity.pcad"));
    let e=j_get(doc,"electrical");let snapshot=j_encode(doc);
    let r=pcad_electrical_check(doc);
    m_assert(m_eq(j_string(j_get(r,"continuity"),"status"),"checks_passed") && m_eq(snapshot,j_encode(doc)),j_encode(r));
    let mating=er_first(j_get(j_get(e,"harness"),"matings"));
    cg_j_set(mating,"connected",j_new(5,0));
    r=pcad_electrical_check(doc);
    m_assert(m_eq(j_string(r,"status"),"violations") && m_eq(j_string(j_get(r,"erc"),"status"),"passed")
        && !m_eq(j_string(j_get(r,"continuity"),"status"),"checks_passed"),j_encode(r));
    cg_j_set(mating,"connected",j_new(5,1));
    let boards=j_get(e,"boards");let extra=j_parse("{\"id\":\"sealed\",\"name\":\"Sealed\",\"procurement\":\"purchased\"}");
    j_add(boards,0,extra);cg_j_set(e,"required_traces",j_array());r=pcad_electrical_check(doc);
    let module=pnr_find(boards,"sealed");let last=er_first(j_get(r,"boards"));
    while last && load64(last+24) {last=load64(last+24);}
    m_assert(module && m_eq(j_string(r,"status"),"warnings") && m_eq(j_string(last,"status"),"unavailable") && !j_get(last,"drc"),j_encode(r));
}
fn er_test_classes() {
    let doc=j_parse(m_read_file("libs/cad/tests/fixtures/linked-boards.pcad"));
    let e=j_get(doc,"electrical");let net=er_first(j_get(e,"nets"));
    cg_j_text(er_first(j_get(net,"endpoints")),"pin_id","Supply");
    let release=cad_pcad_linked_boards(doc,0);m_assert(release,cg_error);
    let source=j_get(er_first(j_get(release,"boards")),"source");
    m_assert(!j_get(source,"error") && m_eq(j_string(pcad_erc(doc),"status"),"passed"),j_encode(release));
    j_add(e,"net_classes",j_parse("[{\"id\":\"rail\",\"name\":\"Supply\",\"minimum_width\":0.55,\"clearance\":0.25,\"allowed_layers\":[\"F.Cu\"]}]"));
    cg_j_text(net,"class_id","rail");
    j_add(source,"net_rules",j_parse("[{\"net\":\"VCC\",\"minimum_width\":0.1,\"allowed_layers\":[\"F.Cu\",\"B.Cu\"]}]"));
    let snapshot=j_encode(source);let r=pcb_design_check(source,e);let issue=er_first(j_get(r,"issues"));
    m_assert(m_eq(j_string(issue,"kind"),"minimum_track_width") && m_eq(j_string(issue,"severity"),"error")
        && j_integer(issue,"actual")==400 && j_integer(issue,"limit")==550 && m_eq(snapshot,j_encode(source)),j_encode(r));
    let profile=er_first(j_get(e,"net_classes"));
    j_add(j_get(profile,"allowed_layers"),0,j_text("In1.Cu"));
    m_assert(j_get(pcb_design_check(source,e),"error"),"A local rule cannot hide an unknown layer");
    cg_j_set(profile,"allowed_layers",j_parse("[\"F.Cu\"]"));
    j_add(j_get(source,"nets"),0,j_text("phantom"));
    m_assert(er_test_code(pcb_parity(source,e),"extra_board_net"),"Reject a board net absent from the schematic");
}
fn er_test_unknowns() {
    let e=j_parse("{\"components\":[{\"id\":\"U\",\"reference\":\"U1\",\"pins\":[{\"id\":\"v\",\"role\":\"power_in\",\"max_mv\":3600,\"max_current_ma\":250},{\"id\":\"q\",\"role\":\"output\"}]}],\"nets\":[{\"id\":\"p\",\"name\":\"VDD\",\"externally_powered\":true,\"endpoints\":[{\"component_id\":\"U\",\"pin_id\":\"v\"}]}],\"power_budget_mw\":500}");
    let r=electrical_erc(e);
    m_assert(j_integer(r,"directionalPinCount")==2 && j_integer(r,"ratedPinCount")==1
        && er_test_code(r,"unknown_pin_current") && er_test_code(r,"unknown_voltage") && er_test_code(r,"unknown_power")
        && er_test_code(r,"unconnected_pin") && !er_test_code(r,"undriven_power_net"),j_encode(r));
    let net=er_first(j_get(e,"nets"));let ends=j_get(net,"endpoints");
    j_add(ends,0,cg_json_copy(er_first(ends)));
    j_add(j_get(e,"nets"),0,j_parse("{\"id\":\"empty\",\"name\":\"Empty\",\"endpoints\":[]}"));
    r=electrical_erc(e);m_assert(er_test_code(r,"duplicate_endpoint") && er_test_code(r,"empty_net"),j_encode(r));
    cg_j_text(net,"voltage_mv","3300");
    m_assert(er_test_code(electrical_erc(e),"invalid_electrical_model"),"Numeric ratings must use their declared units");
}
fn er_test_library() {
    let doc=j_parse(m_read_file("libs/cad/tests/fixtures/studio-fitted-package.pcad"));
    let e=j_get(doc,"electrical");let def=er_first(j_get(e,"component_definitions"));
    let c=er_first(j_get(e,"components"));let pin=er_first(j_get(def,"pins"));
    cg_j_text(pin,"role","power_out");cg_j_int(pin,"voltage_mv",5000);cg_j_int(pin,"max_current_ma",50);
    cg_j_set(c,"pins",j_parse("[{\"id\":\"power\",\"name\":\"Supply\",\"number\":\"1\"},{\"id\":\"spare\",\"number\":\"2\",\"no_connect\":true}]"));
    let net=er_first(j_get(e,"nets"));cg_j_int(net,"current_ma",250);
    let at=er_first(j_get(er_first(j_get(e,"boards")),"placements"));
    // A pin name and its stable ID name the same pin.
    cg_j_set(at,"pad_pins",j_parse("[\"Supply\",\"spare\"]"));
    let snapshot=j_encode(doc);let report=pcad_electrical_check(doc);
    let first=er_first(j_get(report,"boards"));let erc=j_get(report,"erc");
    m_assert(er_test_code(erc,"pin_overcurrent") && j_integer(erc,"declared_power_mw")==1250 && !j_get(first,"error")
        && m_eq(j_string(j_get(first,"parity"),"status"),"passed") && m_eq(snapshot,j_encode(doc)),j_encode(report));
    cg_j_set(at,"pad_pins",j_parse("[\"spare\",\"power\"]"));
    report=pcad_electrical_check(doc);first=er_first(j_get(report,"boards"));
    m_assert(er_test_code(j_get(first,"parity"),"pad_map_mismatch"),j_encode(report));
}
fn er_test_invalid_fields() {
    let doc=j_parse(m_read_file("libs/cad/tests/fixtures/sensor-continuity.pcad"));
    let e=j_get(doc,"electrical");let c=er_first(j_get(e,"components"));
    let terminal=er_first(j_get(c,"terminals"));let net=er_first(j_get(e,"nets"));
    cg_j_text(terminal,"pin_id","missing");
    m_assert(er_test_code(electrical_erc(e),"missing_terminal_pin"),"Validate terminals without a physical trace request");
    cg_j_text(terminal,"pin_id","power");
    let first=er_first(j_get(er_first(j_get(e,"sheets")),"connections"));
    let ends=cg_json_copy(j_get(first,"ends"));cg_j_set(first,"ends",j_array());
    j_add(j_get(first,"ends"),0,cg_json_copy(er_first(ends)));j_add(j_get(first,"ends"),0,cg_json_copy(er_first(ends)));
    m_assert(er_test_code(electrical_erc(e),"wire_self_connection"),"Reject a wire from one pin to itself");
    cg_j_text(net,"pull_down","false");
    m_assert(er_test_code(electrical_erc(e),"invalid_electrical_model"),"Boolean flags must be typed even on passive nets");
}
fn er_test_partial_loads() {
    let doc=j_parse(m_read_file("libs/cad/tests/fixtures/linked-boards.pcad"));
    let e=j_get(doc,"electrical");let comp=er_first(j_get(e,"components"));
    let first=er_first(j_get(comp,"pins"));let second=er_first(j_get(load64(comp+24),"pins"));
    let third=er_first(j_get(load64(load64(comp+24)+24),"pins"));
    cg_j_text(first,"role","power_out");cg_j_int(first,"voltage_mv",3300);
    cg_j_text(second,"role","power_in");cg_j_int(second,"current_ma",100);cg_j_text(third,"role","power_in");
    cg_j_int(e,"power_budget_mw",500);let r=electrical_erc(e);let issue=er_first(j_get(r,"issues"));
    m_assert(m_eq(j_string(r,"status"),"warnings") && er_test_code(r,"partial_load")
        && m_eq(j_string(issue,"netName"),"VCC") && j_integer(issue,"missingLoads")==1,j_encode(r));
    cg_j_int(er_first(j_get(e,"nets")),"current_ma",200);
    r=electrical_erc(e);m_assert(!er_test_code(r,"partial_load") && er_test_code(r,"system_power_budget")
        && j_integer(r,"declared_power_mw")==660,j_encode(r));
}
fn main(argc,argv) {
    er_test_legacy();er_test_signals();er_test_sheets();er_test_projection();
    er_test_required();er_test_classes();er_test_unknowns();er_test_library();er_test_invalid_fields();er_test_partial_loads();return 0;
}
