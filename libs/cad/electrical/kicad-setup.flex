// Setup and graphics shared by the standalone board exporter.
// Standalone files draw reference exemptions. The optional KiCad project
// also includes named rule areas and their companion exclusion rules.
fn pc_ksetup(b,board) {
    let source=j_get(j_integer(board,"source_record"),"board");let fab=j_get(board,"fab");
    let row=er_first(j_get(source,"stackup"));let i=0;
    m_text(b," (setup");
    if row {
        m_text(b," (stackup\n");
        while row && !cg_error {
            m_text(b,"  (layer ");
            if i%2 {
                let type=j_string(row,"type");if !m_len(type) {type="core";}
                m_text(b,pc_quoted(m_cat("dielectric ",m_int(1+i/2))));
                m_text(b," (type ");m_text(b,pc_quoted(type));m_text(b,")");
                if j_get(row,"material") {m_text(b," (material ");m_text(b,pc_quoted(j_string(row,"material")));m_text(b,")");}
                if j_get(row,"epsilonR") {
                    let er=cg_number(j_get(row,"epsilonR"));
                    if er<1000000 || er>50000000 {return cg_fail("Invalid stackup relative permittivity");}
                    m_text(b," (epsilon_r ");m_text(b,j_encode(cg_json_number(er)));m_text(b,")");
                }
            }else {
                m_text(b,pc_quoted(pc_layer_name(j_integer(board,"layer_count"),i/2)));
                m_text(b," (type \"copper\")");
            }
            m_text(b," (thickness ");m_text(b,j_encode(cg_json_number(cg_number(j_get(row,"thickness")))));m_text(b,"))\n");
            i=i+1;row=load64(row+24);
        }
        m_text(b," )");
    }
    m_text(b," (pad_to_mask_clearance ");if j_integer(fab,"mask_expansion") {m_text(b,pc_number(j_integer(fab,"mask_expansion")));}else {m_text(b,"0");}m_text(b,")");
    if j_integer(fab,"min_mask_web") {
        m_text(b," (solder_mask_min_width ");m_text(b,pc_number(j_integer(fab,"min_mask_web")));m_text(b,")");
    }
    if !j_integer(fab,"tent_vias") {m_text(b," (tenting (front no) (back no))");}
    m_text(b,")\n");return !cg_error;
}
fn pc_ktexts(b,board) {
    let text=er_list(j_get(j_integer(board,"source_record"),"board"),"texts");
    while text && !cg_error {
        let at=pc_xy(j_get(text,"at"));let side=pc_silk_side(er_text(text,"layer"));
        let size=pc_field(text,"size",1200,50,100000);
        let width=pc_field(text,"thickness",pc_max(100,size*16/100),1,10000);
        let angle=er_integer(text,"rotation",0,270);let mirrored=pc_setting(text,"mirrored",side==2);
        let align=j_string(text,"align");let layer="F.SilkS";if side==2 {layer="B.SilkS";}
        if m_eq(align,"center") {align="";}
        if !pc_text(j_string(text,"text")) || angle%90 || (m_len(align) && !m_eq(align,"left") && !m_eq(align,"right")) {
            return cg_fail("Invalid silkscreen text or alignment");
        }
        m_text(b," (gr_text ");m_text(b,pc_quoted(j_string(text,"text")));m_text(b," (at ");
        pc_kxy(b,load64(at),load64(at+8));m_text(b," ");m_text(b,m_int(angle));m_text(b,") (layer ");
        m_text(b,pc_quoted(layer));m_text(b,") (effects (font (size ");
        m_text(b,pc_number(size));m_text(b," ");m_text(b,pc_number(size));m_text(b,") (thickness ");
        m_text(b,pc_number(width));m_text(b,"))");
        if mirrored || m_len(align) {
            m_text(b," (justify");
            if m_len(align) {m_text(b," ");m_text(b,align);}
            if mirrored {m_text(b," mirror");}
            m_text(b,")");
        }
        m_text(b,"))\n");text=load64(text+24);
    }
    return !cg_error;
}
fn pc_kblocked(b,key,flag) {
    m_text(b," (");m_text(b,key);
    if flag {m_text(b," not_allowed)");}else {m_text(b," allowed)");}
    return 0;
}
fn pc_kdraw_only(box) {return m_len(j_string(load64(box+48),"excludeRef")) && (load64(box+56)&9);}
fn pc_kdrawings(board) {
    let regions=j_integer(board,"keepouts");let i=0;let names=j_array();
    while i<cg_count(regions) {
        let box=cg_at(regions,i);
        if pc_kdraw_only(box) {j_add(names,0,j_text(load64(box+40)));}
        i=i+1;
    }
    return names;
}
fn pc_karea(i,j) {return m_cat("Flexscript-keepout-",m_cat(m_int(i+1),m_cat("-L",m_int(j+1))));}
fn pc_kkeepouts(b,board,project) {
    let regions=j_integer(board,"keepouts");let layers=j_integer(board,"layer_count");let i=0;
    while i<cg_count(regions) && !cg_error {
        let box=cg_at(regions,i);let mask=load64(box+32);let flags=load64(box+56);
        let x=load64(box);let y=load64(box+8);let r=load64(box+16);let t=load64(box+24);
        if pc_kdraw_only(box) {
            m_text(b," (gr_rect (start ");pc_kxy(b,x,y);m_text(b,") (end ");pc_kxy(b,r,t);
            m_text(b,") (stroke (width 0.1) (type dash)) (fill none) (layer \"Dwgs.User\"))\n");
            flags=flags&22;
        }
        let j=0;
        let special=project && pc_kdraw_only(box);
        while (flags || special) && j<layers {
            if mask&pc_layer_bit(layers,j) {
                m_text(b," (zone (net 0) (net_name \"\") (layer ");m_text(b,pc_quoted(pc_layer_name(layers,j)));
                let id=load64(box+40);if special {id=pc_karea(i,j);}
                m_text(b,") (name ");m_text(b,pc_quoted(id));m_text(b,") (hatch edge 0.5) (keepout");
                pc_kblocked(b,"tracks",flags&2);pc_kblocked(b,"vias",flags&4);pc_kblocked(b,"pads",flags&8);
                pc_kblocked(b,"copperpour",flags&16);pc_kblocked(b,"footprints",flags&1);
                m_text(b,") (polygon (pts (xy ");pc_kxy(b,x,y);m_text(b,") (xy ");pc_kxy(b,r,y);
                m_text(b,") (xy ");pc_kxy(b,r,t);m_text(b,") (xy ");pc_kxy(b,x,t);m_text(b,"))))\n");
            }
            j=j+1;
        }
        i=i+1;
    }
    return !cg_error;
}
