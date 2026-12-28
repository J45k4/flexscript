// Resolve per-occurrence and part appearance in mesh order. The table
// stores [hex colour, material index, source instance] for each part.
import "project.flex";

fn cad_find_doc_item(items,id) {
    if !items || !id || !m_len(id) {return 0;}
    let item=pc_first(items);
    while item {
        if m_eq(j_string(item,"id"),id) {return item;}
        if m_eq(j_string(item,"kind"),"folder") {
            let found=cad_find_doc_item(j_get(item,"items"),id);
            if found {return found;}
        }
        item=load64(item+24);
    }
    return 0;
}

fn cad_mat_key(idx) {
    if idx==1 {return "aluminum";}
    if idx==2 {return "steel";}
    if idx==3 {return "brass";}
    if idx==4 {return "copper";}
    if idx==5 {return "abs";}
    if idx==6 {return "pla";}
    if idx==7 {return "rubber";}
    if idx==8 {return "wood";}
    if idx==9 {return "acrylic";}
    return "default";
}

fn cad_mat_id_from_name(name) {
    if !name || !m_len(name) {return 0;}
    if m_eq(name,"aluminum") || m_eq(name,"Aluminum") || m_eq(name,"aluminium") {return 1;}
    if m_eq(name,"steel") || m_eq(name,"Steel") {return 2;}
    if m_eq(name,"brass") || m_eq(name,"Brass") {return 3;}
    if m_eq(name,"copper") || m_eq(name,"Copper") {return 4;}
    if m_eq(name,"abs") || m_eq(name,"ABS") || m_eq(name,"ABS Plastic") {return 5;}
    if m_eq(name,"pla") || m_eq(name,"PLA") || m_eq(name,"PLA Matte") {return 6;}
    if m_eq(name,"rubber") || m_eq(name,"Rubber") {return 7;}
    if m_eq(name,"wood") || m_eq(name,"Wood") {return 8;}
    if m_eq(name,"acrylic") || m_eq(name,"Acrylic") || m_eq(name,"glass") || m_eq(name,"Glass") {return 9;}
    return 0;
}

// One scratch record per visible part, in mesh order. The hover cache, GPU
// upload and object queries must agree about overrides on an occurrence.
// [0] color text, [8] material ID, [16] occurrence in the native assembly.
fn cad_part_style(project,part,occurrence,out) {
    let source=0;let inst=0;
    if project {
        if cad_project_is_studio(project) {
            let id=j_string(part,"id");
            source=pc_find(j_get(project,"parts"),id);
            if !source {
                let body=pc_find(j_get(j_get(project,"assembly"),"instances"),id);
                if body {source=pc_find(j_get(project,"parts"),j_string(body,"part"));}
            }
        }else {
            let item=cad_project_item(project);
            if m_eq(j_string(item,"type"),"assembly") {
                let id=j_string(part,"id");
                // Hidden or filtered bodies can break the normal instance order.
                inst=occurrence;
                if !inst || !m_eq(j_string(inst,"id"),id) {
                    inst=pc_find(j_get(j_get(item,"data"),"instances"),id);
                }
                if inst {source=cad_find_doc_item(j_get(project,"items"),j_string(inst,"partId"));}
            }else {source=item;}
        }
    }
    let hex=j_string(inst,"color");
    if !cg_color(hex) {hex=j_string(source,"color");}
    if !cg_color(hex) {hex=j_string(part,"color");}
    if !cg_color(hex) {hex="#66ad94";}
    let mat=j_string(inst,"material");
    if !m_len(mat) {mat=j_string(source,"material");}
    store64(out,hex);store64(out+8,cad_mat_id_from_name(mat));store64(out+16,inst);
    return out;
}

fn cad_project_styles(project,parts) {
    let part=pc_first(parts);if !part {return 0;}
    let styles=m_take(cg_j_count(parts)*24);let row=styles;
    let item=cad_project_item(project);
    let next=pc_first(j_get(j_get(item,"data"),"instances"));
    while part {
        cad_part_style(project,part,next,row);
        next=load64(row+16);if next {next=load64(next+24);}
        row=row+24;part=load64(part+24);
    }
    return styles;
}
