import "cad/author.flex";
import "cad/project-access.flex";

fn sl_rect(p,id,w,h) {
    m_assert(cad_project_add_primitive(p,id,"rectangle",cg_v(-w,-h,0),cg_v(w,h,0)),cg_error);
    return 0;
}
fn sl_ref(refs,sk,z) {return j_add(refs,0,cad_project_loft_profile(sk,1,z*1000000));}
fn sl_check(doc,volume) {
    let mesh=cad_project_mesh(doc);m_assert(!cg_error,cg_error);
    m_assert(j_value(j_get(mesh,"closed")) && cg_stl_valid(mesh),"Expected closed manifold loft");
    let part=pc_first(j_get(mesh,"parts"));let got=cg_number_bounded(j_get(part,"volume_mm3"),1000000);
    if volume {m_assert(cg_abs(got-volume*1000000)<2,"Wrong hollow loft volume");}
    return mesh;
}
fn sl_find(mesh,x,y,z) {
    let row=pc_first(j_get(mesh,"vertices"));
    while row {
        let v=cg_vector(row,0);
        if cg_abs(load64(v)-x)<=2 && cg_abs(load64(v+8)-y)<=2 && cg_abs(load64(v+16)-z)<=2 {return 1;}
        row=load64(row+24);
    }
    return 0;
}
fn main() {
    let first="native-sketch-1";let second="native-sketch-2";let third="native-sketch-3";
    let p=cad_project_new("Hollow duct");
    sl_rect(p,first,10000000,8000000);sl_rect(p,first,4000000,2000000);
    let refs=j_array();sl_ref(refs,first,0);sl_ref(refs,first,10);sl_ref(refs,first,20);
    let ruled=cad_project_add_loft_sections(p,refs,0,"newBody");m_assert(ruled,cg_error);
    let mesh=sl_check(ruled,5760);
    m_assert(j_integer(mesh,"triangles")==48,"Through opening and intermediate ring");
    // At 1/8 perimeter the guide inserts a column into a straight edge.
    // Its endpoints lie on the two caps, so both caps must split cleanly.
    let bore=j_parse("{\"steps\":4,\"guides\":[{\"loop\":1,\"at\":0.125,\"controls\":[[[-1,-3,3],[-1,-3,7]],[[-1,-3,13],[-1,-3,17]]]}]}");
    let inside=cad_project_set_loft_sections(ruled,"native-loft-1",refs,bore);m_assert(inside,cg_error);
    let guided_bore=sl_check(inside,0);
    m_assert(sl_find(guided_bore,-1000000,-2750000,5000000),"Cubic rail should bend the inner wall");
    m_assert(j_integer(guided_bore,"triangles")==2*cg_j_count(j_get(guided_bore,"vertices")),"Guide keeps the bore open");
    let crossing=j_parse("{\"steps\":4,\"guides\":[{\"loop\":1,\"at\":0.125,\"controls\":[[[-1,-20,3],[-1,-20,7]],[[-1,-3,13],[-1,-3,17]]]}]}");
    m_assert(!cad_project_set_loft_sections(ruled,"native-loft-1",refs,crossing) && cg_error,"Hole cannot cross the outer wall");
    let hidden=cad_project_roll_to(ruled,0);m_assert(hidden,cg_error);
    m_assert(!cad_project_set_loft_sections(hidden,"native-loft-1",refs,bore) && cg_error,"Do not validate a hidden edit using an earlier body");
    let saved=j_encode(ruled);let report=cad_project_inspect_source(saved);m_assert(report && !j_get(report,"readOnly"),"Editable duct");
    let reverse=j_array();sl_ref(reverse,first,20);sl_ref(reverse,first,8);sl_ref(reverse,first,0);
    let changed=cad_project_set_loft_sections(ruled,"native-loft-1",reverse,0);m_assert(changed,cg_error);
    sl_check(changed,5760);m_assert(m_eq(saved,j_encode(ruled)),"Changing stations mutated the input");
    let reversed=j_array();sl_ref(reversed,first,0);sl_ref(reversed,first,12);sl_ref(reversed,first,5);
    m_assert(!cad_project_set_loft_sections(ruled,"native-loft-1",reversed,0) && cg_error,"Reject foldback");
    let bad=cad_project_add_plane_sketch(p,"XY");m_assert(bad,cg_error);sl_rect(bad,second,7000000,7000000);
    let mixed=j_array();sl_ref(mixed,first,0);sl_ref(mixed,second,10);
    m_assert(!cad_project_add_loft_sections(bad,mixed,0,"newBody") && cg_error,"Mismatched hole counts");
    let multi=cad_project_new("Twin ducts");
    sl_rect(multi,first,10000000,8000000);
    m_assert(cad_project_add_primitive(multi,first,"rectangle",cg_v(-8000000,-2000000,0),cg_v(-4000000,2000000,0)),cg_error);
    m_assert(cad_project_add_primitive(multi,first,"rectangle",cg_v(4000000,-2000000,0),cg_v(8000000,2000000,0)),cg_error);
    let twin=cad_project_add_loft_sections(multi,refs,0,"newBody");m_assert(twin,cg_error);
    sl_check(twin,5760);

    let soft=cad_project_new("Flared cushion");sl_rect(soft,first,5000000,5000000);
    soft=cad_project_add_plane_sketch(soft,"XY");sl_rect(soft,second,7000000,7000000);
    soft=cad_project_add_plane_sketch(soft,"XY");sl_rect(soft,third,5000000,5000000);
    let flow=j_array();sl_ref(flow,first,0);sl_ref(flow,second,10);sl_ref(flow,third,20);
    let options=j_parse("{\"interpolation\":\"smooth\",\"steps\":4}");
    let curved=cad_project_add_loft_sections(soft,flow,options,"newBody");m_assert(curved,cg_error);
    let smooth=sl_check(curved,0);
    m_assert(sl_find(smooth,-7000000,-7000000,10000000),"Spline passes through middle sketch");
    m_assert(sl_find(smooth,-6250000,-6250000,5000000),"Smooth intermediate radius");
    let guide=j_parse("{\"steps\":4,\"guides\":[{\"at\":0,\"controls\":[[[-9,-5,2],[-9,-7,8]],[[-9,-7,12],[-9,-5,18]]]}]}");
    let guided=cad_project_set_loft_sections(curved,"native-loft-1",flow,guide);m_assert(guided,cg_error);
    let g=sl_check(guided,0);
    m_assert(sl_find(g,-8250000,-6000000,5000000),"Cubic rail at half span");
    m_assert(sl_find(g,6000000,6000000,5000000),"Opposite side follows the ruled surface");
    m_assert(!cad_project_add_loft_sections(soft,flow,j_parse("{\"guides\":[{\"at\":0,\"controls\":[]}]}"),"newBody") && cg_error,"Incomplete guide controls");
    m_assert(!cad_project_add_loft_sections(soft,flow,j_parse("{\"steps\":9999999}"),"newBody") && cg_error,"Step budget");
    m_assert(!cad_project_add_loft_sections(soft,flow,j_parse("{\"guides\":[{\"loop\":-1,\"at\":0}]}"),"newBody") && cg_error,"Invalid rail loop");
    m_assert(!cad_project_add_loft_sections(soft,flow,j_parse("{\"guides\":[{\"at\":1}]}"),"newBody") && cg_error,"Position one aliases the seam");
    m_assert(!cad_project_add_loft_sections(soft,flow,j_parse("{\"interpolation\":\"other\"}"),"newBody") && cg_error,"Unknown interpolation");
    let mixed_sections=cad_project_add_plane_sketch(p,"XY");m_assert(mixed_sections,cg_error);
    m_assert(cad_project_add_primitive(mixed_sections,second,"circle",cg_v(0,0,0),cg_v(12000000,0,0)),cg_error);
    m_assert(cad_project_add_primitive(mixed_sections,second,"circle",cg_v(0,0,0),cg_v(4000000,0,0)),cg_error);
    let profiles=j_array();sl_ref(profiles,first,0);sl_ref(profiles,second,20);sl_ref(profiles,first,40);
    let round=cad_project_add_loft_sections(mixed_sections,profiles,options,"newBody");m_assert(round,cg_error);
    let transition=sl_check(round,0);
    m_assert(j_integer(transition,"triangles")==2*cg_j_count(j_get(transition,"vertices")),"Mixed profile loft keeps a continuous bore");
    let plate=cad_project_new("Loft cut");sl_rect(plate,first,20000000,20000000);
    plate=cad_project_add_extrusion(plate,first,1,10000000,"newBody");
    plate=cad_project_add_plane_sketch(plate,"XY");sl_rect(plate,second,5000000,5000000);
    let cutters=j_array();sl_ref(cutters,second,-1);sl_ref(cutters,second,6);sl_ref(cutters,second,11);
    let cut=cad_project_add_loft_sections(plate,cutters,0,"cut");m_assert(cut,cg_error);
    sl_check(cut,15000);
    return 0;
}
