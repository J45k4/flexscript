import "../../scripts/lib/build.flex";
import "../../libs/studio/editor.flex";
import "../../examples/orbit/viewport.flex";

fn check_links(path) {
    let s=studio_new();h_assert(s && stu_add(s,1)==1,"initial track");
    let i=0;
    while i<512 {
        studio_seek(s,i*13);store64(stu_pose(s,1)+8,i*17);
        h_assert(stu_key_put(s,1),"insert original key");i=i+1;
    }
    stu_reset_history(s);
    h_assert(studio_save(s,path) && !stu_has_links(s) && stu_doc_size(s)==79072,"full legacy project");
    let hash=stu_checksum(stu_key(s,0),512*144);
    h_assert(!studio_link(s,1,"a.obj",-1) && !studio_attach(s,"/abs.glb",-1) &&
        !studio_attach(s,"a/../b.obj",-1) && !studio_attach(s,"a/./b.obj",-1) &&
        !studio_attach(s,"x//y.glb",0) && !studio_attach(s,"C:\\b.abc",0) &&
        !studio_attach(s,"file.abc",1) && !studio_attach(s,"file.obj",0) && !stu_has_links(s),"bad link");
    h_assert(stu_begin(s) && studio_attach(s,"assets/pose.gltf",0)==2 && stu_commit(s),"upgrade");
    h_assert(stu_doc_size(s)==STU_DOCUMENT && stu_valid_doc(s) && stu_checksum(stu_key(s,0),512*144)==hash,
        "moving the full timeline preserved every key");
    h_assert(stu_undo(s) && !stu_has_links(s) && studio_count(s)==1 &&
        stu_redo(s) && stu_has_links(s) && stu_checksum(stu_key(s,0),512*144)==hash,"upgrade history");
    h_assert(studio_link_clock(s,2,500,-65536) && studio_link_time(s,2,125000)==24576 &&
        studio_link_time(s,2,740000)==0 && !studio_link_clock(s,2,1,-4194305),"reverse");
    h_assert(studio_save(s,path),"linked document");
    let a=studio_new();h_assert(studio_load(a,path) && stu_doc_size(a)==STU_DOCUMENT &&
        stu_checksum(stu_key(a,0),512*144)==hash && h_equal(studio_linked(a,2),"assets/pose.gltf"),"round trip");
    let n=32+stu_doc_size(a);let p=alloc(n);
    store64(p,STU_LINK_MAGIC);bytes_copy(p+16,a,16);bytes_copy(p+32,stu_doc(a),n-32);
    let q=p+32+STU_KEY_START+STU_LINK_BYTES;
    store8(q,47);store64(p+8,stu_checksum(p+16,n-16));
    h_assert(stu_write_file(path,p,n) && !studio_load(a,path) && stu_valid_doc(a) &&
        h_equal(studio_linked(a,2),"assets/pose.gltf"),"reject absolute paths even with a valid checksum");
    store8(q,97);store64(q+288+56,16385);store64(p+8,stu_checksum(p+16,n-16));
    h_assert(stu_write_file(path,p,n) && !studio_load(a,path),"bad optical slot");
    bytes_copy(p+32,stu_doc(a),n-32);store64(p+8,stu_checksum(p+16,n-16));
    h_assert(stu_write_file(path,p,n-1) && !studio_load(a,path),"truncated v2");
    store64(p,STU_MAGIC);h_assert(stu_write_file(path,p,n) && !studio_load(a,path),"wrong document version");
    ax_drop(p,n);studio_free(a);studio_free(s);return 1;
}
fn check_track_cache(path,absolute) {
    let s=studio_new();store64(stu_doc(s)+16,0);
    h_assert(stu_ui_open(0,s,path,1440,864),"test UI");
    h_assert(stu_action(STU_ADD+4) && studio_count(s)==1 && stu_action(STU_REMOVE) && !studio_count(s),
        "add mesh and delete use distinct actions");
    h_assert(!stu_drop_link("/elsewhere/missing.obj") && stu_drop_link(absolute) && studio_count(s)==1,
        "drop inside document");
    h_assert(h_equal(studio_linked(s,1),"assets/water.abc"),"portable filename");
    h_assert(studio_link_material(s,1,1,2940,3960,4096,0,165,0,4020,5460),"glass");
    h_assert(!studio_link_material(s,1,1,0,0,0,0,0,0,0,2000),"invalid optical index");
    h_assert(stu_action(STU_DUPLICATE) && studio_count(s)==2 &&
        h_bytes(studio_linked(s,1),studio_linked(s,2),STU_LINK_BYTES),"copy including material");
    h_assert(stu_action(STU_LINK_RATE) && stu_entry_text("-1.5") && stu_submit() &&
        load64(studio_linked(s,2)+272)== -98304,"speed edit");
    h_assert(stu_action(STU_LINK_OFFSET) && stu_entry_text("0.083") && stu_submit() &&
        load64(studio_linked(s,2)+264)==83 && studio_link_time(s,2,0)==5439,"offset edit");
    h_assert(stu_action(STU_UNDO) && stu_action(STU_UNDO) && studio_link_time(s,2,125000)==8192,"undo clock");
    h_assert(stu_action(STU_DURATION) && stu_entry_text("5.208") && stu_submit() && stu_duration(s)==5208,"fractional duration");
    h_assert(studio_attach(s,"assets/pose.gltf",0)==3 && studio_attach(s,"assets/concave.obj",-1)==4,"mixed sources");
    h_assert(studio_attach(s,"assets/panel.glb",-1)==5,"binary glTF");
    let c=rdna_tracks_create(path);h_assert(c && rdna_tracks_seek(c,s,0) && load64(c+8)==4,"four unique uploads");
    h_assert(rdna_track_asset(c,1)==rdna_track_asset(c,2),"shared pose");
    h_assert(studio_link_material(s,2,1,412,298,871,2650,2130,1800,0,6144),"brass");
    let w=scene_new(8,16,2);let m=load64(w+568);
    let a=rdna_track_bind(c,s,1,w);let b=rdna_track_bind(c,s,2,w);
    h_assert(a && b && a!=b && load64(m+a*96+32)==4020 && load64(m+a*96+40)==5460 &&
        !load64(m+b*96+32) && load64(m+b*96)==sc_rgb(412,298,871),"independent glass and opaque material");
    h_assert(rdna_tracks_seek(c,s,5000) && load64(c+8)==5 && rdna_tracks_seek(c,s,5000) &&
        load64(c+8)==5,"held Alembic and repeated glTF pose");
    h_assert(studio_link_clock(s,2,83,0) && rdna_tracks_seek(c,s,5000) && load64(c+8)==6 &&
        rdna_track_asset(c,1)!=rdna_track_asset(c,2),"independent frozen duplicate");
    stu_reset_history(s);
    h_assert(stu_select(1) && stu_action(STU_REMOVE) && studio_count(s)==4 &&
        h_equal(studio_linked(s,2),"assets/pose.gltf") && rdna_tracks_seek(c,s,5000) &&
        load64(c+8)==6,"compact and pin matching geometry");
    h_assert(stu_action(STU_UNDO) && studio_count(s)==5,"undo deletion");
    let id=stu_add(s,3);h_assert(id==6 && stu_action(STU_LIGHT_TYPE) && studio_light_info(s,6),"directional light");
    h_assert(stu_action(STU_LIGHT_SIZE) && stu_entry_text("0.025") && stu_submit() &&
        load64(studio_light_info(s,6)+264)==1638,"emitter angle");
    h_assert(studio_photons(s,6,0,0,0,16384,100,256,2) && studio_environment(s,1,405,1022,331,100) &&
        stu_valid_doc(s) && studio_save(s,path),"light and project");
    h_assert(studio_attach(s,"assets/alias.abc",0)==7 && !rdna_tracks_seek(c,s,0) && load64(c+16)==7,
        "symlinked file");
    h_assert(studio_link(s,7,"alias/water.abc",0) && !rdna_tracks_seek(c,s,0),"symlinked directory");
    h_assert(studio_unlink(s,7) && rdna_tracks_seek(c,s,0),"recover after broken input");
    stu_ui_close();scene_drop(w);rdna_tracks_drop(c);studio_free(s);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==3 && hsa_open(),"link test paths and HSA");
    STU_MESH_ENABLED=1;STU_LINK_ENABLED=1;STU_OPTICS_ENABLED=1;
    let path=load64(argv+8);
    check_links(path);check_track_cache(path,load64(argv+16));
    hsa_close();h_print(1,"Linked assets, replay clocks, editor history and duplicate GPU poses passed.\n");return 0;
}
