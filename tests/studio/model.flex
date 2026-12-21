import "sample.flex";

global demo_checks=0;
fn verify_studio(ok,message){
    demo_checks=demo_checks+1;
    if !ok{stu_log("FAILED");stu_log(message);syscall(60,1,0,0,0,0,0);}
    return 1;
}
fn demo_equal(a,b){
    let n=label_len(a);return label_len(b)==n && bytes_common_prefix(a,b,n)==n;
}
fn demo_document(s,out){
    let n=32+stu_doc_size(s);store64(out,STU_MAGIC);bytes_copy(out+16,s,16);
    bytes_copy(out+32,stu_doc(s),n-32);
    store64(out+8,stu_checksum(out+16,n-16));return n;
}
fn demo_invalid(s,data,n,checksum){
    let path="build/studio-test/invalid.studio";
    let before=stu_checksum(stu_doc(s),stu_doc_size(s));let t=studio_time(s);
    let version=load64(stu_current(s)+16);
    if checksum{store64(data+8,stu_checksum(data+16,n-16));}
    verify_studio(stu_write_file(path,data,n),"build malformed file");
    verify_studio(!studio_load(s,path),"invalid file accepted");
    verify_studio(stu_checksum(stu_doc(s),stu_doc_size(s))==before && studio_time(s)==t &&
        load64(stu_current(s)+16)==version,"failed reload changed live scene");
    return 1;
}
fn demo_test_files(){
    let s=demo_scene();let fdpath="build/studio-test/sample.studio";
    verify_studio(stu_valid_doc(s) && studio_save(s,fdpath),"save a valid animated project");
    let n=32+stu_doc_size(s);let copy=alloc(n+8);demo_document(s,copy);
    stu_begin(s);stu_remove(s);stu_commit(s);
    verify_studio(stu_modified(s) && studio_count(s)==5,"deletion marks document modified");
    verify_studio(!studio_save(s,"build/studio-test/.") && stu_modified(s),"failed rename keeps dirty state");
    verify_studio(studio_load(s,fdpath) && !stu_modified(s) && !stu_can_undo(s),"reloaded project starts clean");
    verify_studio(studio_count(s)==6 && stu_selected(s)==2 && studio_time(s)==3250,"restore playhead and selection");
    verify_studio(bytes_common_prefix(stu_doc(s),copy+32,n-32)==n-32,"exact document round trip");
    verify_studio(demo_equal(stu_name(s,2),"Copper moon"),"restore track names");
    demo_invalid(s,copy,n-1,0);demo_invalid(s,copy,n+1,0);
    store8(copy,0);demo_invalid(s,copy,n,0);demo_document(s,copy);
    store8(copy+8,0);store8(copy+9,0);demo_invalid(s,copy,n,0);demo_document(s,copy);
    store64(copy+40,513);demo_invalid(s,copy,n,1);demo_document(s,copy);
    store64(copy+32,-1);demo_invalid(s,copy,n,1);demo_document(s,copy);
    store64(copy+16,8001);demo_invalid(s,copy,n,1);demo_document(s,copy);
    store64(copy+32+64+56,0);demo_invalid(s,copy,n,1);demo_document(s,copy);
    bytes_fill(copy+32+64+128,65,32);demo_invalid(s,copy,n,1);demo_document(s,copy);
    let keys=copy+32+STU_KEY_START;
    store64(keys+STU_KEY_BYTES+8,0);demo_invalid(s,copy,n,1);demo_document(s,copy);
    store64(keys+16,1);demo_invalid(s,copy,n,1);demo_document(s,copy);
    store64(keys,999);demo_invalid(s,copy,n,1);demo_document(s,copy);
    store64(copy+32+64+160+56,-1);demo_invalid(s,copy,n,1);
    hud_release(copy,n+8);studio_free(s);return 1;
}
fn demo_test_state(){
    let s=studio_new();verify_studio(s && !studio_count(s) && studio_showcase(s),"new scene");
    verify_studio(!studio_object(s,-1) && !studio_object(s,0),"reject out-of-range object index");
    let cam=studio_camera(s);
    verify_studio(label_abs(load64(cam)-demo_mm(1650))<30 && label_abs(load64(cam+16)-demo_mm(12400))<30 &&
        load64(cam+48)==25700 && load64(cam+32)<0,"camera eye, target and lens");
    stu_begin(s);stu_add(s,1);stu_add(s,2);stu_add(s,3);stu_commit(s);
    let sphere=studio_object(s,0);let box=studio_object(s,1);let lamp=studio_object(s,2);
    verify_studio(load64(sphere)==1 && load64(box)==2 && load64(lamp)==3,"object order and kind ABI");
    verify_studio(load64(box+56)==65536 && load64(box+64)==65536 && load64(box+72)==65536 &&
        load64(lamp+120)==8*4096 && load64(sphere+80)==label_round(104*4096,255),"fixed point ABI");
    stu_begin(s);stu_key_put(s,2);stu_key_put(s,3);stu_key_put(s,0);stu_commit(s);
    let start=load64(box+8);studio_seek(s,4000);stu_begin(s);
    stu_value(s,2,1,start+4*STU_Q);stu_value(s,2,4,3141593);stu_value(s,2,7,3*STU_Q);
    stu_value(s,2,13,4096);stu_value(s,3,15,12*STU_COLOR);stu_value(s,0,7,85700);stu_commit(s);
    verify_studio(stu_nkeys(s)==6,"coalesce repeated edits at identical time");
    studio_seek(s,1000);verify_studio(load64(box+8)==start+STU_Q && load64(box+32)==785398 &&
        load64(box+56)==98304 && load64(box+104)==1408,"interpolate position, rotation, scale and material");
    verify_studio(load64(lamp+120)==9*4096 && load64(studio_camera(s)+48)==40700,"interpolate light and camera");
    studio_seek(s,8000);verify_studio(load64(box+8)==start+4*STU_Q,"hold last key past its range");
    let hash=stu_checksum(stu_doc(s),stu_doc_size(s));studio_seek(s,1234);studio_seek(s,-500);
    verify_studio(!studio_time(s) && hash==stu_checksum(stu_doc(s),stu_doc_size(s)),"pure seek, clamp playhead");
    store64(s+8,1);stu_begin(s);stu_remove(s);stu_commit(s);
    verify_studio(studio_count(s)==2 && stu_valid_doc(s) && stu_animated(s,1) && stu_animated(s,2),"remap owner IDs on deletion");
    stu_begin(s);stu_remove(s);stu_commit(s);
    verify_studio(studio_count(s)==1 && stu_nkeys(s)==4 && load64(studio_object(s,0))==3,"remove owned keys only");
    verify_studio(stu_undo(s) && stu_undo(s) && studio_count(s)==3 && stu_nkeys(s)==6,"undo restores tracks and keys");
    verify_studio(stu_redo(s) && studio_count(s)==2,"redo restores compacted array");
    stu_begin(s);stu_value(s,1,1,5*STU_Q);stu_cancel(s);
    verify_studio(stu_can_redo(s) && load64(studio_object(s,0)+8)==start,"cancel preserves redo branch");
    stu_begin(s);stu_value(s,1,1,6*STU_Q);stu_commit(s);
    verify_studio(!stu_can_redo(s),"new edit replaces redo branch");
    studio_seek(s,7980);stu_play(s);stu_tick(s,70);
    verify_studio(studio_time(s)==50 && stu_playing(s),"loop playback preserves overrun");
    store64(s+24,0);stu_tick(s,8200);
    verify_studio(studio_time(s)==8000 && !stu_playing(s),"nonlooping playback stops at end");
    stu_play(s);verify_studio(!studio_time(s),"restart at clip end");stu_step(s,1);
    verify_studio(studio_time(s)==42 && !stu_playing(s),"single frame step");
    studio_free(s);return 1;
}
fn demo_test_bounds(){
    let s=studio_new();stu_begin(s);stu_add(s,1);stu_commit(s);
    let j=0;while j<78{
        stu_begin(s);stu_value(s,1,1,j+1);stu_commit(s);j=j+1;
    }
    let count=0;while stu_can_undo(s){stu_undo(s);count=count+1;}
    verify_studio(count==64 && load64(studio_object(s,0)+8)==14,"history eviction keeps newest 64 edits");
    count=0;while stu_can_redo(s){stu_redo(s);count=count+1;}
    verify_studio(count==64 && load64(studio_object(s,0)+8)==78,"redo wraps around history");
    stu_begin(s);j=studio_count(s);while j<STU_OBJECTS{stu_add(s,j%3+1);j=j+1;}
    verify_studio(!stu_add(s,1) && studio_count(s)==32,"bounded object list");
    j=0;while j<STU_KEYS{studio_seek(s,j);stu_key_put(s,1);j=j+1;}
    studio_seek(s,1000);let held=load64(studio_object(s,0)+8);
    verify_studio(!stu_value(s,1,1,42) && load64(studio_object(s,0)+8)==held,"full key list rolls back attempted automatic key");
    verify_studio(stu_nkeys(s)==512 && !stu_key_put(s,2) && stu_valid_doc(s),"bounded ordered key list");
    studio_seek(s,444);verify_studio(stu_value(s,1,1,77) && stu_nkeys(s)==512,"update key at capacity");
    stu_commit(s);verify_studio(stu_undo(s) && studio_count(s)==1 && !stu_nkeys(s),"undo maximum document");
    verify_studio(stu_redo(s) && stu_valid_doc(s) && stu_nkeys(s)==512,"restore maximum document");
    studio_free(s);return 1;
}
