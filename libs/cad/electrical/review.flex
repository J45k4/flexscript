// Public, headless review. The board-only path requires no mechanical mesh.
import "check.flex";
import "../linked-boards.flex";
import "../continuity.flex";

fn pcb_design_check(source,electrical) {
    let board=pc_compile_for(source,electrical);if cg_error {return pc_error();}
    if !electrical {cg_fail("An electrical design review requires a schematic");return pc_error();}
    return pc_check_intent(board,electrical);
}
fn ep_harness_part(e,id) {
    let wire=er_first(j_get(j_get(e,"harness"),"wires"));
    while wire {
        let end=er_first(j_get(wire,"ends"));
        while end {
            if m_eq(j_string(end,"component_id"),id) {return 1;}
            end=load64(end+24);
        }
        wire=load64(wire+24);
    }
    return 0;
}
fn ep_placed(e,board,id,seen,report) {
    let row=er_list(board,"placements");
    while row && !cg_error {
        let cid=j_string(row,"component_id");let component=pnr_find(j_get(e,"components"),cid);
        if !component || er_flag(component,"exclude_from_board") {
            er_issue(report,"error","extra_footprint","Unknown or excluded component is placed",cid,0,0);
        }else if j_get(seen,cid) {
            er_issue(report,"error","duplicate_footprint","Logical component is placed more than once",cid,0,0);
        }else if j_get(component,"board_id") && !m_eq(j_string(component,"board_id"),id) {
            er_issue(report,"error","wrong_board","Placement is on the wrong board",cid,0,0);
        }
        cg_j_int(seen,cid,1);row=load64(row+24);
    }
    return 0;
}
fn pcad_electrical_check(document) {
    cg_begin();
    let result=j_object();let reports=j_array();let placement=er_report();let seen=j_object();
    let erc=pcad_erc(document);j_add(result,"erc",erc);j_add(result,"boards",reports);j_add(result,"placement",placement);
    let status="checks_passed";
    if j_integer(erc,"warningCount") {status="warnings";}
    if j_integer(erc,"errorCount") {status="violations";}
    cg_begin();let resolved=pcad_resolve(document);let e=j_get(resolved,"electrical");
    if !cg_error && j_get(e,"component_definitions") {e=er_library_defaults(cg_json_copy(e));}
    let list=pc_list(e,"boards",256);let legacy=j_get(e,"pcb");let board=er_first(list);
    if legacy {
        if j_get(e,"boards") || j_kind(legacy)!=4 {cg_fail("Use a single board representation");}
        board=legacy;
    }else {er_index(list,"id",placement,"duplicate_board_id");}
    if !board || cg_error {
        if !cg_error {cg_fail("Board review requires at least one PCB. Use pcad_erc for a schematic alone.");}
        cg_j_text(result,"status","violations");cg_j_text(result,"error",cg_error);return result;
    }
    while board {
        cg_begin();
        let id=j_string(board,"id");if legacy {id="legacy-board";}
        let row=j_object();j_add(reports,0,row);cg_j_text(row,"board_id",id);
        if m_eq(j_string(board,"procurement"),"purchased") && !er_first(j_get(board,"placements"))
            && !er_first(j_get(board,"tracks")) && !er_first(j_get(board,"vias")) && !er_first(j_get(board,"zones")) {
            cg_j_text(row,"status","unavailable");
            cg_j_text(row,"reason","Purchased module has no internal layout to inspect");
            if m_eq(status,"checks_passed") {status="warnings";}
        }else {
            ep_placed(e,board,id,seen,placement);
            let source=pcb_linked_board_model(e,board,legacy,j_array(),1);
            if source && !cg_error {
                let parity=ep_compare(source,e,1);j_add(row,"parity",parity);
                if j_integer(parity,"errorCount") {status="violations";}
                if !cg_error {
                    let compiled=pc_compile(source);
                    if !cg_error {
                        cg_j_int(compiled,"rating_context",erc);
                        let report=pc_geometry_report(compiled);j_add(row,"drc",report);
                        if m_eq(j_string(report,"status"),"violations") {status="violations";}
                        else if m_eq(j_string(report,"status"),"warnings") && m_eq(status,"checks_passed") {status="warnings";}
                    }
                }
            }
            if cg_error || !source {
                if !cg_error {cg_fail("Could not project the board");}
                cg_j_text(row,"error",cg_error);status="violations";
            }
        }
        if legacy {board=0;}else {board=load64(board+24);}
    }
    cg_begin();
    let c=er_first(j_get(e,"components"));
    while c && !cg_error {
        let id=j_string(c,"id");
        if !j_get(seen,id) && !er_flag(c,"exclude_from_board")
            && (j_get(c,"footprint") || j_get(c,"board_id") || !ep_harness_part(e,id)) {
            er_issue(placement,"error","missing_footprint","Component is absent from every board",id,0,0);
        }
        c=load64(c+24);
    }
    if cg_error {er_failure(placement);}
    if j_integer(placement,"errorCount") {status="violations";}
    let requirements=j_get(e,"required_traces");
    if requirements && (j_kind(requirements)!=3 || er_first(requirements)) {
        let paths=pcad_required_traces(resolved);j_add(result,"continuity",paths);
        if !m_eq(j_string(paths,"status"),"checks_passed") {status="violations";}
        cg_begin();
    }
    cg_j_text(result,"status",status);return result;
}
