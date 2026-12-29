// A code-defined four-layer supply adapter. The example ratings and
// fabrication limits are design inputs for the exercise.
import "cad/electrical/kicad.flex";
import "cad/electrical/review.flex";
import "cad/pcad-read.flex";

fn adapter_pin(id,number,role) {
    let pin=j_object();cg_j_text(pin,"id",id);cg_j_text(pin,"number",number);cg_j_text(pin,"role",role);
    return pin;
}
fn adapter_component(e,ref,driver,voltage) {
    let c=j_object();cg_j_text(c,"id",ref);cg_j_text(c,"reference",ref);
    cg_j_text(c,"value","Adapter");cg_j_text(c,"footprint","HEADER_1X02_P2_54");
    let supply=adapter_pin("supply","1","power_in");
    if driver {
        cg_j_text(supply,"role","power_out");cg_j_int(supply,"voltage_mv",voltage);
        cg_j_int(supply,"max_current_ma",500);
    }else {
        cg_j_int(supply,"min_mv",3000);cg_j_int(supply,"max_mv",3600);cg_j_int(supply,"current_ma",300);
    }
    let pins=j_array();j_add(pins,0,supply);j_add(pins,0,adapter_pin("return","2","passive"));
    j_add(c,"pins",pins);j_add(j_get(e,"components"),0,c);return c;
}
fn adapter_net(e,id,name) {
    let net=j_object();cg_j_text(net,"id",id);cg_j_text(net,"name",name);
    let ends=j_array();let component=er_first(j_get(e,"components"));
    while component {
        let end=j_object();cg_j_text(end,"component_id",j_string(component,"id"));cg_j_text(end,"pin_id",id);
        j_add(ends,0,end);component=load64(component+24);
    }
    j_add(net,"endpoints",ends);j_add(j_get(e,"nets"),0,net);
    return net;
}
fn adapter_schematic(voltage) {
    let e=j_object();j_add(e,"components",j_array());j_add(e,"nets",j_array());cg_j_int(e,"power_budget_mw",1200);
    adapter_component(e,"J1",1,voltage);adapter_component(e,"J2",0,voltage);
    let supply=adapter_net(e,"supply","+3V3");cg_j_text(supply,"class_id","rail");
    adapter_net(e,"return","GND");
    let classes=j_array();let rail=j_object();cg_j_text(rail,"id","rail");cg_j_text(rail,"name","Supply");
    j_add(rail,"minimum_width",pc_mm(400));j_add(rail,"clearance",pc_mm(250));
    cg_j_int(rail,"max_current_density_a_mm2",25);cg_j_int(rail,"max_drop_mv",20);
    j_add(classes,0,rail);j_add(e,"net_classes",classes);return e;
}
fn adapter_xy(x,y) {
    let pair=j_array();j_add(pair,0,j_number(x));j_add(pair,0,j_number(y));return pair;
}
fn adapter_place(parts,ref,x) {
    let p=j_object();cg_j_text(p,"ref",ref);cg_j_text(p,"value","Adapter");
    cg_j_text(p,"footprint","HEADER_1X02_P2_54");cg_j_int(p,"rotation",90);j_add(p,"at",adapter_xy(x,10));
    let pins=j_object();cg_j_text(pins,"1","+3V3");cg_j_text(pins,"2","GND");j_add(p,"pins",pins);
    j_add(parts,0,p);return p;
}
fn adapter_design(distance_mm,width_um,millivolts) {
    let s=j_object();cg_j_text(s,"units","mm");j_add(s,"electrical",adapter_schematic(millivolts));
    let right=10+distance_mm;let w=right+10;
    let board=j_object();j_add(board,"size",adapter_xy(w,24));cg_j_int(board,"layers",4);
    let fab=j_object();cg_j_int(fab,"copper_um",35);cg_j_int(fab,"resistivity_nohm_m",17);
    j_add(fab,"min_edge_clearance",pc_mm(500));j_add(fab,"remove_islands",j_new(5,1));
    j_add(board,"rules",fab);j_add(s,"board",board);
    let nets=j_array();j_add(nets,0,j_text("+3V3"));j_add(nets,0,j_text("GND"));j_add(s,"nets",nets);
    let parts=j_array();adapter_place(parts,"J1",10);adapter_place(parts,"J2",right);j_add(s,"components",parts);
    let tracks=j_array();let trace=j_object();cg_j_text(trace,"net","+3V3");cg_j_text(trace,"layer","F.Cu");
    j_add(trace,"start",adapter_xy(10,10));j_add(trace,"end",adapter_xy(right,10));j_add(trace,"width",pc_mm(width_um));
    j_add(tracks,0,trace);j_add(s,"tracks",tracks);
    let zones=j_array();let plane=j_object();cg_j_text(plane,"id","return");cg_j_text(plane,"net","GND");
    cg_j_text(plane,"layer","In1.Cu");let ring=j_array();
    j_add(ring,0,adapter_xy(0,0));j_add(ring,0,adapter_xy(w,0));j_add(ring,0,adapter_xy(w,24));j_add(ring,0,adapter_xy(0,24));
    j_add(plane,"outline",ring);j_add(zones,0,plane);j_add(s,"zones",zones);
    return s;
}
// Optional input for comparing existing designs with the generated example.
// Read bytes with their actual length so binary PCAD never passes through a
// null-terminated text reader. The library itself performs no file I/O.
fn adapter_input(path) {
    cg_begin();
    let fd=syscall(2,path,0x80000,0,0,0,0);
    if fd<0 {return cg_fail("Cannot open review input");}
    let buffer=m_buffer();let chunk=m_take(8192);let n=1;
    while !cg_error && (n>0 || n==-4) {
        n=syscall(0,fd,chunk,8192,0,0,0);
        if n>0 {cad_io_bw_append(buffer,chunk,n);}
    }
    syscall(3,fd,0,0,0,0,0);
    if cg_error || n<0 {return cg_fail("Cannot read review input");}
    let text=m_data(buffer);let size=load64(buffer+8);
    if size>=4 && cad_io_u32(text)==cad_io_u32("PCAD") {return cad_pcad_decode(text,size);}
    if m_len(text)!=size || !m_utf8(text) {return cg_fail("Expected JSON text or a binary PCAD document");}
    let input=j_parse(text);
    if j_kind(input)!=4 {return cg_fail("Expected a design object");}
    return input;
}
fn adapter_review(path) {
    let source=adapter_input(path);
    if cg_error {return pc_error();}
    if j_get(source,"board") {return pcb_check(source);}
    let e=j_get(source,"electrical");
    if !e {e=source;source=j_object();j_add(source,"electrical",e);}
    if j_get(e,"boards") || j_get(e,"pcb") {return pcad_electrical_check(source);}
    return electrical_erc(e);
}
fn adapter_result(report) {
    m_print(1,j_encode(report));m_print(1,"\n");
    if j_get(report,"error") {return 2;}
    let status=j_string(report,"status");
    if m_eq(status,"checks_passed") || m_eq(status,"passed") {return 0;}
    return 1;
}
fn main(argc,argv) {
    let mode="check";if argc>1 {mode=load64(argv+8);}
    if argc==3 && m_eq(mode,"review") {return adapter_result(adapter_review(load64(argv+16)));}
    let width=400;let supply=3300;
    if m_eq(mode,"fault") {width=180;supply=5000;}
    let s=adapter_design(30,width,supply);
    if m_eq(mode,"check") || m_eq(mode,"fault") {
        return adapter_result(pcb_check(s));
    }
    let files=pcb_kicad_project(s);m_assert(!j_get(files,"error"),j_string(files,"error"));
    if m_eq(mode,"pcb") {m_print(1,j_string(files,"text"));return 0;}
    if m_eq(mode,"pro") {m_print(1,j_string(files,"project_text"));return 0;}
    if m_eq(mode,"dru") {m_print(1,j_string(files,"rules_text"));return 0;}
    m_print(2,"Use check, fault, review PATH, pcb, pro or dru\n");return 2;
}
