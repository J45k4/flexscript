import "cad/electrical/kicad.flex";
import "cad/electrical/render.flex";
import "cad/studio/pcad-copper-review.flex";

fn stack_source() {
    let source=j_parse("{\"units\":\"mm\",\"nets\":[\"D\"],\"board\":{\"size\":[52,27],\"layers\":4,\"layer_depths\":[0,0.2,1.4,1.6]}}");
    j_add(source,"components",j_parse("[{\"ref\":\"R1\",\"footprint\":\"SMD_1206_OVAL\",\"value\":\"1k\",\"at\":[10,10],\"rotation\":90,\"pins\":{\"1\":\"D\",\"2\":null}},{\"ref\":\"R2\",\"footprint\":\"SMD_1206_OVAL\",\"value\":\"1k\",\"at\":[40,10],\"rotation\":90,\"side\":\"back\",\"pins\":{\"1\":\"D\",\"2\":null}}]"));
    j_add(source,"tracks",j_parse("[{\"net\":\"D\",\"layer\":\"F.Cu\",\"start\":[10,10],\"end\":[15,10]},{\"net\":\"D\",\"layer\":\"In1.Cu\",\"start\":[15,10],\"end\":[22,10]},{\"net\":\"D\",\"layer\":\"In2.Cu\",\"start\":[22,10],\"end\":[35,10]},{\"net\":\"D\",\"layer\":\"B.Cu\",\"start\":[35,10],\"end\":[40,10]}]"));
    j_add(source,"vias",j_parse("[{\"net\":\"D\",\"at\":[15,10],\"layers\":[\"F.Cu\",\"In1.Cu\"]},{\"net\":\"D\",\"at\":[22,10],\"layers\":[\"In1.Cu\",\"In2.Cu\"]},{\"net\":\"D\",\"at\":[35,10],\"layers\":[\"In2.Cu\",\"B.Cu\"]}]"));
    return source;
}
fn stack_layers() {
    let s=stack_source();let snapshot=j_encode(s);
    let r=pcb_check(s);m_assert(m_eq(j_string(r,"status"),"checks_passed"),j_encode(r));
    let b=pc_compile(s);let top=pc_first(j_get(b,"holes"));let mid=load64(top+24);let last=load64(mid+24);
    m_assert(j_integer(top,"layers")==5 && j_integer(mid,"layers")==12 && j_integer(last,"layers")==10
        && j_integer(mid,"span_um")==1200 && j_integer(top,"span_um")==200,"Layer order and dielectric depths");
    m_assert(pcb_render_rgb(s,512,256,"In2.Cu") && m_eq(j_encode(s),snapshot),"Inner-layer preview is read only");
    let through=pc_first(j_get(s,"vias"));let center=load64(through+24);
    cg_j_set(center,"layers",j_parse("[\"F.Cu\",\"In1.Cu\"]"));
    r=pcb_check(s);m_assert(j_integer(r,"connections_needed")==1,j_encode(r));
    cg_j_set(center,"layers",j_parse("[\"In2.Cu\",\"In1.Cu\"]"));
    m_assert(j_get(pcb_check(s),"error"),"Reversed vias rejected");
    cg_j_set(center,"layers",j_parse("[\"F.Cu\",\"In2.Cu\"]"));cg_j_text(center,"type","micro");
    m_assert(j_get(pcb_check(s),"error"),"Microvia must span adjacent layers");
    s=stack_source();cg_j_text(pc_first(j_get(s,"tracks")),"layer","In3.Cu");
    m_assert(j_get(pcb_check(s),"error"),"Inactive layer rejected");
    s=stack_source();cg_j_int(j_get(s,"board"),"layers",3);
    m_assert(j_get(pcb_check(s),"error"),"Odd stack rejected");
    s=stack_source();cg_j_set(j_get(s,"board"),"layer_depths",j_parse("[0,1.4,0.2,1.6]"));
    m_assert(j_get(pcb_check(s),"error"),"Out of order depth rejected");
}
fn stack_xy(x,y) {let at=j_array();j_add(at,0,j_number(x));j_add(at,0,j_number(y));return at;}
fn stack_scale() {
    let s=j_parse("{\"units\":\"mm\",\"nets\":[],\"components\":[],\"board\":{\"size\":[260,100],\"layers\":6},\"tracks\":[],\"vias\":[]}");
    let i=0;
    while i<40 {
        let n=m_cat("NET",m_int(i));j_add(j_get(s,"nets"),0,j_text(n));
        let x=5+i*6;let j=0;
        while j<2 {
            let part=j_parse("{\"value\":\"connector\",\"footprint\":\"HEADER_1X02_P2_54\",\"pins\":{\"2\":null}}");
            cg_j_text(part,"ref",m_cat("J",m_int(i*2+j)));cg_j_text(j_get(part,"pins"),"1",n);
            j_add(part,"at",stack_xy(x,10+75*j));j_add(j_get(s,"components"),0,part);
            j=j+1;
        }
        let t=j_object();cg_j_text(t,"layer","In4.Cu");cg_j_text(t,"net",n);
        j_add(t,"start",stack_xy(x,10));j_add(t,"end",stack_xy(x,46));j_add(j_get(s,"tracks"),0,t);
        let back=j_object();cg_j_text(back,"layer","In2.Cu");cg_j_text(back,"net",n);
        j_add(back,"start",stack_xy(x,46));j_add(back,"end",stack_xy(x,85));j_add(j_get(s,"tracks"),0,back);
        let via=j_object();cg_j_text(via,"net",n);j_add(via,"at",stack_xy(x,46));j_add(j_get(s,"vias"),0,via);
        i=i+1;
    }
    let report=pcb_check(s);
    m_assert(m_eq(j_string(report,"status"),"checks_passed"),j_encode(report));
    let links=pcb_copper_links(s);
    m_assert(j_integer(links,"count")==280 && cg_j_count(j_get(links,"links"))==160,j_encode(links));
    let spacing=pc_copper_spacing(pc_compile(s));
    m_assert(m_eq(j_string(spacing,"encoding"),"index_lists") && cg_j_count(j_get(spacing,"copper"))==280,"No wrapped 64-bit spacing pairs");
    let last=load64(j_get(s,"tracks")+40);cg_j_set(last,"end",stack_xy(239,80));
    m_assert(j_integer(pcb_check(s),"connections_needed")==1,"An open past index 63 must be seen");
}
fn stack_zone() {
    let source=j_parse("{\"units\":\"mm\",\"nets\":[\"GND\"],\"components\":[],\"board\":{\"size\":[264,20],\"layers\":4},\"zones\":[{\"id\":\"plane\",\"net\":\"GND\",\"layer\":\"In1.Cu\",\"outline\":[[0,0],[264,0],[264,20],[0,20]]}]}");
    let i=0;
    while i<42 {
        let p=j_parse("{\"value\":\"GND\",\"footprint\":\"HEADER_1X02_P2_54\",\"pins\":{\"1\":\"GND\",\"2\":\"GND\"}}");
        cg_j_text(p,"ref",m_cat("P",m_int(i)));j_add(p,"at",stack_xy(5+i*6,10));
        j_add(j_get(source,"components"),0,p);i=i+1;
    }
    let report=pcb_check(source);let zone=pc_first(j_get(report,"zones"));
    let contacts=j_get(pc_first(j_get(zone,"islands")),"contacts");
    m_assert(m_eq(j_string(report,"status"),"checks_passed") && cg_j_count(contacts)==84 && j_value(load64(contacts+40))==83,j_encode(report));
    let plane=pc_first(j_get(source,"zones"));
    j_add(plane,"thermal",j_parse("{\"gap\":0.5,\"spoke_width\":0.5}"));
    report=pcb_check(source);zone=pc_first(j_get(report,"zones"));
    m_assert(cg_j_count(j_get(zone,"thermals"))==84,"Thermal indices span all pads");
}
fn stack_deep() {
    let source=stack_source();
    cg_j_set(source,"board",j_parse("{\"size\":[52,27],\"layers\":32}"));
    let track=load64(load64(pc_first(j_get(source,"tracks"))+24)+24);
    let mid=load64(pc_first(j_get(source,"vias"))+24);let last=load64(mid+24);
    cg_j_text(track,"layer","In30.Cu");
    cg_j_set(mid,"layers",j_parse("[\"In1.Cu\",\"In30.Cu\"]"));
    cg_j_set(last,"layers",j_parse("[\"In30.Cu\",\"B.Cu\"]"));
    return source;
}
fn stack_high_bit() {
    let source=stack_deep();let board=pc_compile(source);m_assert(!cg_error,cg_error);
    let mid=load64(pc_first(j_get(board,"holes"))+24);
    m_assert(j_integer(mid,"layers")==4294967292 && j_integer(load64(mid+24),"layers")==2147483650,
        "Last inner layer and copper span retain bit 31");
    let report=pcb_check(source);m_assert(m_eq(j_string(report,"status"),"checks_passed"),j_encode(report));
    let fab=j_parse("{\"forbidden_layers\":[\"In30.Cu\"]}");j_add(j_get(source,"board"),"rules",fab);
    report=pcb_check(source);let item=pc_first(j_get(report,"issues"));let blocked=0;
    while item {
        if m_eq(j_string(item,"kind"),"forbidden_layer") {blocked=blocked+1;}
        item=load64(item+24);
    }
    m_assert(blocked==3,"A forbidden inner layer blocks its trace and both via endpoints");
    cg_j_int(j_get(source,"board"),"layers",34);
    m_assert(j_get(pcb_check(source),"error"),"Unsupported layer count must fail before shifting");
}
fn main(argc,argv) {
    stack_layers();stack_scale();stack_zone();stack_high_bit();
    if argc==2 {
        let source=stack_source();if m_eq(load64(argv+8),"deep") {source=stack_deep();}
        let export=pcb_kicad(source);m_assert(!j_get(export,"error"),j_encode(export));m_print(1,j_string(export,"text"));
    }
    return 0;
}
