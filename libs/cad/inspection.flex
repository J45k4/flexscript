// Mechanical project checks for v4 assemblies. Use the same evaluated mesh
// for bounds, rules and independent solid-overlap measurements. The result
// does not require an open editor, viewport state or a serialized project.
import "project-data.flex";
import "appearance.flex";
import "author.flex";
import "linalg.flex";
import "studio/pcad-bom.flex";
import "studio/pcad-circuit-math.flex";
import "spatial-batches.flex";
import "mechanical/access-checks.flex";
import "mechanical/model.flex";
import "mechanical/bearing-checks.flex";
import "mechanical/bom-usage.flex";
import "mechanical/bom.flex";
import "mechanical/cable-path.flex";
import "mechanical/collision.flex";
import "mechanical/couplings.flex";
import "mechanical/motion.flex";
import "mechanical/geometry-checks.flex";
import "mechanical/geometry-rules.flex";
import "mechanical/geometry-scenarios.flex";
import "mechanical/sweep.flex";
import "mechanical/rules.flex";
import "mechanical/contracts.flex";
import "mechanical/swept-bars.flex";
import "mechanical/swept-bounds.flex";
import "mechanical/swept-cones.flex";
import "mechanical/swept-orbits.flex";
import "mechanical/swept-path.flex";
import "mechanical/swept-planar.flex";
import "mechanical/thread-engagement.flex";

fn cad_inspect_project(project,mesh,sweep,samples) {
    cg_begin();
    if !project || !mesh || j_get(mesh,"error") {return cg_fail("Cannot inspect an invalid mesh");}
    if sweep && (samples<2 || samples>4096) {return cg_fail("Use 2 to 4096 sweep samples");}
    let catalog=j_get(mesh,"parts");
    if !pc_first(catalog) {return cg_fail("Project has no solid bodies");}
    let out=cm_ok();
    let overall=0;
    let objs=j_array();
    let style=cad_project_styles(project,catalog);
    let entry=pc_first(catalog);
    while entry {
        let o=j_object();
        cg_j_text(o,"id",j_string(entry,"id"));
        cg_j_text(o,"name",j_string(entry,"name"));
        if m_len(j_string(entry,"part")) {cg_j_text(o,"partId",j_string(entry,"part"));}
        cg_j_text(o,"color",load64(style));
        cg_j_text(o,"material",cad_mat_key(load64(style+8)));
        style=style+24;
        let eb=j_get(entry,"bounds");
        if eb {
            let p0=pc_first(eb);let p1=0;if p0 {p1=load64(p0+24);}
            if p0 && p1 {
                let lo=cg_vector(p0,0);let hi=cg_vector(p1,0);
                if !overall {overall=m_take(48);m_copy(overall,lo,24);m_copy(overall+24,hi,24);}
                else {
                    let i=0;
                    while i<24 {
                        if load64(lo+i)<load64(overall+i) {store64(overall+i,load64(lo+i));}
                        if load64(hi+i)>load64(overall+24+i) {store64(overall+24+i,load64(hi+i));}
                        i=i+8;
                    }
                }
                cm_add_bounds(o,lo,hi);
            }
        }
        j_add(objs,0,o);
        entry=load64(entry+24);
    }
    if overall {j_add(out,"bounds",cm_add_bounds(j_object(),overall,overall+24));}
    j_add(out,"objects",objs);
    j_add(out,"selection",j_object());
    let mech=cm_mrc_mechanical(project);
    if mech {j_add(out,"mechanical",j_parse(j_encode(mech)));}
    else {j_add(out,"mechanical",j_object());}
    j_add(out,"mrc",cm_mrc_run(project,"",sweep,"",samples,j_object(),mesh));
    return out;
}

fn cad_measure_project_mesh(project,mesh) {
    cg_begin();
    if !project || !mesh || j_get(mesh,"error") {return cg_fail("Cannot measure an invalid mesh");}
    let n=cg_j_count(j_get(mesh,"parts"));
    if !n {return cg_fail("Project has no solid bodies");}
    let out=cm_ok();let overlaps=j_array();let total=0;
    let bodies=cm_mrc_build_bodies(project,mesh);
    let contacts=0;let examples=cg_array();
    if !bodies || cg_error || cg_count(bodies)!=n {
        if bodies {cm_mrc_free_bodies(bodies);}
        return cg_fail("Expected one solid per project body for mesh measurement");
    }
    let threads=cm_thread_measure(project,bodies);
    let bn=cg_count(bodies);let bi=0;
    while bi<bn {
        let ba=cg_at(bodies,bi);
        if load64(ba+56) {
            let bj=bi+1;
            while bj<bn {
                let bb=cg_at(bodies,bj);
                if load64(bb+56) && cm_col_mesh_pair_overlap(
                    load64(ba+16),load64(ba+32),load64(ba+48),load64(ba+64),load64(ba+72),load64(ba+80),load64(ba+88),load64(ba+96),load64(ba+104),
                    load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),
                    50000) {
                    total=total+1;
                    let contact=threads && cm_thread_pair(threads,bi,bj);
                    if contact {contacts=contacts+1;}
                    if total<=64 || (!contact && total-contacts<=64) {
                        let row=j_object();
                        cg_j_text(row,"a",load64(ba));
                        cg_j_text(row,"b",load64(bb));
                        if contact {
                            cm_thread_measure_pair(row,threads,bi,bj);
                            cg_push(examples,row);
                        }else {j_add(overlaps,0,row);}
                    }
                }
                bj=bj+1;
            }
        }
        bi=bi+1;
    }
    cm_mrc_free_bodies(bodies);
    // Keep the 64-row cap without burying a defect behind good threads.
    let ex=0;
    while ex<cg_count(examples) && total-contacts+ex<64 {
        j_add(overlaps,0,cg_at(examples,ex));ex=ex+1;
    }
    cg_j_int(out,"objectCount",n);
    cg_j_int(out,"overlapCount",total);
    cg_j_int(out,"threadContactCount",contacts);
    cg_j_int(out,"otherOverlapCount",total-contacts);
    j_add(out,"overlaps",overlaps);
    j_add(out,"mesh",j_new(5,1));
    return out;
}
