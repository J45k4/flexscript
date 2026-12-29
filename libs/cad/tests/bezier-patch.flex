import "cad/author.flex";
import "cad/project-access.flex";

fn patch_grid(h) {
    let points=j_array();let y=0;
    while y<4 {
        let row=j_array();let x=0;
        while x<4 {
            let z=0;if x && x!=3 && y && y!=3 {z=h;}
            let p=j_array();j_add(p,0,j_number(x*20));j_add(p,0,j_number(y*10));j_add(p,0,j_number(z));
            j_add(row,0,p);x=x+1;
        }
        j_add(points,0,row);y=y+1;
    }
    return points;
}
fn patch_check(doc) {
    let mesh=cad_project_mesh(doc);m_assert(!cg_error,cg_error);
    m_assert(j_value(j_get(mesh,"closed")) && cg_stl_valid(mesh),"Patch should be closed");
    let part=pc_first(j_get(mesh,"parts"));return cg_number_bounded(j_get(part,"volume_mm3"),1000000);
}
fn main() {
    cg_begin();
    let config=j_parse("{\"kind\":\"bezier-patch\",\"thickness\":5,\"uSegments\":12,\"vSegments\":10}");
    j_add(config,"controls",patch_grid(16));let p=cad_project_new("Patch");
    let doc=cad_project_add_solid_tool(p,config);m_assert(doc,cg_error);
    let initial=j_encode(doc);let id="native-tool-1";
    m_assert(patch_check(doc)==9000000000,"Uniform vertical thickness retains volume");
    let edit=j_parse("{\"thickness\":null}");j_add(edit,"bottom",patch_grid(-10));
    let invalid=cad_project_set_generator(doc,id,edit);m_assert(!invalid && cg_error,"Reject touching rims");
    let bottom=patch_grid(-10);let row=pc_first(bottom);
    while row {
        let point=pc_first(row);
        while point {
            let z=load64(load64(pc_first(point)+24)+24);store64(z+8,j_value(z)-6);
            point=load64(point+24);
        }
        row=load64(row+24);
    }
    cg_j_set(edit,"bottom",bottom);
    let cushion=cad_project_set_generator(doc,id,edit);m_assert(cushion,cg_error);
    let crossing=patch_grid(80);row=pc_first(crossing);
    while row {
        let p=pc_first(row);
        while p {
            let z=load64(load64(pc_first(p)+24)+24);store64(z+8,j_value(z)-6);
            p=load64(p+24);
        }
        row=load64(row+24);
    }
    cg_j_set(edit,"bottom",crossing);
    m_assert(!cad_project_set_generator(doc,id,edit) && m_eq(cg_error,"Bicubic patch intersects itself"),"Detect intersecting skins away from sampled vertices");
    let hidden=cad_project_suppress_feature(doc,id,1);m_assert(hidden,cg_error);
    m_assert(!cad_project_set_generator(hidden,id,j_parse("{\"thickness\":0}")) && cg_error,"Suppression must not hide an invalid edit");
    m_assert(patch_check(cushion)>18000000000,"Independent skins enclose the padding");
    m_assert(m_eq(j_encode(doc),initial),"Original patch changed during edit");
    m_assert(!j_get(cad_project_inspect_source(j_encode(cushion)),"readOnly"),"Cushion is editable");
    let finer=cad_project_set_generator(cushion,id,j_parse("{\"uSegments\":32,\"vSegments\":32}"));m_assert(finer,cg_error);
    m_assert(j_integer(cad_project_mesh(finer),"triangles")==4352,"Mesh density should follow control counts");
    m_assert(!cad_project_set_generator(doc,id,j_parse("{\"uSegments\":999999999}")) && cg_error,"Reject excessive work");
    m_assert(!cad_project_set_generator(doc,id,j_parse("{\"kind\":\"box\"}")) && cg_error,"Keep shape identity");
    m_assert(!cad_project_set_generator(doc,id,j_parse("{\"controls\":[]}")) && cg_error,"Reject missing controls");
    return 0;
}
