// Native and Wasm fixtures for open character surfaces and closed CAD parts.
import "cad";
import "cad/author.flex";
import "cad/pcad-read.flex";

fn form_quad(reversed) {
    let v=cg_array();let f=cg_array();
    cg_push(v,cad_point_um(0,0,0));cg_push(v,cad_point_um(8000,0,0));
    cg_push(v,cad_point_um(8000,8000,0));cg_push(v,cad_point_um(0,8000,0));
    cg_push_face(f,cg_v(0,1,2));
    if reversed {cg_push_face(f,cg_v(0,3,2));}else {cg_push_face(f,cg_v(0,2,3));}
    return cad_cage_indexed(v,f);
}
fn test_cage_topology() {
    cad_begin();
    let base=form_quad(0);let q=cad_cage_subdivide(base,1);m_assert(q,cg_error);
    m_assert(cad_cage_vertices(q)==9 && cad_cage_triangles(q)==8,"Shared edges split once");
    let a=cad_cage_point(q,0);
    m_assert(load64(a)==1000000 && load64(a+8)==1000000,"Loop boundary rule");
    let center=cad_cage_point(q,6);
    m_assert(load64(center)==4000000 && load64(center+8)==4000000,"Shared diagonal");
    m_assert(!load64(cad_cage_point(base,0)),"Base preserved");
    m_assert(!cad_cage_solid(q) && cg_error,"Open cloth cannot become a printable solid");
    cad_begin();m_assert(!cad_cage_subdivide(form_quad(1),1) && cg_error,"Reject reversed winding");
    cad_begin();m_assert(!cad_cage_subdivide(base,10) && cg_error,"Enforce the selected mesh budget");
    cad_begin();cg_work_limit=8;
    m_assert(!cad_cage_subdivide(base,1) && cg_error,"Interrupted topology build fails cleanly");
    cad_begin();m_assert(!cad_subdivide(0,0) && cg_error,"Missing base");
    cad_begin();let original=cad_box(5,5,5);
    m_assert(!cg_tool_modify("subdivide",original,j_parse("{}")) && cg_error,"Missing level is not a no-op");
    cad_begin();
    let smooth=cad_subdivide(cad_box(20,30,40),2);
    m_assert(smooth && cg_count(smooth)==192,cg_error);
    m_assert(cg_stl(cad_mesh(smooth,"test","Loop","#334455")),"Closed solid STL");
    return 0;
}
fn test_cage_brush_and_keys() {
    cad_begin();
    let base=form_quad(0);let center=cad_cage_point(base,0);
    let delta=cad_point_um(0,0,2000);
    let edit=cad_grab(base,center,16000,delta);
    m_assert(load64(cad_cage_point(edit,0)+16)==2000000,"Brush centre");
    m_assert(load64(cad_cage_point(edit,1)+16)==1000000,"Cubic falloff at half radius");
    let pressed=cad_inflate(base,center,5000,-1500);
    m_assert(load64(cad_cage_point(pressed,0)+16)== -1500000,"Negative inflation follows normal");
    m_assert(!load64(cad_cage_point(pressed,1)+16),"Outside stroke");
    let smoothed=cad_smooth(pressed,cad_cage_point(pressed,0),2000,500);
    m_assert(load64(cad_cage_point(smoothed,0)+16)== -750000,"Smooth uses unchanged neighbours");
    let first=cad_shape_key(base,edit);let second=cad_shape_key(base,pressed);
    let mixed=cad_shape_apply(cad_shape_apply(base,first,500),second,1000);
    m_assert(load64(cad_cage_point(mixed,0)+16)== -500000,"Relative keys combine additively");
    let restored=cad_shape_apply(mixed,second,-1000);
    m_assert(load64(cad_cage_point(restored,0)+16)==1000000 && !load64(center+16),"Invert without mutating neutral pose");
    m_assert(!cad_shape_apply(form_quad(1),first,10) && cg_error,"Reject same-size, different connectivity");
    cad_begin();m_assert(!cad_grab(base,center,0,delta) && cg_error,"Invalid brush");
    cad_begin();m_assert(!cad_shape_apply(base,first,1001) && cg_error,"Out-of-range key");
    return 0;
}
fn test_cage_uv_paint() {
    cad_begin();
    let base=cad_uv_planar(form_quad(0),0,1);let copy=cad_uv_copy(base);
    m_assert(cad_uv_set(copy,1,0,500000,0),cg_error);
    let split=cad_cage_subdivide(copy,1);m_assert(split,cg_error);
    m_assert(!load64(cad_uv_corner(base,1,0)),"UV copy is independent");
    m_assert(load64(cad_uv_corner(split,0,2))==500000 && load64(cad_uv_corner(split,4,1))==750000,
        "An edge has a single geometric midpoint and separate UV midpoints");
    let texture=cad_texture(17,17,0);
    m_assert(cad_paint_face(texture,base,0,0,500000,2,0xaa2200ff,1000),cg_error);
    m_assert(cad_texel(texture,8,8)==0xaa2200ff && cad_texel(texture,9,8)==0xaa220080,"Straight-alpha radial falloff");
    m_assert(cad_paint_uv(texture,500000,500000,1,0x0000ff80,1000),cg_error);
    m_assert(cad_texel(texture,8,8)==0x551180ff,"Correct source-over on opaque red");
    m_assert(cad_paint_stroke(texture,0,0,1000000,0,1,0x44ccffff,500),cg_error);
    let i=0;
    while i<17 {m_assert(cad_texel(texture,i,0)==0x44ccff80,"Paint each stroke pixel once");i=i+1;}
    m_assert(!cad_texel(texture,8,1) && !cad_texel(texture,8,16),"No bleed or wrapping");
    let box=cad_uv_box(cad_cage(cad_box(16,16,16)));m_assert(box,cg_error);
    let mask=0;i=0;
    while i<12 {
        let uv=cad_uv_hit(box,i,333333,333333);
        mask=mask|(1<<(load64(uv)*3/1000000+3*(load64(uv+8)*2/1000000)));i=i+1;
    }
    m_assert(mask==63,"Box UVs use six disjoint tiles");
    m_assert(!cad_uv_hit(box,0,600000,600000) && cg_error,"No extrapolation across seams");
    cad_begin();m_assert(!cad_texture(-1,1,0) && cg_error,"Reject negative image width");
    return 0;
}
fn test_cage_bones() {
    cad_begin();
    let base=form_quad(0);let weights=cad_skin_weights(base);
    let s=cine_skeleton(2);let seq=cine_sequence(6,2,0);
    m_assert(cine_bind(s,-1,-1,0,0,0,0,0,0)==0 && cine_bind(s,0,0,0,0,0,0,0,0)==1,"Rig");
    m_assert(cad_skin_weight(weights,0,0,300) && cad_skin_weight(weights,0,1,700),"Bind joint pair");
    m_assert(cad_skin_weight(weights,0,1,300) && cad_skin_weight(weights,1,1,900),"Update, no duplicate");
    let neutral=cad_skin(base,weights,s);
    m_assert(load64(cad_cage_point(neutral,1))==8000000,"No rounding drift on identity");
    m_assert(cine_pose_key(seq,0,0,0,0,0,0,0,0) && cine_pose_key(seq,0,100,0,8192,0,0,0,0),"Animation");
    m_assert(cine_skeleton_us(s,seq,100000),"Evaluate bones");
    let posed=cad_skin(base,weights,s);m_assert(posed,cg_error);
    m_assert(load64(cad_cage_point(posed,0)+8)==62500000,"Two bone blend");
    m_assert(load64(cad_cage_point(posed,1)+8)==125000000 && load64(cad_cage_point(posed,2)+8)==8000000,
        "One joint follows and unassigned stays still");
    cad_skin_weight(weights,1,1,0);posed=cad_skin(base,weights,s);
    m_assert(!load64(cad_cage_point(posed,1)+8),"Removed influence");
    cad_skin_weight(weights,1,2,1);m_assert(!cad_skin(base,weights,s) && cg_error,"Missing bone");
    cine_skeleton_free(s);cine_sequence_free(seq);
    cad_begin();cad_skin_weight(weights,0,2,10);cad_skin_weight(weights,0,3,10);
    m_assert(!cad_skin_weight(weights,0,4,10) && cg_error,"At most four joints");
    return 0;
}
fn test_cage_stack() {
    cad_begin();let base=form_quad(0);
    let rows=j_parse("[{\"kind\":\"taper\",\"axis\":1,\"start\":1000,\"end\":500},{\"kind\":\"shape-key\",\"weight\":500,\"steps\":[{\"kind\":\"grab\",\"center\":[0,0,0],\"delta\":[0,0,2],\"radius\":4}]},{\"kind\":\"subdivide\",\"levels\":2,\"suppressed\":true}]");
    let out=cad_modifiers(base,rows);m_assert(out,cg_error);
    m_assert(load64(cad_cage_point(out,2))==6000000 && load64(cad_cage_point(out,0)+16)==1000000,"Stack order and mask");
    let replay=cad_modifiers(base,j_parse(j_encode(rows)));m_assert(replay,cg_error);
    m_assert(cad_cage_triangles(replay)==2 && load64(cad_cage_point(replay,0)+16)==1000000,"Replay");
    let rotated=cad_cage_twist(base,1,90000);
    m_assert(load64(cad_cage_point(rotated,2))==4000000 && load64(cad_cage_point(rotated,2)+16)== -4000000,"Axis twist");
    m_assert(!cad_modifiers(base,j_parse("[{\"kind\":\"subdivide\",\"levels\":1.5}]")) && cg_error,"Reject fractional levels");
    cad_begin();m_assert(!cad_modifiers(base,j_parse("[{\"kind\":\"unknown\"}]")) && cg_error,"Unknown operation");
    return 0;
}
fn test_cage_project() {
    let doc=cad_project_new("Rounded plate");
    m_assert(cad_project_add_primitive(doc,"native-sketch-1","rectangle",cg_v(0,0,0),cad_point_um(30000,20000,0)),cg_error);
    doc=cad_project_add_extrusion(doc,"native-sketch-1",1,10000000,"newBody");m_assert(doc,cg_error);
    let original=j_encode(doc);
    let op=j_parse("{\"kind\":\"surface-stack\",\"steps\":[{\"kind\":\"subdivide\",\"levels\":2},{\"kind\":\"inflate\",\"center\":[15,10,10],\"radius\":10,\"depth\":0.55}]}");
    let next=cad_project_add_solid_tool(doc,op);m_assert(next,cg_error);
    let file=cad_project_pcad(next);m_assert(file,cg_error);
    let reopened=cad_pcad_decode(load64(file),load64(file+8));m_assert(reopened,cg_error);
    let mesh=cad_project_mesh(reopened);m_assert(mesh && !cg_error,cg_error);
    m_assert(j_integer(mesh,"triangles")==192 && cg_stl(mesh),"Editable modifiers survive PCAD and STL");
    m_assert(m_eq(j_encode(doc),original),"No change to the original project");
    return 0;
}
fn main() {
    test_cage_topology();test_cage_brush_and_keys();test_cage_uv_paint();
    test_cage_bones();test_cage_stack();test_cage_project();
    m_print(1,"CAD character tests passed\n");return 0;
}
