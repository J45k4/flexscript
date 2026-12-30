// Also run against the installed SDK bundle, away from the source tree.
import "cad/project.flex";
import "render.flex";

fn test_pipe_sweep_hollow_walls_and_limits() {
    cg_begin();
    let pipe=j_parse("{\"points\":[[0,0,0],[0,0,100]],\"outerDiameterMm\":24,\"segments\":8}");
    let solid=pc_pipe_sweep(pipe);
    ft_require(solid,"solid pipe");
    ft_eq(cg_count(solid),32,"solid has triangle fans at the ends");
    j_add(pipe,"wallMm",j_number(2));
    let tube=pc_pipe_sweep(pipe);
    ft_require(tube,"tube from wall thickness");
    ft_eq(cg_count(tube),64,"both walls and two annular ends");
    let mesh=cad_mesh(tube,"tube","Pipe","#888888");
    ft_require(j_value(j_get(mesh,"closed")),"annular ends seal both walls");
    let part=pc_first(j_get(mesh,"parts"));
    // Two regular octagons, 100 mm long, with radii of 12 and 10 mm.
    let volume=cg_number_bounded(j_get(part,"volume_mm3"),13000);
    ft_ok(cg_abs(volume-12445079349)<100000,"volume excludes the hollow center");
    let bore=j_parse("{\"points\":[[0,0,0],[0,0,100]],\"diameterMm\":24,\"innerDiameterMm\":20,\"segments\":8}");
    ft_eq(cg_count(pc_pipe_sweep(bore)),64,"tube from inner diameter");
    store64(j_get(bore,"innerDiameterMm")+8,24);
    ft_ok(!pc_pipe_sweep(bore) && cg_error,"reject zero wall thickness");
    cg_begin();
    store64(j_get(pipe,"wallMm")+8,12);
    ft_ok(!pc_pipe_sweep(pipe) && cg_error,"reject wall reaching the center");
    cg_begin();
    let bend=j_parse("{\"points\":[[0,0,0],[0,0,100],[100,0,100]],\"diameterMm\":8,\"wallMm\":1,\"bendRadiusMm\":25}");
    let elbow=pc_pipe_sweep(bend);
    ft_require(elbow,"sweep through a rounded corner");
    ft_ok(j_value(j_get(cad_mesh(elbow,"bend","Elbow","#888888"),"closed")),"rounded elbow is closed");
    let repeated=j_parse("{\"points\":[[0,0,0],[0,0,0],[100,0,0]],\"diameterMm\":8,\"bendRadiusMm\":25}");
    ft_ok(!pc_pipe_sweep(repeated) && cg_error,"reject duplicate points before trimming");
    cg_begin();
    return 0;
}

fn test_xl_assembly_ceiling() {
    let xl=j_parse("{\"meshBudget\":\"xl\"}");
    cg_begin();
    ft_eq(pc_extended_xl,1,"preserve the existing SDK default");
    ft_require(pc_assembly_budget(xl),"XL budget");
    ft_eq(cg_triangle_limit,1048576,"full triangle limit");
    ft_eq(cg_vertex_limit,524288,"full vertex limit");
    pc_extended_xl=0;
    let ok=pc_assembly_budget(xl);
    pc_extended_xl=1;
    ft_require(ok,"reduced budget");
    ft_eq(cg_triangle_limit,393216,"smaller triangle limit");
    ft_eq(cg_vertex_limit,196608,"smaller vertex limit");
    cg_begin();
    return 0;
}

fn test_document_json_can_cross_response_limit_inside_one_string() {
    let ordinary=m_buffer();
    ft_eq(load64(ordinary+24),8388608,"ordinary response limit");
    let size=1400000;
    let raw=m_take(size+1);
    let i=0;
    while i<size {store8(raw+i,1);i=i+1;}
    store8(raw+size,0);
    j_large_documents=1;
    let text=j_encode(j_text(raw));
    j_large_documents=0;
    ft_eq(m_len(text),size*6+2,"escaped text crosses 8 MiB");
    ft_eq(load8(text+size*6+1),34,"trailing quote");
    ft_eq(load64(ordinary+24),8388608,"existing responses stay bounded");
    let small=m_file_buffer();
    m_text(small,"ok");
    ft_eq(load64(small+16),1024,"small output avoids a large allocation");
    return 0;
}

fn test_orthographic_zoom_preserves_depth_and_pick_origin() {
    let orbit=render_orbit(RENDER_UP_Z);
    let view=render_view();
    render_orbit_set_angles(orbit,0,0,0);
    render_orbit_set_radius(orbit,100);
    render_orbit_set_ortho(orbit,1);
    render_orbit_set_zoom(orbit,12);
    ft_require(render_orbit_sync_view(orbit,view,801,601),"synchronize close view");
    let f=render_view_forward(view);
    let fx=load64(f);let fy=load64(f+8);let fz=load64(f+16);
    let hit=alloc(24);let origin=alloc(24);let direction=alloc(24);
    ft_require(render_view_project_nm(view,-100*fx,-100*fy,-100*fz,hit),"near surface projects");
    ft_gt(load64(hit+16),1000,"front of model clears near plane");
    let depth=load64(hit+16);
    ft_require(render_view_unproject_ray(view,400,300,origin,direction),"center ray");
    let saved_pan=render_orbit_pan(orbit);
    store64(saved_pan,40*fx);store64(saved_pan+8,40*fy);store64(saved_pan+16,40*fz);
    render_orbit_set_zoom(orbit,280);
    ft_require(render_orbit_sync_view(orbit,view,801,601),"synchronize wide view");
    ft_require(render_view_project_nm(view,-100*fx,-100*fy,-100*fz,hit),"same surface projects");
    ft_eq(load64(hit+16),depth,"axial pan and zoom leave depth unchanged");
    let next=alloc(24);
    ft_require(render_view_unproject_ray(view,400,300,next,direction),"wide view ray");
    let k=0;
    while k<24 {
        ft_eq(load64(next+k),load64(origin+k),"ray origin stays in front");
        ft_eq(load64(saved_pan+k),40*load64(f+k),"the user's saved pan stays intact");
        k=k+8;
    }
    return 0;
}
