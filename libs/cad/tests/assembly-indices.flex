import "cad/project.flex";

fn main() {
    cg_begin();
    let data=j_object();let connectors=j_array();j_add(data,"connectors",connectors);
    let list=cg_array();let poses=pc_pose_index(40);
    m_assert(poses && !pc_pose_index(31) && !pc_pose_index(65537),"pose index bounds");
    let i=0;
    while i<40 {
        let id=m_int(i);
        m_assert(!pc_pose_find(poses,list,id),"no future pose");
        let row=cg_v(id,i,0);cg_push(list,row);
        m_assert(pc_pose_find(poses,list,id)==row,"pose inserted during solve");
        let connector=j_object();j_add(connector,"id",j_text("top"));j_add(connector,"instanceId",j_text(id));
        j_add(connectors,0,connector);i=i+1;
    }
    // A chain with a shared connector ID and duplicate owner must select
    // the same first matching row as the unindexed implementation.
    j_add(connectors,0,j_parse("{\"id\":\"top\",\"instanceId\":\"3\"}"));
    let index=pc_connector_index(data);m_assert(index,"large connector table");
    i=0;
    while i<40 {
        let ref=j_object();j_add(ref,"instanceId",j_text(m_int(i)));j_add(ref,"connectorId",j_text("top"));
        m_assert(pc_indexed_connector(index,data,ref)==pc_connector(data,ref),"connector owner and document order");
        m_assert(pc_pose_find(poses,list,m_int(i))==cg_at(list,i),"existing pose");
        i=i+1;
    }
    cg_push(list,cg_v("3",41,0));
    m_assert(pc_pose_find(poses,list,"3")==cg_at(list,3),"oversized input uses first matching pose");
    m_assert(!pc_indexed_connector(index,data,j_parse("{\"connectorId\":\"empty\"}")) && cg_error,"reject missing connector");
    cg_begin();
    let slide=j_parse("{\"meshBudget\":\"xl\",\"instances\":[{\"id\":\"slide\",\"transform\":{\"translation\":{\"x\":0,\"y\":0,\"z\":9}}}],\"connectors\":[{\"id\":\"origin\",\"instanceId\":null},{\"id\":\"end\",\"instanceId\":\"slide\"}],\"mates\":[{\"id\":\"motion\",\"type\":\"prismatic\",\"electricDrive\":{\"positionMm\":3.5},\"a\":{\"connectorId\":\"origin\",\"instanceId\":null},\"b\":{\"instanceId\":\"slide\",\"connectorId\":\"end\"}}]}");
    let rows=pc_assembly_poses(slide);m_assert(rows && !cg_error,"world-driven slider");
    m_assert(load64(load64(cg_at(rows,0)+24)+88)==3500000,"world drive overrides saved pose");
    m_assert(cg_triangle_limit==1048576 && cg_vertex_limit==524288,"XL assembly limits");
    return 0;
}
