// Compare cursor output with a complete solve and force a retry when a
// batch is too large. A mate crosses a batch boundary.
import "cad/author.flex";

fn stream_same_part(a,b) {
    m_assert(m_eq(j_string(a,"id"),j_string(b,"id")) && m_eq(j_string(a,"name"),j_string(b,"name")),"Preserve occurrence identity");
    m_assert(m_eq(j_encode(j_get(a,"bounds")),j_encode(j_get(b,"bounds"))),"Preserve solved pose");
    m_assert(m_eq(j_encode(j_get(a,"volume_mm3")),j_encode(j_get(b,"volume_mm3"))),"Preserve volume");
    return 0;
}
// An individual panel fits comfortably in XL. The entire stack exceeds
// both the triangle and the vertex budget, even with no duplicated points.
fn stream_stack() {
    let panel=cad_project_set_mesh_budget(cad_project_new("Stacked filters"),"xl");
    let config=j_parse("{\"kind\":\"perforated-plate\",\"size\":[270,270,2],\"diameter\":2.5,\"columns\":45,\"rows\":45}");
    panel=cad_project_add_solid_tool(panel,config);m_assert(panel,cg_error);
    let doc=cad_project_set_mesh_budget(cad_project_add_item(panel,"assembly"),"xl");
    let rows=j_array();let i=0;
    while i<8 {
        let row=j_object();cg_j_text(row,"id",m_cat("layer-",m_int(i)));
        let t=j_object();j_add(t,"translation",pc_pose_json(0,0,i*3000000));
        j_add(row,"transform",t);j_add(rows,0,row);i=i+1;
    }
    doc=cad_project_insert_instances(doc,"native-part-1",rows);m_assert(doc,cg_error);
    let cursor=cad_project_mesh_cursor(doc);m_assert(cursor,cg_error);
    let vertices=0;let triangles=0;i=0;
    while cad_project_mesh_remaining(cursor) {
        let mark=m_mark();let mesh=cad_project_mesh_next(cursor,3);m_assert(mesh,cg_error);
        m_assert(j_value(j_get(mesh,"closed")) && cg_stl_valid(mesh),"Batch lost its closed manifold topology");
        let part=pc_first(j_get(mesh,"parts"));
        while part {
            m_assert(m_eq(j_string(part,"id"),m_cat("layer-",m_int(i))),"Lost layer identity");
            let lo=pc_first(j_get(part,"bounds"));
            m_assert(cg_number(load64(load64(pc_first(lo)+24)+24))==i*3000000,"Incorrect Z offset");
            i=i+1;part=load64(part+24);
        }
        vertices=vertices+cg_j_count(j_get(mesh,"vertices"));triangles=triangles+j_integer(mesh,"triangles");
        m_reset(mark);
    }
    m_assert(i==8 && triangles==1169280 && vertices==552256,"Complete stack should exceed both XL limits");
    return 0;
}
fn main(argc,argv) {
    let doc=cad_project_new("Frame");
    m_assert(cad_project_add_primitive(doc,"native-sketch-1","rectangle",cg_v(0,0,0),cg_v(2000000,4000000,0)),cg_error);
    doc=cad_project_add_extrusion(doc,"native-sketch-1",1,3000000,"newBody");m_assert(doc,cg_error);
    m_assert(!cad_project_mesh_cursor(doc) && cg_error,"A cursor requires an assembly");
    doc=cad_project_add_item(doc,"assembly");let item=cad_project_item(doc);
    let data=j_parse("{\"instances\":[{\"id\":\"a\",\"partId\":\"native-part-1\"},{\"id\":\"b\",\"partId\":\"native-part-1\"}],\"connectors\":[{\"id\":\"top\",\"instanceId\":\"a\",\"position\":{\"x\":0,\"y\":0,\"z\":10}},{\"id\":\"base\",\"instanceId\":\"b\"}],\"mates\":[{\"id\":\"hinge\",\"type\":\"revolute\",\"a\":{\"instanceId\":\"a\",\"connectorId\":\"top\"},\"b\":{\"instanceId\":\"b\",\"connectorId\":\"base\"}}],\"actuators\":[{\"type\":\"servo\",\"mateId\":\"hinge\",\"homeDeg\":90}]}");
    cg_j_set(item,"data",data);
    let whole=cad_project_mesh(doc);m_assert(j_value(j_get(whole,"closed")),cg_error);
    let first=pc_first(j_get(whole,"parts"));let second=load64(first+24);
    let cursor=cad_project_mesh_cursor(doc);m_assert(cursor,cg_error);
    m_assert(!cad_project_mesh_next(cursor,0) && cg_error && cad_project_mesh_remaining(cursor)==2,"Zero batch must not consume input");
    let mark=m_mark();
    let mesh=cad_project_mesh_next(cursor,1);m_assert(mesh,cg_error);
    stream_same_part(first,pc_first(j_get(mesh,"parts")));m_reset(mark);
    mesh=cad_project_mesh_next(cursor,99);m_assert(mesh,cg_error);
    stream_same_part(second,pc_first(j_get(mesh,"parts")));
    m_assert(!cad_project_mesh_remaining(cursor) && !cad_project_mesh_next(cursor,1) && !cg_error,"End of stream");

    let rows=j_array();let i=0;
    while i<840 {
        let row=j_object();cg_j_text(row,"id",m_cat("r-",m_int(i)));cg_j_text(row,"partId","native-part-1");
        let transform=j_object();j_add(transform,"translation",pc_pose_json(i*3000000,0,0));
        j_add(row,"transform",transform);j_add(rows,0,row);i=i+1;
    }
    data=j_object();j_add(data,"instances",rows);cg_j_set(item,"data",data);
    cursor=cad_project_mesh_cursor(doc);m_assert(cursor,cg_error);
    mark=m_mark();
    m_assert(!cad_project_mesh_next(cursor,840) && cg_error && cad_project_mesh_remaining(cursor)==840,"Retry a failed batch");
    m_reset(mark);let triangles=0;
    while cad_project_mesh_remaining(cursor) {
        mark=m_mark();mesh=cad_project_mesh_next(cursor,100);m_assert(mesh,cg_error);
        m_assert(j_value(j_get(mesh,"closed")),"Closed grid batch");
        triangles=triangles+j_integer(mesh,"triangles");m_reset(mark);
    }
    m_assert(triangles==10080,"Stream beyond the total triangle budget");
    let empty=cg_json_copy(doc);let base=j_get(cad_project_item(empty),"data");
    cg_j_set(base,"instances",j_array());
    let streamed=cad_project_insert_instances(empty,"native-part-1",rows);m_assert(streamed,cg_error);
    m_assert(j_get(cad_project_mesh(streamed),"error"),"A complete default mesh should exceed its limit");
    let beyond=cad_project_mesh_cursor(streamed);m_assert(beyond && cad_project_mesh_remaining(beyond)==840,"Bulk insert beyond one batch");
    m_assert(!cad_project_insert_instances(empty,"native-part-1",j_parse("{\"id\":\"row\"}")) && cg_error,"Require an array of instances");
    cg_j_text(base,"meshBudget","large");
    // At the inclusive weld tolerance a shared seam must retain its first
    // position even if a later occurrence is the only one in its batch.
    let close=j_parse("[{\"id\":\"base\"},{\"id\":\"near\",\"transform\":{\"translation\":{\"x\":0.0001,\"y\":0,\"z\":0}}},{\"id\":\"same\"}]");
    let touching=cad_project_insert_instances(empty,"native-part-1",close);m_assert(touching,cg_error);
    let joined=cad_project_mesh(touching);m_assert(!cg_error,cg_error);
    m_assert(cg_j_count(j_get(joined,"vertices"))==8,"Keep the original assembly weld");
    let body=pc_first(j_get(joined,"parts"));let each=cad_project_mesh_cursor(touching);
    while body {
        mark=m_mark();
        let piece=cad_project_mesh_next(each,1);m_assert(piece,cg_error);
        stream_same_part(body,pc_first(j_get(piece,"parts")));
        body=load64(body+24);m_reset(mark);
    }
    // At 2,048 nm the hash cell changes. The mirrored third box is
    // within 90 nm of two separate boxes and must pick the earliest.
    let tie=j_parse("[{\"id\":\"a\",\"transform\":{\"translation\":{\"x\":0.002,\"y\":0,\"z\":0}}},{\"id\":\"b\",\"transform\":{\"translation\":{\"x\":0.00218,\"y\":0,\"z\":0}}},{\"id\":\"c\",\"transform\":{\"translation\":{\"x\":2.00209,\"y\":0,\"z\":0},\"scale\":{\"x\":-1,\"y\":1,\"z\":1}}}]");
    let choice=cad_project_insert_instances(empty,"native-part-1",tie);m_assert(choice,cg_error);
    let complete=cad_project_mesh(choice);m_assert(cg_j_count(j_get(complete,"vertices"))==16,"Keep distinct seam candidates");
    let parts=pc_first(j_get(complete,"parts"));let third=load64(load64(parts+24)+24);
    m_assert(cg_number(pc_first(pc_first(j_get(third,"bounds"))))==2000,"Earliest seam wins");
    each=cad_project_mesh_cursor(choice);m_assert(each,cg_error);
    mark=m_mark();m_assert(cad_project_mesh_next(each,2),cg_error);m_reset(mark);
    let tail=cad_project_mesh_next(each,1);m_assert(tail && j_value(j_get(tail,"closed")),cg_error);
    stream_same_part(third,pc_first(j_get(tail,"parts")));
    let invalid=j_parse("[{\"id\":\"a\"},{\"id\":\"b\",\"transform\":{\"scale\":{\"x\":1,\"y\":0,\"z\":1}}}]");
    m_assert(!cad_project_insert_instances(empty,"native-part-1",invalid) && m_eq(cg_error,"Assembly scale must be nonzero"),"Seam scan preserves the placement diagnostic");
    let copies=cad_project_insert_instances(empty,"native-part-1",rows);m_assert(copies,cg_error);
    m_assert(!pc_first(j_get(base,"instances")),"Bulk insert must preserve the initial project");
    m_assert(j_integer(cad_project_mesh(copies),"triangles")==10080,"All copies should evaluate together");
    let repeated=j_parse("[{\"id\":\"r-1\"}]");
    m_assert(!cad_project_insert_instances(copies,"native-part-1",repeated) && cg_error,"Reject duplicate occurrence IDs");
    m_assert(!j_get(pc_first(repeated),"partId"),"Preserve caller-owned placement data");
    if argc>1 && m_eq(load64(argv+8),"--xl") {stream_stack();}
    return 0;
}
