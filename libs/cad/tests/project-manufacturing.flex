// A complete, file-free manufacturing pass. A second occurrence tests the
// distinction between a project part and its instances in the assembly.
import "cad/inspection.flex";
import "cad/pcad.flex";
import "cad/slicer.flex";

fn manufacturing_pair() {
    let doc=cad_project_new("Plate");
    let a=cg_v(0,0,0);let b=cg_v(20000000,12000000,0);
    m_assert(cad_project_add_primitive(doc,"native-sketch-1","rectangle",a,b),cg_error);
    doc=cad_project_add_extrusion(doc,"native-sketch-1",1,4000000,"newBody");m_assert(doc,cg_error);
    doc=cad_project_add_item(doc,"assembly");m_assert(doc,cg_error);
    doc=cad_project_insert_instance(doc,"native-part-1");m_assert(doc,cg_error);
    doc=cad_project_insert_instance(doc,"native-part-1");m_assert(doc,cg_error);
    return doc;
}

fn manufacturing_checks(doc) {
    let mesh=cad_project_mesh(doc);m_assert(mesh && !j_get(mesh,"error"),"Mesh both plates");
    m_assert(!cad_inspect_project(doc,mesh,1,1) && cg_error,"Reject one-point sweep");
    m_assert(!cad_measure_project_mesh(doc,j_object()) && cg_error,"Reject empty meshes");
    let info=cad_inspect_project(doc,mesh,0,0);m_assert(info,cg_error);
    m_assert(cg_j_count(j_get(info,"objects"))==2 && !j_integer(j_get(info,"mrc"),"errorCount"),"Two separate plates");
    let measured=cad_measure_project_mesh(doc,mesh);m_assert(measured,cg_error);
    m_assert(j_integer(measured,"objectCount")==2 && !j_integer(measured,"overlapCount"),"No overlapping pairs");
    let bodies=cad_project_export_stls(doc,mesh);m_assert(cg_count(bodies)==2,"One STL per occurrence");
    m_assert(load64(cg_at(bodies,0)+8)==84+50*12,"Twelve facets per box");
    let spec=j_parse("{\"version\":1,\"assembly\":\"Assembly 1\",\"rules\":[{\"id\":\"pair\",\"type\":\"present\",\"instances\":[\"Plate 1\",\"Plate 2\"]}]}");
    m_assert(j_integer(cad_validate_requirements(spec),"ruleCount")==1,"Validate requirements");
    m_assert(j_integer(cad_check_requirements(doc,spec),"passedCount")==1,"Both instances are required");
    let rule=pc_first(j_get(spec,"rules"));
    j_add(j_get(rule,"instances"),0,j_text("Missing plate"));
    m_assert(j_integer(cad_check_requirements(doc,spec),"failedCount")==1,"Detect a missing occurrence");
    cg_j_text(rule,"type","unknown");
    m_assert(!j_value(j_get(cad_validate_requirements(spec),"ok")),"Reject unknown rules");
    let hit=j_parse(j_encode(doc));
    let pair=j_get(j_get(cad_project_item(hit),"data"),"instances");
    let second=load64(pc_first(pair)+24);
    cg_j_set(j_get(second,"transform"),"translation",pc_pose_json(5000000,0,0));
    let collision=cad_project_mesh(hit);
    m_assert(j_integer(cad_measure_project_mesh(hit,collision),"overlapCount")==1,"Detect overlapping plates");
    m_assert(j_integer(j_get(cad_inspect_project(hit,collision,0,0),"mrc"),"collisionCount")==1,"MRC detects the same contact");
    return 0;
}

fn manufacturing_slice(doc) {
    let svg=m_take(8);let settings=cad_slice_profile(1);
    cg_j_int(settings,"allLayers",1);
    let slice=cad_slice_preview(doc,"Plate",settings,0,svg);m_assert(slice,cg_error);
    let layer=j_get(slice,"layer");let build=j_get(slice,"build");
    m_assert(j_integer(build,"layers")==20 && !j_integer(build,"emptyLayers") &&
        j_integer(build,"segments")>j_integer(layer,"segments"),"Accumulate every printable layer");
    cg_j_int(settings,"allLayers",0);
    m_assert(j_integer(slice,"bodies")==1 && j_integer(slice,"layerCount")==20 && j_integer(layer,"number")==10,"Slice one part at its middle layer");
    m_assert(j_integer(layer,"contours")==1 && j_integer(layer,"segments")>0 && load64(svg),"Closed layer with paths and SVG");
    m_assert(!cad_slice_preview(doc,"missing",settings,1,svg) && cg_error && !load64(svg),"Do not return stale SVG for an invalid part");
    m_assert(!cad_slice_preview(doc,"Plate",settings,21,svg) && cg_error,"Reject an unavailable layer");
    cg_j_int(settings,"axis",4);
    slice=cad_slice_preview(doc,"native-part-1",settings,1,0);m_assert(slice,cg_error);
    m_assert(j_integer(slice,"layerCount")==100 && m_eq(j_string(slice,"orientation"),"x"),"Select by id and rotate");
    cg_j_int(settings,"bedX",1000);
    slice=cad_slice_preview(doc,"Plate",settings,1,0);
    m_assert(slice && !j_value(j_get(slice,"ok")) && m_eq(j_string(slice,"status"),"blocked"),"Report a machine limit");
    cg_j_int(settings,"layer",0);
    m_assert(!cad_slice_preview(doc,"Plate",settings,1,0) && cg_error,"Reject a zero layer height");
    return 0;
}

fn main() {
    let doc=manufacturing_pair();let before=j_encode(doc);
    manufacturing_checks(doc);manufacturing_slice(doc);
    m_assert(!cad_project_pcad(j_array()) && cg_error,"Reject a malformed exchange document");
    let file=cad_project_pcad(doc);m_assert(file,cg_error);
    let data=load64(file);let directory=load64(data+16);
    m_assert(m_eq(m_slice(data,4),"PCAD") && load64(file+8)==directory+64,"Two PCAD chunks");
    m_assert(m_eq(m_slice(data+directory,4),"META") && m_eq(m_slice(data+directory+32,4),"IR01"),"Metadata and IR directory");
    m_assert(load64(data+24)==cad_io_crc32(data+32,directory-32),"PCAD body checksum");
    let text=cad_project_ir(doc);m_assert(text,cg_error);
    m_assert(m_eq(m_slice(load64(text),10),"pcad-ir 1 "),"Text IR header");
    m_assert(m_eq(j_encode(doc),before),"Preserve project, pose and selection across all operations");
    return 0;
}
