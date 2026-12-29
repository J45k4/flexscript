// Geometric manufacturing rules act on the compiled copper, including
// declared net class minima and the selected layer's fabrication profile.
import "geometry.flex";

fn pc_diagnostic(issues,severity,kind,a,b) {
    let row=j_object();cg_j_text(row,"kind",kind);cg_j_text(row,"a",a);cg_j_text(row,"b",b);
    cg_j_text(row,"severity",severity);j_add(issues,0,row);return row;
}
fn pc_issue(issues,kind,a,b) {
    return pc_diagnostic(issues,"error",kind,a,b);
}
fn pc_measure(issues,kind,id,key,actual,limit) {
    let row=pc_diagnostic(issues,"error",kind,id,key);
    cg_j_int(row,"actual",actual);cg_j_int(row,"limit",limit);return 0;
}
fn pc_advice(issues,kind,id,item) {
    pc_diagnostic(issues,"warning",kind,id,item);return 0;
}
fn pc_drc_status(issues,needed) {
    if needed {return "violations";}
    let row=er_first(issues);if !row {return "checks_passed";}
    while row {
        if !m_eq(j_string(row,"severity"),"warning") {return "violations";}
        row=load64(row+24);
    }
    return "warnings";
}
fn pc_trace_length(shape) {
    return cg_sqrt(pc_sq(j_integer(shape,"ax")-j_integer(shape,"bx"))+pc_sq(j_integer(shape,"ay")-j_integer(shape,"by")));
}
fn pc_fab_track(board,fab,track,issues) {
    let layer=pc_layer_profile(board,track);let id=j_string(track,"id");
    let limit=j_integer(fab,"maximum_width");if layer {limit=pc_min(limit,j_integer(layer,"maximum_width"));}
    let width=j_integer(track,"width");
    if width>limit {pc_measure(issues,"maximum_track_width",id,"width_um",width,limit);}
    let length=pc_trace_length(track);
    if !length {pc_issue(issues,"zero_length_track",id,"1um_grid");}
    else if length<j_integer(fab,"min_segment_length") {pc_measure(issues,"short_segment",id,"length_um",length,j_integer(fab,"min_segment_length"));}
    if length>j_integer(fab,"max_segment_length") {pc_measure(issues,"long_segment",id,"length_um",length,j_integer(fab,"max_segment_length"));}
    let step=j_integer(fab,"angle_step");let dx=cg_abs(j_integer(track,"ax")-j_integer(track,"bx"));
    let dy=cg_abs(j_integer(track,"ay")-j_integer(track,"by"));
    if step && dx && dy && (step==90 || dx!=dy) {pc_issue(issues,"track_angle",id,m_int(step));}
    if j_integer(fab,"forbidden_layers")&j_integer(track,"layers") {pc_issue(issues,"forbidden_layer",id,j_string(track,"layer"));}
    return 0;
}
fn pc_fab_hole(board,fab,hole,issues) {
    let id=j_string(hole,"id");let drill=j_integer(hole,"drill");let kind=j_string(hole,"kind");
    let via=m_eq(kind,"via");let plating=!m_eq(kind,"mount");let type=j_string(hole,"type");
    let diameter=j_integer(hole,"radius")*2;let span=j_integer(board,"thickness");
    let min_drill=j_integer(fab,"min_drill");let min_diameter=j_integer(fab,"min_via_diameter");
    if via {
        span=j_integer(hole,"span_um");
        let from=j_string(hole,"start_layer");let to=j_string(hole,"end_layer");
        let forbidden=j_integer(fab,"forbidden_layers");
        if forbidden&pc_layer(board,from) {pc_issue(issues,"forbidden_layer",id,from);}
        if forbidden&pc_layer(board,to) {pc_issue(issues,"forbidden_layer",id,to);}
        if m_eq(type,"micro") {min_drill=j_integer(fab,"min_microvia_drill");min_diameter=j_integer(fab,"min_microvia_diameter");}
        if (m_eq(type,"blind") && !j_integer(fab,"allow_blind")) || (m_eq(type,"buried") && !j_integer(fab,"allow_buried"))
            || (m_eq(type,"micro") && !j_integer(fab,"allow_microvias")) {pc_issue(issues,"via_type_not_allowed",id,type);}
        if diameter<min_diameter {pc_measure(issues,"minimum_via_diameter",id,"diameter_um",diameter,min_diameter);}
        if diameter>j_integer(fab,"max_via_diameter") {pc_measure(issues,"maximum_via_diameter",id,"diameter_um",diameter,j_integer(fab,"max_via_diameter"));}
    }
    if drill<min_drill {pc_measure(issues,"min_drill_violation",id,"drill_um",drill,min_drill);}
    if drill>j_integer(fab,"max_drill") {pc_measure(issues,"max_drill_violation",id,"drill_um",drill,j_integer(fab,"max_drill"));}
    if plating {
        let ring=(diameter-drill)/2;if j_get(hole,"ring_um") {ring=j_integer(hole,"ring_um");}
        if ring<j_integer(fab,"min_annular_ring") {pc_measure(issues,"annular_ring",id,"ring_um",ring,j_integer(fab,"min_annular_ring"));}
        let ratio=j_integer(fab,"max_aspect_ratio");
        if ratio && span*1000>drill*ratio {pc_measure(issues,"drill_aspect_ratio",id,"ratio_milli",(span*1000+drill-1)/drill,ratio);}
    }
    let gap=j_integer(fab,"min_hole_to_copper");let center=j_integer(fab,"require_centered_vias");
    let allow=j_integer(fab,"allow_via_in_pad");
    if gap || (via && (center || !allow)) {
        let shape=er_first(j_get(board,"copper"));
        while shape && !cg_error {
            cg_step();
            if pc_drill_layers(hole,shape) && !m_eq(id,j_string(shape,"id")) {
                let other=j_string(shape,"id");let same=m_len(j_string(hole,"net")) && m_eq(j_string(shape,"net"),j_string(hole,"net"));
                if gap && !same && pc_mount_clearance(hole,shape,gap) {pc_issue(issues,"hole_copper_clearance",id,other);}
                if via && !allow && m_eq(j_string(shape,"kind"),"pad") && pc_mount_clearance(hole,shape,0) {
                    pc_issue(issues,"via_in_pad",id,other);
                }
                if center && via && same && m_eq(j_string(shape,"kind"),"track") {
                    let x=j_integer(hole,"ax");let y=j_integer(hole,"ay");
                    let da=pc_sq(x-j_integer(shape,"ax"))+pc_sq(y-j_integer(shape,"ay"));
                    let db=pc_sq(x-j_integer(shape,"bx"))+pc_sq(y-j_integer(shape,"by"));
                    if pc_min(da,db)>0 && pc_min(da,db)<=pc_sq(diameter/2) {pc_issue(issues,"via_off_center",id,other);}
                }
            }
            shape=load64(shape+24);
        }
    }
    return 0;
}
fn pc_zone_overlap(a,b) {
    let n=cg_count(a);let m=cg_count(b);
    if cb_contains(a,cg_at(b,0)) || cb_contains(b,cg_at(a,0)) {return 1;}
    let i=0;
    while i<n && !cg_error {
        let start=cg_at(a,i);let end=cg_at(a,(i+1)%n);let j=0;
        while j<m && !cg_error {
            cg_step();
            if cs_intersects(start,end,cg_at(b,j),cg_at(b,(j+1)%m)) {return 1;}
            j=j+1;
        }
        i=i+1;
    }
    return 0;
}
fn pc_review_pad_numbers(board,issues) {
    let part=er_first(j_get(board,"components"));
    while part && !cg_error {
        let pad=er_first(j_get(part,"pads"));let labels=j_object();
        while pad && !cg_error {
            let number=j_string(pad,"pad_number");
            if m_len(number) {
                let prior=j_integer(labels,number);
                if prior && !m_eq(j_string(prior,"net"),j_string(pad,"net")) {
                    pc_issue(issues,"conflicting_pad_nets",j_string(prior,"id"),j_string(pad,"id"));
                }else if !prior {cg_j_int(labels,number,pad);}
            }
            pad=load64(pad+24);
        }
        part=load64(part+24);
    }
    return !cg_error;
}
fn pc_fabrication(board,issues) {
    pc_review_pad_numbers(board,issues);
    let fab=j_get(board,"fab");
    if j_get(board,"stackup_um") && j_integer(board,"stackup_um")!=j_integer(board,"thickness") {
        let note=pc_diagnostic(issues,"warning","stackup_thickness","board","thickness_um");
        cg_j_int(note,"nominal",j_integer(board,"thickness"));cg_j_int(note,"sum",j_integer(board,"stackup_um"));
    }
    if j_integer(board,"width")>j_integer(fab,"max_width_mm") || j_integer(board,"height")>j_integer(fab,"max_height_mm") {
        pc_issue(issues,"board_size","board","manufacturer");
    }
    let item=er_first(j_get(board,"copper"));let vias=0;
    while item && !cg_error {
        if m_eq(j_string(item,"kind"),"track") {pc_fab_track(board,fab,item,issues);}
        if m_eq(j_string(item,"kind"),"via") {vias=vias+1;}
        item=load64(item+24);
    }
    if vias>j_integer(fab,"max_vias") {pc_measure(issues,"too_many_vias","board","vias",vias,j_integer(fab,"max_vias"));}
    let zone=er_first(j_get(board,"zones"));
    while zone && !cg_error {
        let other=load64(zone+24);
        while other && !cg_error {
            if j_integer(zone,"layers")==j_integer(other,"layers") && j_integer(zone,"priority")==j_integer(other,"priority")
                && !m_eq(j_string(zone,"net"),j_string(other,"net"))
                && pc_zone_overlap(j_integer(zone,"ring"),j_integer(other,"ring")) {
                pc_issue(issues,"zone_priority_conflict",j_string(zone,"id"),j_string(other,"id"));
            }
            other=load64(other+24);
        }
        if (j_integer(fab,"forbidden_layers")&j_integer(zone,"layers")) {pc_issue(issues,"forbidden_layer",j_string(zone,"id"),j_string(zone,"layer"));}
        zone=load64(zone+24);
    }
    let hole=er_first(j_get(board,"holes"));
    while hole && !cg_error {pc_fab_hole(board,fab,hole,issues);hole=load64(hole+24);}
    return !cg_error;
}
