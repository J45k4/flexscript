import "cad/author.flex";
import "cad/project-access.flex";

fn plate_check(doc,count) {
    let mesh=cad_project_mesh(doc);m_assert(!cg_error,cg_error);
    m_assert(j_value(j_get(mesh,"closed")) && cg_stl_valid(mesh),"Plate must be manifold");
    let v=cg_j_count(j_get(mesh,"vertices"));let f=j_integer(mesh,"triangles");
    m_assert(cg_j_count(j_get(mesh,"parts"))==1 && f==2*v-4+4*count,"Through-hole count from Euler characteristic");
    return mesh;
}
fn main() {
    let config=j_parse("{\"kind\":\"perforated-plate\",\"size\":[306.7,217.6,1.079],\"columns\":44,\"rows\":4,\"diameter\":3.54,\"slotLength\":18.96,\"axis\":\"y\",\"yCenters\":[41.8,62.8,154.8,175.8]}");
    let xs=j_array();let i=0;
    while i<44 {
        let c=153350000+5200000+(i-22)*5055000;
        if i<22 {c=153350000-5200000-(21-i)*5055000;}
        j_add(xs,0,cg_json_number(c));i=i+1;
    }
    j_add(config,"xCenters",xs);
    let p=cad_project_set_mesh_budget(cad_project_new("Vent field"),"large");
    let doc=cad_project_add_solid_tool(p,config);m_assert(doc,cg_error);
    let mesh=plate_check(doc,176);
    m_assert(j_integer(mesh,"triangles")==14272,"Expected shared cell borders");
    m_assert(!j_get(cad_project_inspect_source(j_encode(doc)),"readOnly"),"Pattern should remain editable");
    let omit=cad_project_set_generator(doc,"native-tool-1",j_parse("{\"omit\":[0,1,175]}"));
    m_assert(omit,cg_error);plate_check(omit,173);
    let simple=j_parse("{\"kind\":\"perforated-plate\",\"size\":[20,12,2],\"columns\":2,\"rows\":1,\"diameter\":4,\"segments\":4}");
    let diamond=cad_project_add_solid_tool(p,simple);m_assert(diamond,cg_error);
    mesh=plate_check(diamond,2);
    let part=pc_first(j_get(mesh,"parts"));
    m_assert(cg_number(j_get(part,"volume_mm3"))==448000000,"Two diamond openings remove exactly 32 mm3");
    let slot=cad_project_set_generator(diamond,"native-tool-1",j_parse("{\"slotLength\":8,\"segments\":12}"));
    m_assert(slot,cg_error);plate_check(slot,2);
    m_assert(!cad_project_set_generator(slot,"native-tool-1",j_parse("{\"slotLength\":10}")) && cg_error,"Reject touching slots");
    m_assert(!cad_project_set_generator(slot,"native-tool-1",j_parse("{\"xCenters\":[4,2]}")) && cg_error,"Reject unordered centres");
    m_assert(!cad_project_set_generator(slot,"native-tool-1",j_parse("{\"omit\":[1,1]}")) && cg_error,"Reject duplicate omissions");
    m_assert(!cad_project_set_generator(slot,"native-tool-1",j_parse("{\"rows\":20000000}")) && cg_error,"Reject excessive work before allocation");
    return 0;
}
