// Conservative axis-aligned courtyard, label and keepout envelopes in µm.
// [left,bottom,right,top,layer mask,display id,source record,placement flags]
import "constraints.flex";
fn pc_rect(x0,y0,x1,y1,mask,name,record) {
    let box=m_take(64);
    store64(box,pc_min(x0,x1));store64(box+8,pc_min(y0,y1));
    store64(box+16,pc_max(x0,x1));store64(box+24,pc_max(y0,y1));
    store64(box+32,mask);store64(box+40,name);store64(box+48,record);store64(box+56,0);
    return box;
}
fn pc_rect_input(record,mask,name) {
    let a=0;let b=0;
    if j_kind(record)==3 && cg_j_count(record)==4 {
        let x=load64(record+16);let y=load64(x+24);let r=load64(y+24);let t=load64(r+24);
        a=cg_v(pc_um(x),pc_um(y),0);b=cg_v(pc_um(r),pc_um(t),0);
    }else {a=pc_xy(j_get(record,"min"));b=pc_xy(j_get(record,"max"));}
    if load64(a)>=load64(b) || load64(a+8)>=load64(b+8) {return cg_fail("Rectangle requires ordered, nonzero min and max corners");}
    return pc_rect(load64(a),load64(a+8),load64(b),load64(b+8),mask,name,record);
}
fn pc_region_kind(k) {
    if m_eq(k,"component") || m_eq(k,"module") {return 1;}
    if m_eq(k,"track") || m_eq(k,"tracks") || m_eq(k,"routing") {return 2;}
    if m_eq(k,"via") || m_eq(k,"vias") {return 4;}
    if m_eq(k,"pad") || m_eq(k,"pads") {return 8;}
    if m_eq(k,"zone") || m_eq(k,"zones") {return 16;}
    if !m_len(k) || m_eq(k,"copper") {return 30;}
    if m_eq(k,"all") {return 31;}
    return cg_fail("Unknown keepout kind");
}
fn pc_region_compile(board,substrate) {
    let zones=cg_array();let row=er_list(substrate,"keepouts");
    while row && !cg_error {
        if !pc_fields(row,"[\"name\",\"id\",\"min\",\"max\",\"layer\",\"kind\",\"excludeRef\",\"clearance\"]") {return 0;}
        if j_get(row,"excludeRef") && !cg_id(j_string(row,"excludeRef")) {return cg_fail("Invalid keepout reference exemption");}
        let layer=er_text(row,"layer");let mask=j_integer(board,"all_layers");
        if m_len(layer) && !m_eq(layer,"All") && !m_eq(layer,"all") {
            if m_eq(layer,"front") || m_eq(layer,"F.CrtYd") {mask=1;}else if m_eq(layer,"back") || m_eq(layer,"B.CrtYd") {mask=2;}else {mask=pc_layer(board,layer);}
        }
        let name=j_string(row,"name");if !m_len(name) {name=j_string(row,"id");}
        if !m_len(name) {name=m_cat("keepout-",m_int(cg_count(zones)));}
        let b=pc_rect_input(row,mask,name);if cg_error {return 0;}
        let extra=pc_field(row,"clearance",0,0,100000);
        store64(b,load64(b)-extra);store64(b+8,load64(b+8)-extra);
        store64(b+16,load64(b+16)+extra);store64(b+24,load64(b+24)+extra);
        store64(b+56,pc_region_kind(er_text(row,"kind")));cg_push(zones,b);
        row=load64(row+24);
    }
    cg_j_int(board,"keepouts",zones);return !cg_error;
}
