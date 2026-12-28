// In-memory FDM slice previews. Profile lengths use micrometres.
import "project-data.flex";
import "spatial-batches.flex";
import "author.flex";
import "slicer/plan.flex";
import "slicer/surfaces.flex";
import "slicer/support.flex";
import "slicer/paths.flex";

fn sl_role_name(role) {
    if role==0 {return "outer";}if role==1 {return "inner";}
    if role==2 {return "infill";}if role==3 {return "skin";}
    if role==4 {return "support";}return "supportInterface";
}
fn sl_role_color(role) {
    if role==0 {return 0x60e6c1;}if role==1 {return 0x5cb6fa;}
    if role==2 {return 0xf6b863;}if role==3 {return 0xba9af5;}
    if role==4 {return 0xf674ae;}return 0xffc4df;
}

fn sl_report(job,layer,index) {
    let src=load64(job+32);let settings=load64(job+40);
    let out=j_object();let warnings=j_array();let errors=j_array();
    cg_j_text(out,"mode","simulation");cg_j_text(out,"name",load64(src+40));
    if m_len(load64(src+56)) {cg_j_text(out,"designMaterial",load64(src+56));}
    cg_j_int(out,"bodies",load64(src+32));cg_j_int(out,"triangles",load64(src+24));
    cg_j_text(out,"printer",j_string(settings,"name"));cg_j_text(out,"orientation",cad_slice_axis_name(j_integer(settings,"axis")));
    j_add(out,"sizeMm",cad_mm_vector(load64(job),load64(job+8),load64(job+16)));
    j_add(out,"buildVolumeMm",cad_mm_vector(j_integer(settings,"bedX")*1000,j_integer(settings,"bedY")*1000,j_integer(settings,"bedZ")*1000));
    j_add(out,"nozzleMm",cg_json_number(j_integer(settings,"nozzle")*1000));
    j_add(out,"layerHeightMm",cg_json_number(j_integer(settings,"layer")*1000));
    j_add(out,"lineWidthMm",cg_json_number(j_integer(settings,"width")*1000));
    cg_j_int(out,"walls",j_integer(settings,"walls"));cg_j_int(out,"infillPercent",j_integer(settings,"infill"));
    cg_j_int(out,"layerCount",load64(job+48));
    j_add(out,"fits",j_new(5,load64(job+80)));j_add(out,"layerHeightValid",j_new(5,load64(job+88)));
    j_add(out,"bedContactMm2",cg_json_number(load64(job+56)));
    j_add(out,"overhangProjectionMm2",cg_json_number(load64(job+64)));
    j_add(out,"support",sl_support_report(job));
    let plan=load64(job+112);
    if plan && load64(plan+40) {j_add(warnings,0,j_text("Bed-only supports cannot reach every overhang"));}
    if plan && load64(job+72) && !load64(plan+16) {j_add(warnings,0,j_text("No support paths fit below the flagged faces"));}
    if load64(job+72) {cg_j_int(out,"firstOverhangLayer",load64(job+72));}
    if !load64(job+80) {j_add(errors,0,j_text("Model exceeds build volume in this orientation"));}
    if !load64(job+88) {j_add(errors,0,j_text("Layer height outside machine limits"));}
    if !load64(job+56) {j_add(warnings,0,j_text("No flat face on the bed"));}
    if load64(job+64)>0 {j_add(warnings,0,j_text("Check overhangs and bridges for support"));}
    if load64(src+48) {j_add(warnings,0,j_text("Assembly in place. Select a part for printing"));}
    let current=j_object();cg_j_int(current,"number",index);
    j_add(current,"zMm",cg_json_number(sl_layer_z(job,index)));
    j_add(current,"sampleMm",cg_json_number(cad_slice_layer_mid(job,index)));
    j_add(current,"areaMm2",cg_json_number(load64(layer+8)/2));
    cg_j_int(current,"contours",load64(layer+16));cg_j_int(current,"holes",load64(layer+24));
    cg_j_int(current,"segments",cg_count(load64(layer)));
    let lengths=j_object();let k=0;
    let roles=4;if j_integer(settings,"supports") {roles=6;}
    while k<roles {j_add(lengths,sl_role_name(k),cg_json_number(load64(layer+32+k*8)*1000));k=k+1;}
    j_add(current,"pathLengthMm",lengths);j_add(out,"layer",current);
    if !cg_count(load64(layer)) {j_add(warnings,0,j_text("No paths on the selected layer"));}
    j_add(out,"errors",errors);j_add(out,"warnings",warnings);
    return out;
}

fn cad_slice_svg(job,layer,index) {
    let out=m_buffer();let paths=load64(layer);
    let dx=(load64(job)+999)/1000;let dy=(load64(job+8)+999)/1000;
    let pad=sl_max(1000,sl_max(dx,dy)/24);
    m_text(out,"<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"");
    m_text(out,cg_int(-pad));m_text(out," ");m_text(out,cg_int(-pad));m_text(out," ");
    m_text(out,m_int(dx+2*pad));m_text(out," ");m_text(out,m_int(dy+2*pad));
    m_text(out,"\"><title>");m_escape(out,load64(load64(job+32)+40),0);
    m_text(out," · Layer ");m_text(out,m_int(index));m_text(out,"</title>\n");
    m_text(out,"<rect x=\"");m_text(out,cg_int(-pad));m_text(out,"\" y=\"");m_text(out,cg_int(-pad));
    m_text(out,"\" width=\"100%\" height=\"100%\" fill=\"#122027\"/>\n");
    m_text(out,"<g stroke-width=\"");m_text(out,m_int(j_integer(load64(job+40),"width")));
    m_text(out,"\" stroke-linecap=\"round\">\n");
    let i=0;
    while i<cg_count(paths) {
        let p=cg_at(paths,i);let role=load64(p+32);
        m_text(out,"<path class=\"");m_text(out,sl_role_name(role));m_text(out,"\" stroke=\"#");
        let s=20;while s>=0 {m_append(out,"0123456789abcdef"+((sl_role_color(role)>>s)&15),1);s=s-4;}
        m_text(out,"\" d=\"M");m_text(out,cg_int(load64(p)));m_text(out," ");m_text(out,cg_int(dy-load64(p+8)));
        m_text(out," L");m_text(out,cg_int(load64(p+16)));m_text(out," ");m_text(out,cg_int(dy-load64(p+24)));
        m_text(out,"\"/>\n");i=i+1;
    }
    m_text(out,"</g></svg>\n");
    return m_data(out);
}

// Geometry and layer planning are pure document operations. The caller
// decides whether to persist the SVG or send the report to a view.
fn cad_slice_preview(project,wanted,settings,index,svg_ptr) {
    if svg_ptr {store64(svg_ptr,0);}
    cg_begin();
    if !project || !settings {return cg_fail("Slice preview requires a project and a profile");}
    if !wanted {wanted="";}
    let evaluated=sl_evaluate(project,wanted);if !evaluated {return 0;}
    let src=sl_source(evaluated);if !src {return 0;}
    let job=cad_slice_plan(src,settings);if !job {return 0;}
    if !index {index=(load64(job+48)+1)/2;}
    if index<1 || index>load64(job+48) {return cg_fail("Layer outside the model");}
    cg_begin();
    let layer=sl_layer(job,index);if !layer {return 0;}
    let report=sl_report(job,layer,index);
    let status="clear";let blocked=sl_blocked(job);
    if j_integer(settings,"allLayers") && !blocked {
        if !sl_scan_step(job,0) {return 0;}
        let summary=sl_summary(job);j_add(report,"build",summary);
        if j_integer(summary,"emptyLayers") {
            j_add(j_get(report,"warnings"),0,j_text("Some layers have no simulated paths"));
        }
    }
    if svg_ptr {
        let svg=cad_slice_svg(job,layer,index);if !svg {return 0;}
        store64(svg_ptr,svg);
    }
    if pc_first(j_get(report,"warnings")) {status="review";}
    if blocked {status="blocked";}
    cg_j_text(report,"status",status);j_add(report,"ok",j_new(5,!blocked));
    return report;
}
