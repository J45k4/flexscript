// Two shallow through-cuts should retain the exact contact plane between
// a furniture upright and its mating stretcher. A one-nm offset at the
// rear edge used to turn that coplanar contact into a mesh intersection.
import "cad/author.flex";

fn rake_loop(doc,id,a,b,c,d) {
    m_assert(cad_project_add_primitive(doc,id,"line",a,b),cg_error);
    m_assert(cad_project_add_primitive(doc,id,"line",b,c),cg_error);
    m_assert(cad_project_add_primitive(doc,id,"line",c,d),cg_error);
    m_assert(cad_project_add_primitive(doc,id,"line",d,a),cg_error);
    return 0;
}
fn rake_stretcher() {
    let doc=cad_project_new("Stretcher");
    let a="native-sketch-1";let b="native-sketch-2";let c="native-sketch-3";
    cg_j_text(pc_find(pc_nodes(cad_project_part(doc)),a),"targetId","plane-front");
    rake_loop(doc,a,cg_v(-12195652,0,0),cg_v(-8804348,-42000000,0),cg_v(12195652,-42000000,0),cg_v(8804348,0,0));
    doc=cad_project_add_extrusion(doc,a,1,155718826,"newBody");m_assert(doc,cg_error);
    doc=cad_project_add_plane_sketch(doc,"YZ");
    rake_loop(doc,b,cg_v(-4000000,-2000000,0),cg_v(-38000,-2000000,0),cg_v(836000,44000000,0),cg_v(-4000000,44000000,0));
    doc=cad_project_add_extrusion_options(doc,b,1,1000000,"cut","through-all",0,"");m_assert(doc,cg_error);
    doc=cad_project_add_plane_sketch(doc,"YZ");
    rake_loop(doc,c,cg_v(159718826,44000000,0),cg_v(151163961,44000000,0),cg_v(155925865,-2000000,0),cg_v(159718826,-2000000,0));
    doc=cad_project_add_extrusion_options(doc,c,1,1000000,"cut","through-all",0,"");m_assert(doc,cg_error);
    let mesh=cad_project_mesh(doc);m_assert(!cg_error && j_value(j_get(mesh,"closed")),cg_error);
    let points=j_get(mesh,"vertices");m_assert(cg_j_count(points)==8,"Unexpected stretcher topology");
    let p=pc_first(points);
    while p {
        let v=cg_vector(p,0);let z=load64(v+16);let y=load64(v+8);
        if z {m_assert(y==798000 || y==151371000,"Clipping moved the upper contact edge");}
        else {m_assert(y==0 || y==155718826,"Clipping moved the lower contact edge");}
        p=load64(p+24);
    }
    return 0;
}
fn main() {
    rake_stretcher();
    let doc=cad_project_new("Upright");
    let a="native-sketch-1";let b="native-sketch-2";let c="native-sketch-3";
    cg_j_text(pc_find(pc_nodes(cad_project_part(doc)),a),"targetId","plane-front");
    rake_loop(doc,a,cg_v(-20593168,0,0),cg_v(-406832,-250000000,0),cg_v(20593168,-250000000,0),cg_v(406832,0,0));
    doc=cad_project_add_extrusion(doc,a,1,40750000,"newBody");m_assert(doc,cg_error);
    doc=cad_project_add_plane_sketch(doc,"YZ");
    rake_loop(doc,b,cg_v(-4000000,-2000000,0),cg_v(-38000,-2000000,0),cg_v(4788000,252000000,0),cg_v(-4000000,252000000,0));
    doc=cad_project_add_extrusion_options(doc,b,1,1000000,"cut","through-all",0,"");m_assert(doc,cg_error);
    doc=cad_project_add_plane_sketch(doc,"YZ");
    rake_loop(doc,c,cg_v(44750000,252000000,0),cg_v(40788000,252000000,0),cg_v(35962000,-2000000,0),cg_v(44750000,-2000000,0));
    doc=cad_project_add_extrusion_options(doc,c,1,1000000,"cut","through-all",0,"");m_assert(doc,cg_error);
    let mesh=cad_project_mesh(doc);m_assert(!cg_error && j_value(j_get(mesh,"closed")),cg_error);
    let points=j_get(mesh,"vertices");m_assert(cg_j_count(points)==8,"Unexpected split vertices");
    let p=pc_first(points);
    while p {
        let v=cg_vector(p,0);let z=load64(v+16);
        let x=load64(v)-20186336*z/250000000;let y=load64(v+8)-19*z/1000;
        m_assert(x==-20593168 || x==406832,"Upright side drift");
        m_assert(y==0 || y==36000000,"Sloping contact plane drift");
        p=load64(p+24);
    }
    return 0;
}
