import "../motor-project.flex";

fn drive_stack_project() {
    let doc=cad_project_new("Drive plates");
    m_assert(cad_project_add_primitive(doc,"native-sketch-1","rectangle",cg_v(0,0,0),cg_v(4000000,4000000,0)),cg_error);
    doc=cad_project_add_extrusion(doc,"native-sketch-1",1,3000000,"newBody");m_assert(doc,cg_error);
    doc=cad_project_add_item(doc,"assembly");
    let data=j_parse("{\"instances\":[{\"id\":\"a\",\"partId\":\"native-part-1\"},{\"id\":\"b\",\"partId\":\"native-part-1\",\"transform\":{\"translation\":{\"x\":0,\"y\":0,\"z\":3.25}}}]}");
    cg_j_set(cad_project_item(doc),"data",data);
    cg_j_set(doc,"mechanical",j_parse("{\"rules\":{\"checks\":[{\"id\":\"slide\",\"type\":\"assemblyPath\",\"axis\":\"z\",\"target\":\"b\",\"side\":\"positive\",\"against\":[\"a\"]}]}}"));
    return doc;
}

fn test_drive_stack_mesh() {
    let doc=drive_stack_project();let mesh=cad_project_mesh(doc);m_assert(j_value(j_get(mesh,"closed")),cg_error);
    let s=j_parse("{\"terms\":[{\"probe\":{\"negative\":\"a\",\"positive\":\"b\",\"axis\":\"z\",\"originMm\":[2,2,3.10],\"radiusMm\":1,\"samples\":8},\"sign\":1,\"minusMm\":0.05,\"plusMm\":0.01}],\"minMm\":0.2}");
    let orig=j_encode(s);
    let r=cad_drive_project(doc,mesh,"tolerance_stack",s);
    if !drv_ready(r) {m_print(2,j_encode(r));}
    m_assert(drv_ready(r),"actual world-space gap");
    m_assert(f64_eq(drv_get(r,"nominalMm"),cad_f64_frac(1,4)),"0.25 mm between plates");
    m_assert(f64_lt(cad_f64_abs(f64_sub(drv_get(r,"worstMinMm"),cad_f64_frac(1,5))),cad_f64_pow10(-10)),"0.2 mm worst case");
    m_assert(m_eq(orig,j_encode(s)),"probe leaves input intact");
    m_assert(!drv_ready(cad_drive_analyze("tolerance_stack",s)),"mesh required");
    let profile=j_object();j_add(profile,"tolerance_stack",s);j_add(profile,"mechanicalChecks",j_parse("[\"slide\"]"));
    r=cad_drive_project(doc,mesh,"motor",profile);
    m_assert(drv_ready(j_get(r,"assembly")),"positive insertion");
    m_assert(!drv_ready(r),"other studies unverified");
    let term=drv_first(j_get(s,"terms"));let probe=j_get(term,"probe");
    cg_j_int(probe,"radiusMm",12);r=cad_drive_project(doc,mesh,"tolerance_stack",s);
    m_assert(m_eq(j_string(r,"status"),"unverified") && !j_get(r,"nominalMm"),"missed rays do not pass");
    cg_j_text(probe,"axis","t");r=cad_drive_project(doc,mesh,"tolerance_stack",s);
    m_assert(!j_value(j_get(r,"ok")),"invalid axis");
    return 0;
}
fn main() {
    test_drive_stack_mesh();m_print(1,"PASS drive-project\n");return 0;
}
