// Strict native mesh feature. No exchange format is used in this test.
import "cad/author.flex";
import "cad/project-access.flex";

fn nm_face(tris,a,b,c) {
    j_add(tris,0,j_number(a));j_add(tris,0,j_number(b));j_add(tris,0,j_number(c));return 0;
}
fn nm_point(points,x,y,z) {
    let v=j_array();j_add(v,0,cg_json_number(x));j_add(v,0,cg_json_number(y));j_add(v,0,cg_json_number(z));j_add(points,0,v);
    return 0;
}
fn nm_cylinder(size,layers) {
    let verts=j_array();let tris=j_array();let layer=0;
    while layer<layers {
        let j=0;
        while j<size {
            let angle=360000*j/size;let a=layer*size+j;let b=layer*size+(j+1)%size;
            nm_point(verts,10*cg_cos(angle),10*cg_sin(angle),100000*layer);
            if layer+1<layers {nm_face(tris,a,b,b+size);nm_face(tris,a,b+size,a+size);}
            if !layer {nm_face(tris,size*layers,b,a);}
            if layer==layers-1 {nm_face(tris,size*layers+1,a,b);}
            j=j+1;
        }
        layer=layer+1;
    }
    nm_point(verts,0,0,0);nm_point(verts,0,0,(layers-1)*100000);
    return cg_v(verts,tris,0);
}
fn nm_fail(verts,indices,hint) {
    let doc=cad_project_new("Rejected");
    m_assert(!cad_project_add_mesh(doc,j_parse(verts),j_parse(indices),"newBody") && cg_error,hint);
    return 0;
}
fn main() {
    let v="[[0,0,0],[1,0,0],[0,1,0],[0,0,1]]";
    let t="[0,2,1,0,1,3,1,2,3,2,0,3]";
    let orig=cad_project_new("Native mesh");let verts=j_parse(v);let indices=j_parse(t);
    let doc=cad_project_add_mesh(orig,verts,indices,"newBody");m_assert(doc,cg_error);
    let id="native-mesh-1";let node=pc_find(pc_nodes(cad_project_part(doc)),id);
    m_assert(node && !j_get(node,"import") && !pc_find(pc_nodes(cad_project_part(orig)),id),"Create a native feature on a copy");
    store64(pc_first(indices)+8,9);
    m_assert(m_eq(t,j_encode(j_get(node,"triangles"))),"Caller does not own feature indices");
    let changed=cad_project_set_mesh(doc,id,j_parse("[[0,0,0],[2,0,0],[0,1,0],[0,0,1]]"),j_parse(t));
    m_assert(changed && m_eq(j_encode(j_get(node,"vertices")),v),"Mesh edit preserves the previous document");
    let mesh=cad_project_mesh(changed);
    m_assert(cg_number(j_get(pc_first(j_get(mesh,"parts")),"volume_mm3"))==333333,"Recompute edited volume");
    m_assert(!cad_project_set_mesh(doc,id,verts,indices) && cg_error,"Reject a bad edit");
    m_assert(!cad_project_set_mesh_budget(doc,"unlimited") && cg_error,"Reject an invalid budget");
    nm_fail(v,"[0,1,2,0,1,3,1,2,3,2,0,3]","Reversed triangle");
    nm_fail(v,"[0,2,1,0,1,3,1,2,3,2,0,4]","Index out of bounds");
    nm_fail(v,"[0,2,1,0,1,3,1,2,3,2,0,3,0,2,1]","Three incident faces");
    nm_fail("[[0,0,0],[0.0001,0,0],[0,1,0],[0,0,1]]",t,"Weld tolerance inclusive");
    nm_fail("[[0,0,0],[1,0,0],[0,1,0],[0,0,1],[1,1,1]]",t,"Unused vertex");
    j_add(node,"import",j_object());m_assert(j_get(cad_project_mesh(doc),"error"),"Reject false import metadata");
    m_assert(!cad_project_set_mesh(doc,id,verts,j_parse(t)),"Keep import provenance intact");

    // 6,658 points and 13,312 faces exceed the two historical limits.
    let pair=nm_cylinder(128,52);
    m_assert(!cad_project_add_mesh(orig,load64(pair),load64(pair+8),"newBody") && cg_error,"Preserve the default preview budget");
    let enlarged=cad_project_set_mesh_budget(orig,"large");m_assert(enlarged,cg_error);
    let large=cad_project_add_mesh(enlarged,load64(pair),load64(pair+8),"newBody");m_assert(large,cg_error);
    let roundtrip=j_parse(j_encode(large));let report=cad_project_inspect_source(j_encode(large));
    m_assert(report && !j_get(report,"readOnly"),"Native mesh is editable");
    mesh=cad_project_mesh(roundtrip);
    m_assert(j_integer(mesh,"triangles")==13312 && cg_j_count(j_get(mesh,"vertices"))==6658 && j_value(j_get(mesh,"closed")),cg_error);
    m_assert(cg_stl_valid(mesh),"Dense indexed solid passes float32 topology");
    m_assert(j_get(cad_project_feature_history(large),"mesh"),"History uses the owning budget");
    m_assert(cad_project_surface_hit(large,cg_v(1000000,0,20000000),cg_v(0,0,-1000000000)),cg_error);
    let asm=cad_project_add_item(large,"assembly");m_assert(asm,cg_error);
    m_assert(!cad_project_insert_instance(asm,"native-part-1") && cg_error,"Part may not override assembly budget");
    asm=cad_project_set_mesh_budget(asm,"large");m_assert(asm,cg_error);
    asm=cad_project_insert_instance(asm,"native-part-1");m_assert(asm,cg_error);
    m_assert(j_integer(cad_project_mesh(asm),"triangles")==13312,"Insert detailed part into matching assembly");
    return 0;
}
