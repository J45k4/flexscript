// Exposed copper openings on each outer layer. Tented vias have no opening.
// Keep drill voids out of aperture geometry, since the silk also avoids holes.
import "placement.flex";
fn pc_apertures(board,issues) {
    let list=j_array();let fab=j_get(board,"fab");let growth=j_integer(fab,"mask_expansion");
    let item=er_first(j_get(board,"copper"));
    while item && !cg_error {
        let kind=j_string(item,"kind");let mask=j_integer(item,"layers")&3;
        if mask && (m_eq(kind,"pad") || (m_eq(kind,"via") && !j_integer(fab,"tent_vias"))) {
            let aperture=j_parse(j_encode(item));let r=j_integer(item,"radius")+growth;
            let rect=j_integer(item,"rect");let closed=r<=0 || r*2<=j_integer(item,"drill");
            if rect {
                closed=j_integer(item,"width")+growth*2<=j_integer(item,"drill_x")
                    || j_integer(item,"height")+growth*2<=j_integer(item,"drill_y");
                cg_j_int(aperture,"ax",j_integer(item,"ax")-growth);cg_j_int(aperture,"ay",j_integer(item,"ay")-growth);
                cg_j_int(aperture,"bx",j_integer(item,"bx")+growth);cg_j_int(aperture,"by",j_integer(item,"by")+growth);
                r=0;
            }
            if closed {
                pc_issue(issues,"mask_aperture_too_small",j_string(item,"id"),"mask");
            }else {
                cg_j_int(aperture,"layers",mask);cg_j_int(aperture,"radius",r);cg_j_int(aperture,"drill",0);
                if pc_edge_clearance(board,aperture,0) {pc_issue(issues,"mask_off_board",j_string(item,"id"),"outline");}
                j_add(list,0,aperture);
            }
        }
        item=load64(item+24);
    }
    let hole=er_first(j_get(board,"holes"));
    while hole && !cg_error {
        if m_eq(j_string(hole,"kind"),"mount") {
            let opening=j_get(hole,"opening");
            if !opening {opening=hole;}
            opening=j_parse(j_encode(opening));cg_j_int(opening,"layers",3);
            cg_j_int(opening,"drill",0);j_add(list,0,opening);
        }
        hole=load64(hole+24);
    }
    return list;
}
fn pc_mask_pairs(board,openings,issues) {
    let fab=j_get(board,"fab");let web=j_integer(fab,"min_mask_web");
    let order=pc_sweep(openings,web,0);let i=0;let count=cg_j_count(openings);
    while i<count && !cg_error {
        let a=load64(order+i*8);let left=load64(a+32);let j=i+1;
        while j<count && !cg_error && load64(load64(order+j*8))<=load64(a+8) {
            let b=load64(order+j*8);let right=load64(b+32);cg_step();
            if pc_sweep_y(a,b) && (j_integer(left,"layers")&j_integer(right,"layers")) {
                let r=j_integer(left,"radius")+j_integer(right,"radius");
                if pc_close(left,right,r,0) && (!m_len(j_string(left,"net")) || !m_eq(j_string(left,"net"),j_string(right,"net"))) {
                    pc_issue(issues,"mask_bridge",j_string(left,"id"),j_string(right,"id"));
                }else if web && pc_close(left,right,r+web,1) {
                    pc_issue(issues,"mask_web",j_string(left,"id"),j_string(right,"id"));
                }
            }
            j=j+1;
        }
        i=i+1;
    }
    if j_integer(fab,"mask_expansion")>0 {
        let aperture=er_first(openings);
        while aperture && !cg_error {
            let item=er_first(j_get(board,"copper"));
            while item && !cg_error {
                cg_step();
                if (j_integer(aperture,"layers")&j_integer(item,"layers")) && !m_eq(j_string(aperture,"net"),j_string(item,"net"))
                    && (m_eq(j_string(item,"kind"),"track") || (m_eq(j_string(item,"kind"),"via") && j_integer(fab,"tent_vias")))
                    && pc_close(aperture,item,j_integer(aperture,"radius")+j_integer(item,"radius"),1) {
                    pc_issue(issues,"mask_exposes_copper",j_string(aperture,"id"),j_string(item,"id"));
                }
                item=load64(item+24);
            }
            aperture=load64(aperture+24);
        }
    }
    return 0;
}
fn pc_silk_side(layer) {
    if !m_len(layer) || m_eq(layer,"front") || m_eq(layer,"F.SilkS") || m_eq(layer,"F.Silk") {return 1;}
    if m_eq(layer,"back") || m_eq(layer,"B.SilkS") || m_eq(layer,"B.Silk") {return 2;}
    return cg_fail("Silkscreen text needs a front or back silk layer");
}
// Use a full em per character and half the stroke beyond the ink box.
// This conservative envelope is independent of host fonts.
fn pc_silk_box(row,text,x,y,side,id,fab,issues) {
    if !m_len(text) || !pc_text(text) {return cg_fail("Invalid silkscreen text");}
    let size=1000;let stroke=150;let angle=0;let align="center";
    let mirrored=side==2;
    if row {
        size=pc_field(row,"size",1200,50,100000);
        stroke=pc_field(row,"thickness",pc_max(100,size*16/100),1,10000);
        angle=er_integer(row,"rotation",0,270);mirrored=pc_setting(row,"mirrored",mirrored);
        if j_get(row,"align") {align=j_string(row,"align");}
    }
    if angle%90 || (!m_eq(align,"left") && !m_eq(align,"center") && !m_eq(align,"right")) {
        return cg_fail("Silk text needs a quarter turn and left, center or right alignment");
    }
    if mirrored!=(side==2) {pc_advice(issues,"silk_mirrored",id,"layer");}
    if size<j_integer(fab,"min_text_height") {pc_measure(issues,"silk_text_height",id,"height_um",size,j_integer(fab,"min_text_height"));}
    if stroke<j_integer(fab,"min_text_thickness") {pc_measure(issues,"silk_text_thickness",id,"stroke_um",stroke,j_integer(fab,"min_text_thickness"));}
    let width=m_len(text)*size;let left=-width/2;
    if m_eq(align,"left") {left=0;}else if m_eq(align,"right") {left=-width;}
    let sign=1;if mirrored {sign=-1;}
    let half=(stroke+1)/2;
    let a=pc_rotate((left-half)*sign,-size/2-half,angle);
    let b=pc_rotate((left+width+half)*sign,(size+1)/2+half,angle);
    return pc_rect(x+load64(a),y+load64(a+8),x+load64(b),y+load64(b+8),side,id,row);
}
fn pc_silk_review(board,openings,issues) {
    let fab=j_get(board,"fab");let gap=j_integer(fab,"silk_clearance");
    let boxes=cg_array();let c=er_first(j_get(board,"components"));
    while c && !cg_error {
        let x=j_integer(c,"x");let y=j_integer(c,"y")-5000;let side=1;
        if pc_side(c)<0 {side=2;}
        if j_get(c,"reference_x") {x=x+j_integer(c,"reference_x");y=j_integer(c,"y")+j_integer(c,"reference_y");}
        let ref=j_string(c,"ref");
        cg_push(boxes,pc_silk_box(0,ref,x,y,side,ref,fab,issues));c=load64(c+24);
    }
    let text=er_list(j_get(j_integer(board,"source_record"),"board"),"texts");
    while text && !cg_error {
        let at=pc_xy(j_get(text,"at"));let side=pc_silk_side(er_text(text,"layer"));let name=j_string(text,"id");
        if !m_len(name) {name=m_cat("text-",m_int(cg_count(boxes)));}
        cg_push(boxes,pc_silk_box(text,j_string(text,"text"),load64(at),load64(at+8),side,name,fab,issues));
        text=load64(text+24);
    }
    let i=0;
    while i<cg_count(boxes) && !cg_error {
        let b=cg_at(boxes,i);let id=load64(b+40);
        if pc_rect_outside(board,b,gap) {pc_advice(issues,"silk_off_board",id,"outline");}
        let j=i+1;
        while j<cg_count(boxes) && !cg_error {
            cg_step();let other=cg_at(boxes,j);
            if pc_rect_intersects(b,other,gap) {pc_advice(issues,"silk_overlap",id,load64(other+40));}
            j=j+1;
        }
        let pad=er_first(openings);
        while pad && !cg_error {
            cg_step();
            if pc_rect_shape(b,pad,gap) {pc_advice(issues,"silk_over_pad",id,j_string(pad,"id"));}
            pad=load64(pad+24);
        }
        i=i+1;
    }
    return !cg_error;
}
fn pc_mask_review(board,issues) {
    let fab=j_get(board,"fab");let openings=pc_apertures(board,issues);
    pc_mask_pairs(board,openings,issues);
    if j_integer(fab,"check_silkscreen") {pc_silk_review(board,openings,issues);}
    return !cg_error;
}
