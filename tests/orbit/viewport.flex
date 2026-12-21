import "../../scripts/lib/build.flex";
import "../../libs/studio/editor.flex";
import "../../examples/orbit/viewport.flex";

fn viewport_draw(s,count,mode,active) {
    stu_draw();
    h_assert(stu_preview_ok && load64(s+104)==count,"unexpected preview count");
    h_assert(rdna_mode(load64(stu_context+8))==mode,"incorrect device mode");
    h_assert(stu_refining()==active,"incorrect event-loop wakeup");
    return 1;
}
fn viewport_optics() {
    let s=studio_new();let cam=stu_pose(s,0);
    stu_default_camera(cam,0);store64(cam+32,0);store64(cam+40,0);
    store64(cam+48,5*65536);
    h_assert(stu_apply(s,0) && stu_key_put(s,0),"pinhole key");
    studio_seek(s,1000);store64(cam+64,90000);store64(cam+72,3*65536);
    store64(cam+80,2*65536);store64(cam+88,180000);
    h_assert(stu_apply(s,0) && stu_valid_doc(s),"physical lens key");
    studio_seek(s,500);
    h_assert(studio_focus(s)==4*65536 && studio_fstop(s)==4*65536 &&
        studio_shutter(s)==90000 && studio_roll(s)==785398,"iris and auto-focus interpolation");
    h_assert(stu_bounded(0,8,-93000)==-93000 && stu_bounded(0,11,460000)==360000 &&
        !stu_bounded(0,10,14000),"optical control limits");
    let path="build/orbit/viewport.studio";
    h_assert(studio_save(s,path),"save optics");
    let copy=studio_new();
    h_assert(studio_load(copy,path) && h_bytes(stu_pose(copy,0),cam,128),"camera file roundtrip");
    studio_free(copy);studio_free(s);return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    STU_TRACE_ENABLED=1;STU_TRACE_SAMPLES=3;STU_OPTICS_ENABLED=1;viewport_optics();
    h_assert(hsa_open(),"HSA");
    let c=orb_project("build/orbit/",0,16,1);let s=studio_new();
    store64(c+240,"build/orbit/viewport");store64(c+248,2);
    h_assert(rdna_quality(load64(c+8),3,2,1,4096),"preview settings");
    store64(stu_doc(s)+16,0);stu_default_camera(stu_pose(s,0),0);
    h_assert(stu_apply(s,0) && stu_add(s,1)==1,"one sphere");
    stu_reset_history(s);
    h_assert(stu_ui_open(c,s,"build/orbit/viewport.studio",1024,720),"small layout");
    stu_half=1;viewport_draw(s,0,RDNA_PREVIEW,0);
    h_assert(stu_find(STU_TRACE) && stu_find(STU_RENDER) && stu_selection_visible,"compact controls and picking");
    h_assert(stu_find(STU_FOCUS_PICK) && stu_key_down(7,0,0) &&
        studio_focus(s)==load64(stu_pose(s,0)+48) && studio_fstop(s)==183501,"focus selection");
    h_assert(stu_action(STU_UNDO) && !studio_focus(s) && !studio_fstop(s),"undo focus");
    h_assert(stu_select(0),"camera inspector");viewport_draw(s,0,RDNA_PREVIEW,0);
    h_assert(stu_find(STU_FIELD+8) && stu_find(STU_FIELD+11),"roll and shutter controls");
    let pose=stu_pose(s,0);store64(pose+64,90000);stu_compute_basis(pose);
    h_assert(load64(stu_basis+8)>960000,"rolled manipulator axes");
    store64(pose+64,0);stu_select(1);
    h_assert(stu_key_down(19,0,0),"P");
    viewport_draw(s,1,RDNA_FILM,1);viewport_draw(s,2,RDNA_FILM,1);viewport_draw(s,3,RDNA_FILM,0);
    let hash=stu_checksum(stu_preview,stu_pw*stu_ph*4);
    h_assert(stu_select(0),"change selection");
    viewport_draw(s,3,RDNA_FILM,0);
    h_assert(stu_checksum(stu_preview,stu_pw*stu_ph*4)==hash,"selection restarted or changed preview");
    let x=stu_vx+30;let y=stu_vy+20;
    h_assert(stu_press(x,y,3,1,0) && stu_motion(x+130,y+30,0),"orbit drag");
    viewport_draw(s,0,RDNA_PREVIEW,0);
    h_assert(stu_release_button(x+130,y+30,3,0),"release camera");
    viewport_draw(s,1,RDNA_FILM,1);
    h_assert(stu_action(STU_UNDO),"undo camera");
    viewport_draw(s,1,RDNA_FILM,1);viewport_draw(s,2,RDNA_FILM,1);viewport_draw(s,3,RDNA_FILM,0);
    h_assert(stu_checksum(stu_preview,stu_pw*stu_ph*4)==hash,"undo did not restore the rendered camera");
    h_assert(stu_action(STU_PLAY),"play");viewport_draw(s,0,RDNA_PREVIEW,0);
    h_assert(stu_action(STU_PLAY),"pause");viewport_draw(s,1,RDNA_FILM,1);
    h_assert(stu_key_down(69,0,0),"start F12 render");viewport_draw(s,1,RDNA_FILM,1);
    h_assert(load64(s+120)==2 && load64(c+2176) && stu_key_down(41,0,0),"cancel with Esc");
    viewport_draw(s,1,RDNA_FILM,1);h_assert(!load64(c+2176) && !stu_exit,"cancel released buffer");
    h_assert(stu_action(STU_TRACE) && stu_action(STU_RENDER),"start still from raster");
    viewport_draw(s,1,RDNA_FILM,1);viewport_draw(s,2,RDNA_FILM,1);viewport_draw(s,3,RDNA_FILM,1);
    h_assert(load64(s+184)==1 && !load64(s+120) && !load64(c+2176),"snapshot complete");
    viewport_draw(s,0,RDNA_PREVIEW,0);
    h_assert(!stu_modified(s),"viewport settings changed document");
    stu_ui_close();studio_free(s);orb_project_close(c);hsa_close();
    h_print(2,"Progressive editor controls, playback, undo and clean still passed\n");return 0;
}
