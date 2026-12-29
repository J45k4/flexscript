// Track endpoint contacts and distinct via layers are independent of the
// spanning forest. A same-net stub can hang off a fully connected route.
import "fabrication.flex";

fn pc_end_touch(at,item,other,radius) {
    let used=load64(at);
    if m_eq(j_string(item,"kind"),"via") {
        store64(at,used|(j_integer(item,"layers")&j_integer(other,"layers")));
    }else if used!=3 && m_eq(j_string(item,"kind"),"track") {
        if pc_point_close(j_integer(item,"ax"),j_integer(item,"ay"),other,radius,0) {used=used|1;}
        if pc_point_close(j_integer(item,"bx"),j_integer(item,"by"),other,radius,0) {used=used|2;}
        store64(at,used);
    }
    return 0;
}
fn pc_zone_endpoint(zone,x,y,radius) {
    let grid=j_integer(zone,"grid");let offsets=j_integer(zone,"row_offsets");let runs=j_integer(zone,"runs");
    let row=pc_max(0,pct_floor_cell(grid,y-radius));
    let end=pc_min(j_integer(zone,"grid_height"),pct_ceil_cell(grid,y+radius));
    while row<end && !cg_error {
        let i=load64(offsets+row*8);let next=load64(offsets+(row+1)*8);
        while i<next && !cg_error {
            cg_step();let run=cg_at(runs,i);
            if pc_box_distance(x,y,load64(run+8)*grid,row*grid,load64(run+16)*grid,(row+1)*grid)<radius*radius {return 1;}
            i=i+1;
        }
        row=row+1;
    }
    return 0;
}
fn pc_end_review(board,contacts,issues) {
    let item=er_first(j_get(board,"copper"));let index=0;
    while item && !cg_error {
        let kind=j_string(item,"kind");let track=m_eq(kind,"track");let via=m_eq(kind,"via");
        let used=load64(contacts+index*8);
        if (track && used!=3) || (via && !(used&(used-1))) {
            let zone=er_first(j_get(board,"zones"));let r=j_integer(item,"radius");
            while zone && !cg_error {
                if load8(j_integer(zone,"contact_flags")+index) {
                    if via {used=used|j_integer(zone,"layers");}
                    else {
                        if pc_zone_endpoint(zone,j_integer(item,"ax"),j_integer(item,"ay"),r) {used=used|1;}
                        if pc_zone_endpoint(zone,j_integer(item,"bx"),j_integer(item,"by"),r) {used=used|2;}
                    }
                }
                zone=load64(zone+24);
            }
            if track && used!=3 && pc_trace_length(item) {
                let end="both";if used==1 {end="end";}else if used==2 {end="start";}
                pc_advice(issues,"track_dangling",j_string(item,"id"),end);
            }
            if via && !(used&(used-1)) {pc_advice(issues,"via_dangling",j_string(item,"id"),j_string(item,"net"));}
        }
        item=load64(item+24);index=index+1;
    }
    return !cg_error;
}
