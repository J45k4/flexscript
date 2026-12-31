// Standalone adapter. Hosts with an existing MRC index can instead reuse
// the indexed bodies through motor-geometry.flex.
import "motor-geometry.flex";
import "inspection.flex";

fn cm_drive_bound(project,bodies,kind,input) {
    let data=j_get(cad_project_item(project),"data");
    let out=drv_bound_result(data,bodies,kind,input);
    if !j_get(input,"mechanicalChecks") {return out;}
    if !m_eq(kind,"motor") {return drv_invalid(out,"mechanicalChecks","Select a motor review");}
    let queue=cg_array();let report=drv_mounts_plan(project,bodies,input,queue);
    let i=0;
    while i<cg_count(queue) {
        cg_begin();
        let rule=cg_at(queue,i);let detail=j_object();let issues=j_array();
        let problem=cm_geo_validate_check(rule);let passed=0;
        if !problem {
            if m_eq(j_string(rule,"type"),"bearingFit") {passed=cm_bearing_fit(rule,detail,data,bodies,issues);}
            else {passed=cm_assembly_path(rule,detail,data,bodies,issues);}
            if cg_error {problem=cg_error;}
        }
        drv_mounts_record(report,rule,detail,issues,problem,passed);
        cg_begin();i=i+1;
    }
    return drv_add_report(out,report);
}

fn cad_drive_project(project,mesh,kind,input) {
    if !drv_projection_needed(input,kind) {return cad_drive_analyze(kind,input);}
    let data=j_get(cad_project_item(project),"data");
    cg_begin();cg_mesh_budget(j_string(data,"meshBudget"),0);
    let bodies=cm_mrc_build_bodies(project,mesh);
    let report=cm_drive_bound(project,bodies,kind,input);
    cm_mrc_free_bodies(bodies);return report;
}
