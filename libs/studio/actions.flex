import "controls.flex";

fn stu_request_close(){
    stu_dirty=1;store64(stu_s+16,0);
    if stu_modified(stu_s){stu_modal=2;}else{stu_exit=1;}return 1;
}
fn stu_reload(){
    if !studio_load(stu_s,stu_path){return 0;}
    stu_reveal();stu_preview_ok=0;return 1;
}
fn stu_duplicate(){
    let id=stu_selected(stu_s);if !id{return 0;}
    let p=stu_pose(stu_s,id);let next=stu_add(stu_s,load64(p));if !next{return 0;}
    let copy=stu_pose(stu_s,next);bytes_copy(copy,p,128);
    if stu_has_links(stu_s){bytes_copy(stu_link_row(stu_s,next),stu_link_row(stu_s,id),STU_LINK_BYTES);}
    store64(copy+8,stu_bounded(next,1,load64(p+8)+STU_Q/2));stu_apply(stu_s,next);
    stu_note(stu_s,"Pose duplicated");return 1;
}
fn stu_start_entry(a){
    let id=stu_selected(stu_s);let text=0;
    if a==STU_NAME{if !id{return 0;}text=stu_name(stu_s,id);}
    else if a==STU_DURATION{text=stu_length_text(stu_s);}
    else if a==STU_LINK_RATE || a==STU_LINK_OFFSET{
        let link=studio_linked(stu_s,id);if !link || load64(link+256)<0{return 0;}
        if a==STU_LINK_RATE{text=hud_fixed(load64(link+272),65536,4);}
        else{text=hud_fixed(load64(link+264),1000,3);}
    }else if a==STU_LIGHT_SIZE && STU_LINK_ENABLED && load64(stu_selected_pose())==3{
        let info=studio_light_info(stu_s,id);text="0";
        if info{text=hud_fixed(load64(info+264),65536,5);}
    }
    else if a>STU_FIELD && a<STU_FIELD+16{
        let field=a-STU_FIELD;text=stu_display(id,field,load64(stu_selected_pose()+field*8));
    }else{return 0;}
    label_copy_text(stu_input,text,64);stu_edit=a;stu_replace=1;
    store64(stu_s+16,0);stu_dirty=1;return 1;
}
fn stu_entry_text(text){
    if !stu_edit || !text{return 0;}
    let i=0;let n=label_len(stu_input);
    while load8(text+i){
        let c=load8(text+i);
        if stu_edit!=STU_NAME && c==44{c=46;}
        let allowed=(c>=48 && c<=57) || c==45 || c==46;
        if stu_edit==STU_NAME{allowed=c>=32 && c<=126;}
        if allowed{
            if stu_replace{stu_replace=0;n=0;}
            if n<31{store8(stu_input+n,c);n=n+1;store8(stu_input+n,0);}
        }
        i=i+1;
    }
    stu_dirty=1;return 1;
}
// Parse up to six decimal places, rejecting malformed or overflowing values.
fn stu_parse(text){
    let i=0;let sign=1;if load8(text)==45{sign=-1;i=1;}
    let whole=0;let digits=0;
    while load8(text+i)>=48 && load8(text+i)<=57{
        whole=whole*10+load8(text+i)-48;if whole>9999{return 0x8000000000000000;}
        i=i+1;digits=digits+1;
    }
    let fraction=0;let place=100000;
    if load8(text+i)==46{
        i=i+1;
        while load8(text+i)>=48 && load8(text+i)<=57 && place{
            fraction=fraction+(load8(text+i)-48)*place;place=place/10;i=i+1;digits=digits+1;
        }
    }
    if !digits || load8(text+i){return 0x8000000000000000;}
    return sign*(whole*1000000+fraction);
}
fn stu_submit(){
    if !stu_edit{return 1;}stu_dirty=1;
    if stu_replace{stu_edit=0;return 1;}
    let id=stu_selected(stu_s);let a=stu_edit;let field=a-STU_FIELD;
    if a==STU_NAME{
        let copy=stu_origin;bytes_fill(copy,0,32);label_copy_text(copy,stu_input,32);
        if !stu_name_valid(copy){return stu_note(stu_s,"Enter an object name");}
        stu_begin(stu_s);bytes_copy(stu_name(stu_s,id),copy,32);
    }else{
        let value=stu_parse(stu_input);
        if value==0x8000000000000000{return stu_note(stu_s,"Enter a decimal number");}
        if a==STU_DURATION{
            if value%1000 || value<1000000 || value>600000000{return stu_note(stu_s,"Use 1 to 600 seconds");}
            if !STU_LINK_ENABLED && value%1000000{return stu_note(stu_s,"Use whole seconds");}
            let length=value/1000;let i=0;
            while i<stu_nkeys(stu_s){
                if load64(stu_key(stu_s,i)+8)>length{return stu_note(stu_s,"Move later keys first");}i=i+1;
            }
            stu_begin(stu_s);if length%1000{stu_enable_links(stu_s);}
            store64(stu_doc(stu_s)+24,length);studio_seek(stu_s,studio_time(stu_s));
        }else if a==STU_LINK_RATE || a==STU_LINK_OFFSET{
            let link=studio_linked(stu_s,id);if !link{return 0;}
            let offset=load64(link+264);let rate=load64(link+272);
            if a==STU_LINK_RATE{rate=label_round(value*65536,1000000);}
            else{offset=label_round(value,1000);}
            if !stu_clock_ok(offset,rate){return stu_note(stu_s,"Clock outside allowed range");}
            stu_begin(stu_s);studio_link_clock(stu_s,id,offset,rate);
        }else if a==STU_LIGHT_SIZE{
            let info=studio_light_info(stu_s,id);let type=1;
            if info{type=load64(info+256);}
            let radius=label_round(value*65536,1000000);
            if !stu_light_ok(type,radius){return stu_note(stu_s,"Radius outside allowed range");}
            stu_begin(stu_s);studio_light(stu_s,id,type,radius);
        }else{
            let n=label_round(value*stu_field_scale(id,field),1000000*stu_field_factor(id,field));
            if n!=stu_bounded(id,field,n){return stu_note(stu_s,"Value outside allowed range");}
            stu_begin(stu_s);stu_value(stu_s,id,field,n);
        }
    }
    if stu_commit(stu_s){stu_note(stu_s,"Value updated");}
    stu_edit=0;return 1;
}
fn stu_change(a){
    let id=stu_selected(stu_s);let p=stu_pose(stu_s,id);
    if a>STU_ADD && a<=STU_ADD+3+STU_MESH_ENABLED{return stu_add(stu_s,a-STU_ADD);}
    if a==STU_REMOVE{return stu_remove(stu_s);}
    if a==STU_DUPLICATE{return stu_duplicate();}
    if a==STU_LIGHT_TYPE && STU_LINK_ENABLED && load64(p)==3{
        let info=studio_light_info(stu_s,id);let type=2;let radius=330;
        if info && load64(info+256)==2{type=1;radius=0;}
        return studio_light(stu_s,id,type,radius);
    }
    if a==STU_FOCUS_PICK && STU_OPTICS_ENABLED{return stu_focus_selected();}
    if a==STU_WORLD{
        store64(stu_doc(stu_s)+16,!studio_showcase(stu_s));
        stu_note(stu_s,"Background changed");return 1;
    }
    if a==STU_PUT{
        if stu_key_put(stu_s,id){stu_note(stu_s,"Key set");return 1;}return 0;
    }
    if a==STU_ERASE{
        if stu_key_remove(stu_s,id){stu_note(stu_s,"Key removed");return 1;}return 0;
    }
    if a==STU_FRAME || a==STU_RESET_VIEW{
        stu_note(stu_s,"Camera adjusted");
        if a==STU_FRAME{return stu_frame_selected();}return stu_camera_home();
    }
    if a>=STU_LENS && a<STU_LENS+5{
        stu_note(stu_s,"Lens changed");return stu_value(stu_s,0,7,stu_lens(a-STU_LENS));
    }
    if a>=STU_PALETTE && a<STU_PALETTE+8 && id{
        let rgb=stu_palette(a-STU_PALETTE);if stu_as_rgb(p)==rgb{return 0;}
        stu_rgb(p,rgb);stu_note(stu_s,"Color changed");return stu_apply(stu_s,id);
    }
    if a>=STU_RESET && a<=STU_RESET+2 && (id || a==STU_RESET){
        let i=0;let n=0;if a==STU_RESET+2{n=STU_Q;}
        while i<3{store64(p+8+(a-STU_RESET)*24+i*8,n);i=i+1;}
        stu_note(stu_s,"Transform reset");return stu_apply(stu_s,id);
    }
    return 0;
}
fn stu_action(a){
    if !a || stu_drag{return 0;}stu_dirty=1;
    if stu_modal{
        if a==STU_CANCEL{stu_modal=0;return 1;}
        if a==STU_DISCARD{
            let dialog=stu_modal;stu_modal=0;
            if dialog==3{return stu_reload();}
            if dialog==2{stu_exit=1;}return 1;
        }
        if a==STU_SAVE_EXIT && stu_modal==2{
            stu_modal=0;if studio_save(stu_s,stu_path){stu_exit=1;return 1;}return 0;
        }
        return 0;
    }
    if !stu_submit(){return 0;}
    if a==STU_SAVE{return studio_save(stu_s,stu_path);}
    if a==STU_RELOAD{
        store64(stu_s+16,0);
        if stu_modified(stu_s){stu_modal=3;return 1;}return stu_reload();
    }
    if a==STU_HELP{store64(stu_s+16,0);stu_modal=1;return 1;}
    if a==STU_UNDO || a==STU_REDO{
        let ok=0;if a==STU_UNDO{ok=stu_undo(stu_s);}else{ok=stu_redo(stu_s);}
        stu_reveal();return ok;
    }
    if a==STU_NAME || a==STU_DURATION || (a>=STU_LINK_RATE && a<=STU_LIGHT_SIZE) ||
        (a>STU_FIELD && a<STU_FIELD+16){return stu_start_entry(a);}
    if a==STU_CAMERA{return stu_select(0);}
    if a>=STU_ROW && a<=STU_ROW+STU_OBJECTS{return stu_select(a-STU_ROW);}
    if a>=STU_TOOL && a<STU_TOOL+4{stu_tool=a-STU_TOOL;return 1;}
    if a==STU_QUALITY{stu_half=!stu_half;return 1;}
    if a==STU_TRACE && STU_TRACE_ENABLED{
        store64(stu_s+88,!load64(stu_s+88));return 1;
    }
    if a==STU_RENDER && STU_TRACE_ENABLED{
        if load64(stu_s+120){
            store64(stu_s+120,0);stu_note(stu_s,"Render cancelled");return 1;
        }
        store64(stu_s+16,0);store64(stu_s+120,1);store64(stu_s+184,0);
        stu_note(stu_s,"Rendering still");return 1;
    }
    if a==STU_PLAY{return stu_play(stu_s);}
    if a==STU_LOOP{store64(stu_s+24,!load64(stu_s+24));return 1;}
    if a==STU_PREV{return stu_step(stu_s,-1);}
    if a==STU_NEXT{return stu_step(stu_s,1);}
    if a==STU_FIRST || a==STU_LAST{
        store64(stu_s+16,0);let t=0;if a==STU_LAST{t=stu_duration(stu_s);}
        return studio_seek(stu_s,t);
    }
    if a==STU_PREV_KEY{return stu_jump(stu_s,-1);}
    if a==STU_NEXT_KEY{return stu_jump(stu_s,1);}
    stu_begin(stu_s);let result=stu_change(a);stu_commit(stu_s);stu_reveal();return result;
}

// SDL supplies absolute filenames on Linux. Only a file under the
// document's directory is portable. Resolve the parent of the document
// itself, so a not-yet-saved scene also supports drag and drop.
fn stu_drop_link(file) {
    if !file || !load8(file) || !STU_LINK_ENABLED || stu_modal || stu_drag || !stu_submit() {return 0;}
    stu_dirty=1;let relative=file;
    if load8(file)==47 {
        let n=label_len(stu_path);if n>=4095 {return 0;}
        let tmp=alloc(8256);if tmp<=0 {return 0;}
        while n && load8(stu_path+n-1)!=47 {n=n-1;}
        if n {bytes_copy(tmp,stu_path,n);}else {store8(tmp,46);}
        let fd=syscall(2,tmp,0x90000,0,0,0,0);let size=0;
        if fd>=0 {
            let ref=tmp+8192;let prefix=label_copy_text(ref,"/proc/self/fd/",48);
            label_dec(ref+prefix,fd,1);size=syscall(89,ref,tmp+4096,4095,0,0,0);
            syscall(3,fd,0,0,0,0,0);
        }
        let ok=size>0 && size<4095 && label_len(file)>size && bytes_common_prefix(file,tmp+4096,size)==size;
        syscall(11,tmp,8256,0,0,0,0);
        if !ok || (size>1 && load8(file+size)!=47) {return stu_note(stu_s,"Use the project folder");}
        relative=file+size+(size>1);
    }
    let clip= -1;if stu_link_ext(relative,".abc") {clip=0;}
    if !stu_begin(stu_s) {return 0;}
    let id=studio_attach(stu_s,relative,clip);
    if !id {stu_cancel(stu_s);return stu_note(stu_s,"Cannot link this mesh");}
    stu_commit(stu_s);stu_reveal();stu_note(stu_s,"Linked mesh");return id;
}
