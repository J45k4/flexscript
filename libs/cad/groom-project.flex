// Take one snapshot of a simulated groom. A native pipeSweep feature per
// guide keeps each path editable in PuppyCAD, even without the simulator.
import "author.flex";
import "groom.flex";

fn cad_project_from_groom(g,name,diameter_um,segments) {
    if cg_error {return 0;}
    let count=cad_groom_guides(g);let samples=cad_groom_samples(g);
    if !count || !samples || !name || !m_len(name) || diameter_um<1 || diameter_um>5000000 ||
        segments<6 || segments>32 {return cg_fail("Expected a groom, part name, diameter in micrometres and 6..32 sides");}
    let triangles=2*segments*samples*count;
    if triangles>cg_triangle_limit || (segments*samples+2)*count>cg_vertex_limit {
        return cg_fail("Guide sweeps exceed the CAD budget");
    }
    let project=cad_project_new(name);
    if triangles>100000 {project=cad_project_set_mesh_budget(project,"xl");}
    else if triangles>10000 {project=cad_project_set_mesh_budget(project,"large");}
    if !project {return 0;}
    let part=cad_project_part(project);let data=j_get(part,"data");
    let nodes=pc_nodes(part);let roots=j_get(j_get(data,"cad"),"rootNodeIds");
    let order=j_get(j_get(data,"tree"),"orderedNodeIds");
    let i=0;
    while i<count && cg_step() {
        let id=m_cat("guide-",m_int(i+1));
        let feature=j_object();let points=j_array();
        cg_j_text(feature,"id",id);cg_j_text(feature,"type","pipeSweep");
        cg_j_text(feature,"name",m_cat("Guide ",m_int(i+1)));cg_j_text(feature,"operation","newBody");
        j_add(feature,"diameterMm",cg_json_number(diameter_um*1000));
        cg_j_int(feature,"segments",segments);
        let k=0;
        while k<samples && cg_step() {
            let p=cad_groom_point(g,i,k);if !p {return 0;}
            let point=j_array();let axis=0;
            while axis<24 {
                j_add(point,0,cg_json_number(load64(p+axis)));axis=axis+8;
            }
            j_add(points,0,point);k=k+1;
        }
        j_add(feature,"points",points);
        j_add(nodes,0,feature);j_add(roots,0,j_text(id));j_add(order,0,j_text(id));
        i=i+1;
    }
    if cg_error {return 0;}
    // Validate the completed snapshot just once, without rebuilding all
    // earlier guides for each new feature.
    return pc_check_feature_mesh(project,1);
}
