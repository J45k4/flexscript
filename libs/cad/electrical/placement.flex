// Courtyards use the same local datum and flip-before-rotation as the pads.
import "regions.flex";
import "fabrication.flex";

fn pc_courtyard_local(part) {
    let placement=j_integer(part,"placement");let authored=j_get(placement,"courtyard");
    if !authored {authored=j_get(j_get(placement,"landPattern"),"courtyard");}
    if authored {return pc_rect_input(authored,0,j_string(part,"ref"));}
    let fp=j_get(part,"geometry");let dims=er_first(j_get(fp,"body"));
    let x=j_value(dims);dims=load64(dims+24);let y=j_value(dims);dims=load64(load64(dims+24)+24);
    let r=x+j_value(dims);let t=y+j_value(load64(dims+24));
    let pad=er_first(j_get(part,"pads"));let reverse=(360-j_integer(part,"rotation"))%360;
    let ox=j_integer(part,"x");let oy=j_integer(part,"y");let side=pc_side(part);
    while pad {
        let a=pc_rotate(j_integer(pad,"ax")-ox,j_integer(pad,"ay")-oy,reverse);
        let b=pc_rotate(j_integer(pad,"bx")-ox,j_integer(pad,"by")-oy,reverse);
        let radius=j_integer(pad,"radius");
        x=pc_min(x,pc_min(load64(a)*side,load64(b)*side)-radius);
        y=pc_min(y,pc_min(load64(a+8),load64(b+8))-radius);
        r=pc_max(r,pc_max(load64(a)*side,load64(b)*side)+radius);
        t=pc_max(t,pc_max(load64(a+8),load64(b+8))+radius);
        pad=load64(pad+24);
    }
    return pc_rect(x-250,y-250,r+250,t+250,0,j_string(part,"ref"),placement);
}
fn pc_courtyard(part) {
    let local=pc_courtyard_local(part);if !local {return 0;}
    let angle=j_integer(part,"rotation");let side=pc_side(part);let mask=1;if side<0 {mask=2;}
    let a=pc_footprint_offset(load64(local),load64(local+8),angle,side);
    let b=pc_footprint_offset(load64(local+16),load64(local+24),angle,side);
    let x=j_integer(part,"x");let y=j_integer(part,"y");let source=j_integer(part,"placement");
    let box=pc_rect(x+load64(a),y+load64(a+8),x+load64(b),y+load64(b+8),mask,j_string(part,"ref"),source);
    store64(box+56,er_flag(source,"allowOverlap"));return box;
}
fn pc_registration(board,parts,issues) {
    let substrate=j_get(j_integer(board,"source_record"),"board");let row=er_list(substrate,"registrationChecks");
    while row && !cg_error {
        let ra=j_string(row,"refA");let rb=j_string(row,"refB");let a=j_integer(parts,ra);let b=j_integer(parts,rb);
        let delta=pc_xy(j_get(row,"expectedDeltaMm"));let tol=pc_field(row,"toleranceMm",50,0,100000);
        if !a || !b || a==b {pc_issue(issues,"registration_missing",ra,rb);}
        else if cg_abs(j_integer(b,"x")-j_integer(a,"x")-load64(delta))>tol
            || cg_abs(j_integer(b,"y")-j_integer(a,"y")-load64(delta+8))>tol {pc_issue(issues,"mezzanine_misaligned",ra,rb);}
        row=load64(row+24);
    }
    return 0;
}
fn pc_keepout_review(board,boxes,issues) {
    let keepouts=j_integer(board,"keepouts");let k=0;
    while k<cg_count(keepouts) && !cg_error {
        let box=cg_at(keepouts,k);let kind=load64(box+56);let name=load64(box+40);
        let exempt=j_string(load64(box+48),"excludeRef");
        if kind&1 {
            let i=0;
            while i<cg_count(boxes) && !cg_error {
                cg_step();let other=cg_at(boxes,i);
                if !m_eq(exempt,load64(other+40)) && pc_rect_intersects(box,other,0) {
                    pc_issue(issues,"keepout_violation",load64(other+40),name);
                }
                i=i+1;
            }
        }
        let item=er_first(j_get(board,"copper"));
        while item && !cg_error && (kind&14) {
            cg_step();
            if (kind&pc_region_kind(j_string(item,"kind"))) && (!m_len(exempt) || !m_eq(exempt,j_string(item,"ref")))
                && pc_rect_shape(box,item,0) {pc_issue(issues,"keepout_violation",j_string(item,"id"),name);}
            item=load64(item+24);
        }
        k=k+1;
    }
    return 0;
}
fn pc_placement_review(board,issues) {
    let fab=j_get(board,"fab");let gap=j_integer(fab,"courtyard_clearance");
    let check=j_integer(fab,"check_courtyards");let boxes=cg_array();let parts=j_object();
    let part=er_first(j_get(board,"components"));
    while part && !cg_error {
        let ref=j_string(part,"ref");let box=pc_courtyard(part);if !box || cg_error {return 0;}
        cg_j_int(parts,ref,part);
        if check {
            let source=load64(box+48);
            if !er_flag(source,"allowOverhang") && pc_rect_outside(board,box,0) {
                pc_advice(issues,"courtyard_off_board",ref,"outline");
            }
            if j_get(source,"courtyard") || j_get(j_get(source,"landPattern"),"courtyard") {
                let pad=er_first(j_get(part,"pads"));
                while pad && !cg_error {
                    let r=j_integer(pad,"radius");
                    if pc_min(j_integer(pad,"ax"),j_integer(pad,"bx"))-r<load64(box)
                        || pc_max(j_integer(pad,"ax"),j_integer(pad,"bx"))+r>load64(box+16)
                        || pc_min(j_integer(pad,"ay"),j_integer(pad,"by"))-r<load64(box+8)
                        || pc_max(j_integer(pad,"ay"),j_integer(pad,"by"))+r>load64(box+24) {
                        pc_issue(issues,"courtyard_excludes_pad",ref,j_string(pad,"id"));
                    }
                    pad=load64(pad+24);
                }
            }
            let hole=er_first(j_get(board,"holes"));
            while hole && !cg_error {
                if m_eq(j_string(hole,"kind"),"mount") && !m_eq(j_string(hole,"ref"),ref)
                    && pc_shape_touches_rect(hole,load64(box),load64(box+8),load64(box+16),load64(box+24)) {
                    pc_issue(issues,"npth_inside_courtyard",j_string(hole,"id"),ref);
                }
                hole=load64(hole+24);
            }
            let i=0;
            while i<cg_count(boxes) && !load64(box+56) && !cg_error {
                cg_step();let other=cg_at(boxes,i);
                if !load64(other+56) && pc_rect_intersects(box,other,gap) {
                    pc_issue(issues,"courtyard_overlap",load64(other+40),ref);
                }
                i=i+1;
            }
        }
        cg_push(boxes,box);part=load64(part+24);
    }
    pc_keepout_review(board,boxes,issues);pc_registration(board,parts,issues);
    return !cg_error;
}
