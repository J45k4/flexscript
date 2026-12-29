// Public imperative and v4 APIs. Run the native test with --xl for the
// 1,037,760-triangle case. The ordinary regression uses the large budget.
import "cad/author.flex";

fn budget_check(mesh,count) {
    m_assert(!cg_error,cg_error);
    m_assert(j_value(j_get(mesh,"closed")) && j_integer(mesh,"triangles")==count,"Panel topology changed");
    return 0;
}
fn main(argc,argv) {
    let size=32;let budget="large";
    if argc>1 && m_eq(load64(argv+8),"--xl") {size=120;budget="xl";}
    let config=j_parse("{\"size\":[720,540,2],\"diameter\":2.5,\"segments\":16}");
    cg_j_int(config,"columns",size);cg_j_int(config,"rows",size);
    let count=72*size*size+8*size;
    m_assert(cad_begin_with_budget(budget),cg_error);
    let solid=cad_perforated_plate(config);m_assert(solid,cg_error);
    let mesh=cad_mesh(solid,"panel","Panel","#87B3AB");budget_check(mesh,count);
    let vertices=j_get(mesh,"vertices");let indices=j_get(pc_first(j_get(mesh,"parts")),"triangles");
    m_assert(cg_j_count(vertices)==2*(16*size*size+(size+1)*(size+1)),"Unexpected shared panel borders");
    let mark=m_mark();
    m_assert(cad_begin_with_budget(budget),cg_error);
    let shape=cad_indexed_mesh(vertices,indices);m_assert(!cg_error,cg_error);
    budget_check(cad_mesh(shape,"solid","Solid","#87B3AB"),count);
    m_reset(mark);

    let project=cad_project_set_mesh_budget(cad_project_new("Panel"),budget);
    let doc=cad_project_add_mesh(project,vertices,indices,"newBody");m_assert(doc,cg_error);
    let sub=m_mark();let preview=cad_project_roll_to(doc,0);m_assert(preview,cg_error);
    m_assert(!cad_project_set_mesh(preview,"native-mesh-1",vertices,indices) && cg_error,"Rollback leaked");
    m_reset(sub);
    let hidden=cad_project_suppress_feature(doc,"native-mesh-1",1);m_assert(hidden,cg_error);
    m_assert(j_value(j_get(pc_find(pc_nodes(cad_project_part(hidden)),"native-mesh-1"),"suppressed")),"Missing suppression");
    m_reset(sub);
    m_assert(cad_project_add_item(doc,"assembly"),cg_error);
    m_reset(mark);

    // Numeric indexed input is a pair of arrays. Keep it entirely in memory.
    let buf=m_buffer();if size==120 {m_reserve_file(buf,67108864);}
    m_text(buf,"[");j_write(buf,vertices);m_text(buf,",");j_write(buf,indices);m_text(buf,"]");
    m_assert(cad_begin_with_budget(budget),cg_error);
    let repaired=cad_repair_indexed(m_data(buf),0);m_assert(repaired,cg_error);
    m_assert(cg_count(repaired)==count,"Repair lost geometry");
    budget_check(cad_mesh(repaired,"repaired","Repaired","#87B3AB"),count);
    return 0;
}
