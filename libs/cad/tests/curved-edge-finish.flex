import "cad/author.flex";

fn cef_ref(chain) {
    let pts=load64(chain);let nlist=load64(chain+8);let mlist=load64(chain+16);
    let k=cg_count(nlist);let mid_i=k/2;
    let a=cg_at(pts,0);let b=cg_at(pts,k);let mid=cg_at(pts,mid_i);
    let n=cg_at(nlist,mid_i);let m=cg_at(mlist,mid_i);
    let ref=j_object();
    let ja=cg_json_array();cg_json_push(ja,cg_json_number(load64(a)));cg_json_push(ja,cg_json_number(load64(a+8)));cg_json_push(ja,cg_json_number(load64(a+16)));
    let jb=cg_json_array();cg_json_push(jb,cg_json_number(load64(b)));cg_json_push(jb,cg_json_number(load64(b+8)));cg_json_push(jb,cg_json_number(load64(b+16)));
    let jmid=cg_json_array();cg_json_push(jmid,cg_json_number(load64(mid)));cg_json_push(jmid,cg_json_number(load64(mid+8)));cg_json_push(jmid,cg_json_number(load64(mid+16)));
    let jn=cg_json_array();cg_json_push(jn,cg_json_number(load64(n)/1000));cg_json_push(jn,cg_json_number(load64(n+8)/1000));cg_json_push(jn,cg_json_number(load64(n+16)/1000));
    let jm=cg_json_array();cg_json_push(jm,cg_json_number(load64(m)/1000));cg_json_push(jm,cg_json_number(load64(m+8)/1000));cg_json_push(jm,cg_json_number(load64(m+16)/1000));
    let jns=cg_json_array();cg_json_push(jns,jn);cg_json_push(jns,jm);
    j_add(ref,"a",ja);j_add(ref,"b",jb);j_add(ref,"mid",jmid);j_add(ref,"normals",jns);
    cg_j_set(ref,"curved",j_new(5,1));
    return ref;
}

fn cef_assert_watertight(project,label) {
    m_assert(project,m_cat(label,": add failed"));
    let mesh=cad_project_mesh(project);
    let cv=j_get(mesh,"closed");
    m_assert(cv && load64(cv+8),m_cat(label,": mesh not closed"));
    m_assert(cg_stl(mesh)!=0,m_cat(label,": STL invalid"));
    return 1;
}

fn main() {
    // 1. Filleted plate curved end-arc: chamfer, fillet, and second arc finish on non-convex result.
    let p=cad_project_new("FilletedPlate");
    cad_project_add_primitive(p,"native-sketch-1","rectangle",cg_v(-40000000,-30000000,0),cg_v(40000000,30000000,0));
    p=cad_project_add_extrusion(p,"native-sketch-1",1,16000000,"newBody");
    let e1=j_object();
    let a1=cg_json_array();cg_json_push(a1,j_number(40));cg_json_push(a1,j_number(-30));cg_json_push(a1,j_number(16));
    let b1=cg_json_array();cg_json_push(b1,j_number(40));cg_json_push(b1,j_number(30));cg_json_push(b1,j_number(16));
    let n1=cg_json_array();cg_json_push(n1,j_number(0));cg_json_push(n1,j_number(0));cg_json_push(n1,j_number(1));
    let n2=cg_json_array();cg_json_push(n2,j_number(1));cg_json_push(n2,j_number(0));cg_json_push(n2,j_number(0));
    let ns1=cg_json_array();cg_json_push(ns1,n1);cg_json_push(ns1,n2);
    j_add(e1,"a",a1);j_add(e1,"b",b1);j_add(e1,"normals",ns1);
    let edges1=cg_json_array();cg_json_push(edges1,e1);
    p=cad_project_add_edge_finish(p,"fillet",6000000,edges1);
    m_assert(p,cg_error);

    cg_begin();
    let bodies=pc_evaluate_part(cad_project_item(p),cg_array());
    let chains=pc_body_curved_edges(load64(cg_at(bodies,0)+24));
    let front_arc=0;let back_arc=0;let i=0;
    while i<cg_count(chains) {
        let ch=cg_at(chains,i);
        if !load64(ch+40) {
            let y=load64(cg_at(load64(ch),0)+8);
            if y< -29000000 {front_arc=ch;}
            if y>29000000 {back_arc=ch;}
        }
        i=i+1;
    }
    m_assert(front_arc && back_arc,"Expected both fillet end arcs");
    // On the front face the top and right edges are tangent to the fillet.
    // Both must still be selectable as individual straight runs.
    let rim=pc_body_edges(load64(cg_at(bodies,0)+24));let lines=0;let chords=0;i=0;
    while i<cg_count(rim) {
        let edge=cg_at(rim,i);let a=load64(edge);let b=load64(edge+8);
        if load64(a+8)==-30000000 && load64(b+8)==-30000000 {
            if load64(a)==load64(b) || load64(a+16)==load64(b+16) {
                m_assert(load64(edge+48),"A straight side remains selectable up to tangency");lines=lines+1;
            }else {
                m_assert(!load64(edge+48),"All fillet chords belong to the curved rim");chords=chords+1;
            }
        }
        i=i+1;
    }
    m_assert(lines==4 && chords==cg_count(load64(front_arc+8)),"Keep tangent lines separate from the complete fillet arc");
    let ef=cg_json_array();cg_json_push(ef,cef_ref(front_arc));
    cef_assert_watertight(cad_project_add_edge_finish(p,"chamfer",2000000,ef),"Plate arc chamfer");
    let p_fi=cad_project_add_edge_finish(p,"fillet",2000000,ef);
    cef_assert_watertight(p_fi,"Plate arc fillet");
    let eb=cg_json_array();cg_json_push(eb,cef_ref(back_arc));
    cef_assert_watertight(cad_project_add_edge_finish(p_fi,"chamfer",2000000,eb),"Plate second arc chamfer");

    // 2. Cylinder top and bottom circular rims.
    let pc=cad_project_new("Cylinder");
    cad_project_add_primitive(pc,"native-sketch-1","circle",cg_v(0,0,0),cg_v(20000000,0,0));
    pc=cad_project_add_extrusion(pc,"native-sketch-1",1,30000000,"newBody");
    cg_begin();
    let bc=pc_evaluate_part(cad_project_item(pc),cg_array());
    let chc=pc_body_curved_edges(load64(cg_at(bc,0)+24));
    let top_rim=0;let bot_rim=0;i=0;
    while i<cg_count(chc) {
        let ch=cg_at(chc,i);
        if load64(ch+32) {
            let z=load64(cg_at(load64(ch),0)+16);
            if z>29000000 {top_rim=ch;}
            if z<1000000 {bot_rim=ch;}
        }
        i=i+1;
    }
    m_assert(top_rim && bot_rim,"Expected cylinder top and bottom rims");
    let et=cg_json_array();cg_json_push(et,cef_ref(top_rim));
    cef_assert_watertight(cad_project_add_edge_finish(pc,"chamfer",3000000,et),"Cylinder top chamfer");
    let pc_fi=cad_project_add_edge_finish(pc,"fillet",3000000,et);
    cef_assert_watertight(pc_fi,"Cylinder top fillet");
    let ebt=cg_json_array();cg_json_push(ebt,cef_ref(bot_rim));
    cef_assert_watertight(cad_project_add_edge_finish(pc_fi,"chamfer",3000000,ebt),"Cylinder bottom chamfer");

    // 3. Through-hole circular rim chamfer and fillet.
    let ph=cad_project_new("PlateHole");
    cad_project_add_primitive(ph,"native-sketch-1","rectangle",cg_v(-40000000,-30000000,0),cg_v(40000000,30000000,0));
    cad_project_add_primitive(ph,"native-sketch-1","circle",cg_v(0,0,0),cg_v(10000000,0,0));
    ph=cad_project_add_extrusion(ph,"native-sketch-1",1,16000000,"newBody");
    cg_begin();
    let bh=pc_evaluate_part(cad_project_item(ph),cg_array());
    let chh=pc_body_curved_edges(load64(cg_at(bh,0)+24));
    let hole_rim=0;i=0;
    while i<cg_count(chh) {
        let ch=cg_at(chh,i);
        if load64(ch+32) && load64(cg_at(load64(ch),0)+16)>15000000 {hole_rim=ch;}
        i=i+1;
    }
    m_assert(hole_rim,"Expected circular hole rim");
    let eh=cg_json_array();cg_json_push(eh,cef_ref(hole_rim));
    cef_assert_watertight(cad_project_add_edge_finish(ph,"chamfer",2000000,eh),"Hole rim chamfer");
    cef_assert_watertight(cad_project_add_edge_finish(ph,"fillet",2000000,eh),"Hole rim fillet");

    // 4. Boss-on-plate top rim and concave base rim chamfer and fillet.
    let pb=cad_project_new("BossOnPlate");
    cad_project_add_primitive(pb,"native-sketch-1","rectangle",cg_v(-30000000,-30000000,0),cg_v(30000000,30000000,0));
    pb=cad_project_add_extrusion(pb,"native-sketch-1",1,10000000,"newBody");
    pb=cad_project_add_plane_sketch(pb,"XY");
    cad_project_add_primitive(pb,"native-sketch-2","circle",cg_v(0,0,0),cg_v(15000000,0,0));
    pb=cad_project_add_extrusion(pb,"native-sketch-2",1,25000000,"join");
    cg_begin();
    let bb=pc_evaluate_part(cad_project_item(pb),cg_array());
    let chb=pc_body_curved_edges(load64(cg_at(bb,0)+24));
    let b_top=0;let b_base=0;i=0;
    while i<cg_count(chb) {
        let ch=cg_at(chb,i);
        if load64(ch+32) {
            let z=load64(cg_at(load64(ch),0)+16);
            if z>24000000 {b_top=ch;}
            if z>9000000 && z<11000000 {b_base=ch;}
        }
        i=i+1;
    }
    m_assert(b_top && b_base,"Expected boss top and concave base rims");
    let ebt2=cg_json_array();cg_json_push(ebt2,cef_ref(b_top));
    cef_assert_watertight(cad_project_add_edge_finish(pb,"fillet",2000000,ebt2),"Boss top fillet");
    let ebb=cg_json_array();cg_json_push(ebb,cef_ref(b_base));
    cef_assert_watertight(cad_project_add_edge_finish(pb,"chamfer",2000000,ebb),"Boss base chamfer");
    cef_assert_watertight(cad_project_add_edge_finish(pb,"fillet",2000000,ebb),"Boss base fillet");
    return 0;
}
