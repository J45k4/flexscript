import "cad";
import "cad/groom-project.flex";
import "cad/pcad-read.flex";

fn groom_strip() {
    let v=cg_array();let f=cg_array();
    cg_push(v,cad_point_um(-1000,0,50000));cg_push(v,cad_point_um(1000,0,50000));
    cg_push(v,cad_point_um(1000,-30000,50000));cg_push(v,cad_point_um(-1000,-30000,50000));
    cg_push_face(f,cg_v(0,1,2));cg_push_face(f,cg_v(0,2,3));
    return cad_cage_indexed(v,f);
}
fn groom_lines() {
    let lines=cg_array();let v=cg_array();let i=0;
    while i<4 {cg_push(v,cad_point_um(0,-10000*i,50000));i=i+1;}
    cg_push(lines,v);return lines;
}
fn groom_interpolation() {
    let lines=groom_lines();cg_push(lines,cg_at(lines,0));
    let g=cad_groom(lines);m_assert(g,cg_error);
    // A prescribed displacement of 0,4,4,0 mm bends through 4.5 mm
    // halfway across the middle span. The second guide stays at rest.
    store64(strand_particle(g,0,1)+24,4000);
    store64(strand_particle(g,0,2)+24,4000);
    m_assert(load64(cad_groom_delta(g,0,500000))==4500000,"Smooth passing tangent on a bend");
    m_assert(load64(cad_groom_delta(g,0,0))==0 && load64(cad_groom_delta(g,0,1000000))==0,"Exact endpoints");
    m_assert(!load64(cad_groom_delta(g,1,500000)),"Independent guide samples");
    m_assert(strand_reset(g) && !load64(cad_groom_delta(g,0,500000)),"Reset interpolation state");
    m_assert(!strand_step(g,5000001,0,0) && !strand_particle(g,0,4) && !strand_particle(g,2,1),
        "Reject invalid forces and indices");
    return 1;
}
fn main() {
    cad_begin();
    groom_interpolation();
    let g=cad_groom(groom_lines());m_assert(g,cg_error);
    let base=groom_strip();let bind=cad_groom_binding(base,g);
    m_assert(cad_groom_attach(bind,0,0,0) && cad_groom_attach(bind,2,0,1000000) &&
             cad_groom_attach(bind,3,0,1000000),cg_error);
    m_assert(cad_groom_material(g,160,320) && cad_groom_sphere(g,cad_point_um(0,-20000,0),50000),cg_error);
    let i=0;
    while i<25 {m_assert(cad_groom_step(g,8000,-9810,-15000),cg_error);i=i+1;}
    let c=cad_groom_apply(base,bind);m_assert(c,cg_error);
    m_assert(load64(cad_cage_point(c,0))== -1000000 && load64(cad_cage_point(c,1))==1000000,"Root and unbound vertex pinned");
    let a=cad_cage_point(c,2);let b=cad_cage_point(c,3);
    m_assert(load64(a)>3000000 && load64(a)-load64(b)==2000000,"Guide travels while followers preserve width");
    let k=1;
    while k<4 {
        let p=strand_particle(g,0,k);
        let d=strand__distance(p+24,p+24-96);
        m_assert(cg_abs(d-10000)<250,"Segment length constraint");
        m_assert(strand__distance(p+24,g+40)>=49998,"Scalp keeps hair out");
        k=k+1;
    }
    let delta=cad_groom_delta(g,0,1000000);
    m_assert(load64(delta)==load64(a)-1000000,"Tip sample matches deformed cage");
    m_assert(cad_groom_guides(g)==1 && cad_groom_samples(g)==4,"Groom dimensions");
    let tip=cad_groom_point(g,0,3);
    let project=cad_project_from_groom(g,"Bent guide",600,8);
    m_assert(project,cg_error);
    let blob=cad_project_pcad(project);m_assert(blob,cg_error);
    let loaded=cad_pcad_decode(load64(blob),load64(blob+8));m_assert(loaded,cg_error);
    let feature=pc_find(pc_nodes(cad_project_part(loaded)),"guide-1");
    let sweep=j_get(feature,"points");
    m_assert(m_eq(j_string(feature,"type"),"pipeSweep") && cg_j_count(sweep)==4,"Editable guide in saved file");
    let point=pc_first(sweep);while load64(point+24) {point=load64(point+24);}
    m_assert(!cg_distance2(cg_vector(point,0),tip),"Sweep keeps the current tip");
    let mesh=cad_project_mesh(loaded);
    m_assert(mesh && j_integer(mesh,"triangles")==64 && cg_stl(mesh),"Guide sweep exports closed STL");
    m_assert(cad_groom_reset(g) && !load64(cad_groom_delta(g,0,1000000)),"Reset erases momentum");
    m_assert(load64(tip)==load64(delta),"Snapshot does not alias current pose");
    i=0;
    while i<25 {cad_groom_step(g,8000,-9810,-15000);i=i+1;}
    m_assert(load64(cad_groom_delta(g,0,1000000))==load64(delta),"Deterministic replay");
    i=0;
    while i<80 {cad_groom_step(g,0,0,0);i=i+1;}
    m_assert(cg_abs(load64(cad_groom_delta(g,0,1000000)))<20000,"Damping returns to rest");
    m_assert(!cad_groom_apply(cad_cage_subdivide(base,1),bind) && cg_error,"Stale attachment rejected");
    cad_begin();m_assert(!cad_groom_attach(bind,0,0,1000001) && cg_error,"Reject invalid guide sample");
    cad_begin();m_assert(!cad_project_from_groom(g,"Bad sides",300,3) && cg_error,"Reject invalid section");
    cad_begin();let bad=groom_lines();cg_push(cg_at(bad,0),cad_point_um(0,-30000,50000));
    m_assert(!cad_groom(bad) && cg_error,"Reject duplicate points");
    m_print(1,"CAD groom tests passed\n");return 0;
}
