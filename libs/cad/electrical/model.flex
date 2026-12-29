// Footprint placement and physical routing rules shared by mechanical consumers.
import "patterns.flex";
global pc_quantized=0;
fn pc_um(value) {let n=cg_number(value);if n%1000 {
    pc_quantized=pc_quantized+1;
    if n<0 {return (n-500)/1000;}
    return (n+500)/1000;
}return n/1000;}
fn pc_xy(value) {if j_kind(value)!=3 || cg_j_count(value)!=2 {cg_fail("PCB positions must be two millimetre numbers");return cg_v(0,0,0);}let p=load64(value+16);let x=pc_um(p);let y=pc_um(load64(p+24));return cg_v(x,y,0);}
fn pc_field(row,key,fallback,low,high) {let n=fallback;if j_get(row,key) {n=pc_um(j_get(row,key));}if n<low || n>high {cg_fail(m_cat("Electrical dimension outside its allowed range: ",key));}return n;}
fn pc_list(row,key,limit) {let a=j_get(row,key);if !a {return j_array();}if j_kind(a)!=3 || cg_j_count(a)>limit {cg_fail(m_cat("Invalid or oversized PCB list: ",key));return j_array();}return a;}
fn pc_text(text) {if m_len(text)>64 || !m_utf8(text) {return 0;}let i=0;while load8(text+i) {if load8(text+i)<32 || load8(text+i)==127 {return 0;}i=i+1;}return 1;}
fn pc_fields(row,names) {
    if j_kind(row)!=4 {cg_fail("Electrical records must be objects");return 0;}let allowed=j_parse(names);let p=load64(row+16);
    while p && !cg_error {let key=load64(p+32);let option=load64(allowed+16);let found=0;while option {if m_eq(j_value(option),key) {found=1;}option=load64(option+24);}if !found {cg_fail(m_cat("Unsupported electrical field: ",key));}p=load64(p+24);}return !cg_error;
}
fn pc_package_footprint(name) {
    if m_eq(name,"AXIAL_P7_62") {return j_parse("{\"pitch\":7620,\"diameter\":2000,\"drill\":800,\"body\":[660,-1250,600,6300,2500,2500]}");}
    if m_eq(name,"LED_D5_P2_54") {return j_parse("{\"pitch\":2540,\"diameter\":2000,\"drill\":800,\"body\":[-1230,-2500,500,5000,5000,8000]}");}
    if m_eq(name,"HEADER_1X02_P2_54") {return j_parse("{\"pitch\":2540,\"diameter\":2000,\"drill\":1000,\"body\":[-1270,-1270,0,5080,2540,8500]}");}
    if m_eq(name,"HEADER_1X03_P2_54") {return j_parse("{\"pitch\":2540,\"diameter\":2000,\"drill\":1000,\"pad_count\":3,\"body\":[-1270,-1270,0,7620,2540,8500]}");}
    if m_eq(name,"HEADER_2X02_P2_54") {return j_parse("{\"pitch\":2540,\"diameter\":2000,\"drill\":1000,\"columns\":2,\"pad_count\":4,\"body\":[-1270,-1270,0,5080,5080,8500]}");}
    if m_eq(name,"SMD_1206_OVAL") {return j_parse("{\"pitch\":3000,\"diameter\":1400,\"pad_length\":1600,\"drill\":0,\"body\":[-100,-800,0,3200,1600,600]}");}
    let named=pc_named_pattern(name,0);if named {return named;}
    cg_fail(m_cat("Provide landPattern for unknown PCB footprint: ",name));return j_object();
}
fn pc_rotate(x,y,angle) {if angle==90 {return cg_v(-y,x,0);}if angle==180 {return cg_v(-x,-y,0);}if angle==270 {return cg_v(y,-x,0);}return cg_v(x,y,0);}
// Flip about the pad-1 local Y axis. Through-hole pad identities and
// layer reach remain the same while the body faces the other board surface.
fn pc_side(placement) {
    let row=j_get(placement,"side");
    if !row || (j_kind(row)==2 && m_eq(j_value(row),"front")) {return 1;}
    if j_kind(row)==2 && m_eq(j_value(row),"back") {return -1;}
    return cg_fail("PCB footprint side must be front or back");
}
fn pc_footprint_offset(x,y,angle,side) {return pc_rotate(x*side,y,angle);}
fn pc_pad_count(footprint) {
    let count=j_integer(footprint,"pad_count");if count {return count;}return 2;
}
fn pc_pad_offset(footprint,index,angle,side) {
    let table=j_integer(footprint,"pad_table");
    if table {
        let pad=cg_at(table,index);
        if !pad {cg_fail("Invalid physical pad index");return cg_v(0,0,0);}
        return pc_footprint_offset(load64(pad),load64(pad+8),angle,side);
    }
    let pitch=j_integer(footprint,"pitch");let columns=j_integer(footprint,"columns");
    if !columns {return pc_footprint_offset(index*pitch,0,angle,side);}
    return pc_footprint_offset((index%columns)*pitch,(index/columns)*pitch,angle,side);
}
fn pc_width_rule(rule) {
    if !j_get(rule,"minimum_width") {return cg_fail("A net rule needs a minimum width");}
    let width=pc_field(rule,"minimum_width",0,10,20000);
    return width;
}
fn pc_clearance_rule(rule) {
    if !j_get(rule,"clearance") {return cg_fail("A net rule needs a copper clearance");}
    return pc_field(rule,"clearance",0,10,10000);
}
fn pc_set_rule(item,rule) {
    if rule {
        if j_get(rule,"minimum_width") {cg_j_int(item,"rule_minimum_width",pc_width_rule(rule));}
        if j_get(rule,"clearance") {cg_j_int(item,"rule_clearance",pc_clearance_rule(rule));}
    }
    return !cg_error;
}

// Guard resource use separately from the geometry of a specific example board.
fn pc_part_limit() {return 8192;}
fn pc_net_limit() {return 8192;}
fn pc_shape_limit() {return 65536;}
fn pc_hole_limit() {return 32768;}
fn pc_zone_limit() {return 256;}
fn pc_pin_limit() {return 4096;}
fn pc_min(a,b) {if a<b {return a;}return b;}
fn pc_max(a,b) {if a>b {return a;}return b;}

fn pc_route_rule_keys() {
    return "[\"minimum_width\",\"maximum_width\",\"clearance\",\"min_length\",\"max_length\",\"min_vias\",\"max_vias\",\"allowed_layers\",\"current_ma\",\"max_current_ma\",\"max_current_density_a_mm2\",\"max_drop_mv\",\"delay_ps_per_mm\",\"max_delay_ps\",\"rise_time_ps\",\"max_flight_permille\",\"target_ohm\",\"tolerance_ohm\",\"min_drill\",\"min_annular_ring\",\"min_via_diameter\",\"max_via_diameter\"]";
}
fn pc_rule_schema(class) {
    let list=pc_route_rule_keys();
    if class {return m_cat("[\"id\",\"name\",",list+1);}
    return m_cat("[\"net\",",list+1);
}
fn pc_copy_route_rules(rule,row) {
    let keys=j_parse(pc_route_rule_keys());let k=load64(keys+16);
    while k {
        let v=j_get(rule,j_value(k));
        if v {j_add(row,j_value(k),j_parse(j_encode(v)));}
        k=load64(k+24);
    }
    return 0;
}
fn pc_net_name(name) {return m_len(name) && pc_text(name);}

fn pc_pin_identity(component,id) {
    if !m_len(id) {return 0;}
    let list=j_get(component,"pins");if j_kind(list)!=3 {return 0;}
    let row=load64(list+16);let alias=0;let count=0;
    while row {
        if m_eq(j_string(row,"id"),id) {return row;}
        if m_eq(j_string(row,"number"),id) || m_eq(j_string(row,"name"),id) {
            alias=row;count=count+1;
        }
        row=load64(row+24);
    }
    if count==1 {return alias;}
    return 0;
}
