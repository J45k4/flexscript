import "model.flex";

fn demo_click(x,y){
    stu_motion(x,y,0);stu_press(x,y,1,1,0);stu_release_button(x,y,1,0);return 1;
}
fn demo_widget(action){
    let p=stu_find(action);verify_studio(p,"target control is missing");
    let x=load64(p+8)+load64(p+24)/2;let y=load64(p+16)+load64(p+32)/2;
    verify_studio(stu_action_at(x,y)==action,"target obscured by another control");
    return demo_click(x,y);
}
fn demo_drag(x,y,tx,ty,button){
    stu_press(x,y,button,1,0);stu_motion((x+tx)/2,(y+ty)/2,0);
    stu_motion(tx,ty,0);stu_release_button(tx,ty,button,0);return 1;
}
fn demo_type(action,value){
    demo_widget(action);verify_studio(stu_edit==action,"field did not start text entry");
    stu_entry_text(value);stu_key_down(40,0,0);verify_studio(!stu_edit,"valid field value rejected");return 1;
}
fn demo_check_bounds(){
    let j=0;let valid=1;
    while j<stu_hit_count{
        let hit=stu_tools+j*40;let x=load64(hit+8);let y=load64(hit+16);
        if x<0 || y<0 || x+load64(hit+24)>hud_w || y+load64(hit+32)>hud_h{valid=0;}
        j=j+1;
    }
    verify_studio(valid && j>0 && j<256,"control rectangles fit canvas and hit table");
    return 1;
}
fn demo_layouts(){
    let s=studio_new();stu_begin(s);let i=0;
    while i<STU_OBJECTS{stu_add(s,i%3+1);i=i+1;}stu_commit(s);
    verify_studio(stu_ui_open(0,s,"build/studio-test/compact.studio",1024,720),"open fully populated compact scene");
    demo_fail=1;stu_draw();demo_check_bounds();
    verify_studio(stu_find(STU_ROW+STU_OBJECTS) && !stu_find(STU_ROW),"reveal selected object on open");
    stu_wheel(100,233,20,0);stu_wheel(100,233,20,0);stu_draw();
    verify_studio(stu_find(STU_ROW) && !stu_find(STU_ROW+STU_OBJECTS),"wheel scroll reaches camera at top");
    stu_key_down(43,0,0);stu_draw();demo_check_bounds();
    verify_studio(!stu_selected(s) && stu_find(STU_FIELD+7),"Tab wraps from last object to camera");
    stu_key_down(43,1,0);stu_draw();
    verify_studio(stu_selected(s)==STU_OBJECTS && stu_find(STU_ROW+STU_OBJECTS),"reverse Tab and auto-scroll");
    verify_studio(stu_layout(2560,1600),"expand to maximum canvas");stu_draw();demo_check_bounds();
    verify_studio(stu_find(STU_ROW) && stu_find(STU_ROW+STU_OBJECTS) && stu_pw<=960 && stu_ph<=600,"large layout remains bounded");
    verify_studio(!stu_layout(2561,1600) && hud_w==2560 && hud_h==1600,"invalid resize keeps usable canvas");
    demo_fail=0;stu_ui_close();studio_free(s);return 1;
}
fn demo_capture(){
    let s=demo_scene();let name="Satellite study.studio";
    verify_studio(stu_ui_open(0,s,name,1440,864),"create software UI");
    stu_tool=1;let calls=demo_calls;stu_draw();
    verify_studio(stu_preview_ok && demo_calls==calls+1 && stu_pw==920 && stu_ph==574,"one callback per draw");
    verify_studio(stu_pick(stu_pivot_x,stu_pivot_y)==2 && stu_selection_visible,"pick selected sphere");
    verify_studio(stu_pick(stu_vx-1,stu_vy)==0 && !stu_pick(stu_side,stu_vy+20),"pick outside image is background");
    let seen=0;let i=0;
    while i<stu_pw*stu_ph{
        let id=load64(stu_ids+i*8);
        if id>=0 && id<=6{seen=seen|(1<<id);}
        i=i+1;
    }
    verify_studio(seen==127,"all six objects and background are visible and pickable");
    let hash=stu_checksum(hud_pixels,hud_w*hud_h*4);
    verify_studio(demo_png("build/studio-test/editor.png"),"save PNG capture");
    stu_draw();verify_studio(stu_checksum(hud_pixels,hud_w*hud_h*4)==hash,"identical states redraw identically");
    let handle=stu_find(STU_HANDLE+1);verify_studio(handle,"X handle");
    let x=load64(handle+8)+11;let y=load64(handle+16)+11;
    let p=studio_object(s,1);let px=load64(p+8);let py=load64(p+16);
    demo_drag(x,y,x+42,y+13,1);
    verify_studio(load64(p+8)>px && load64(p+16)==py && stu_nkeys(s)==13,"constrained translation updates existing key");
    stu_key_down(29,64,0);verify_studio(load64(p+8)==px,"a complete pointer drag is one undo step");
    stu_key_down(29,65,0);verify_studio(load64(p+8)>px,"Ctrl+Shift+Z redoes drag");
    stu_key_down(29,64,0);stu_key_down(20,0,0);stu_draw();
    demo_click(stu_vx+350,stu_vy+260);verify_studio(stu_selected(s)==1,"left-click selects ID-buffer object");
    demo_click(stu_vx+8,stu_vy+12);verify_studio(!stu_selected(s),"click empty space selects camera");
    stu_key_down(11,0,0);stu_draw();
    verify_studio(stu_pw==460 && stu_ph==287 && stu_pick(stu_vx+350,stu_vy+260)==1,"half resolution preserves picking");
    let at=(130*stu_pw+175)*8;store64(stu_ids+at,1000);
    verify_studio(!stu_pick(stu_vx+350,stu_vy+260),"reject out-of-range renderer ID");
    demo_fail=1;stu_draw();verify_studio(!stu_preview_ok && !stu_pick(stu_vx+350,stu_vy+260),"failed preview invalidates picking");
    demo_fail=0;stu_draw();verify_studio(stu_preview_ok && stu_pick(stu_vx+350,stu_vy+260)==1,"preview can recover");
    let t=stu_ticks_x(3250);let ty=stu_timeline+101;
    stu_select(2);demo_drag(t,ty,stu_ticks_x(4000),ty,1);
    verify_studio(studio_time(s)==4000 && stu_at(s,2,4000) && !stu_at(s,2,3250) && stu_nkeys(s)==13,"retime via selected lane");
    stu_key_down(29,64,0);
    verify_studio(studio_time(s)==3250 && stu_at(s,2,3250),"undo restores key time");
    demo_drag(stu_track_l,stu_timeline+58,stu_ticks_x(4000),stu_timeline+58,1);
    verify_studio(studio_time(s)==4000,"timeline reaches exact midpoint");
    stu_key_down(47,0,0);verify_studio(studio_time(s)==3250,"previous key shortcut");
    stu_key_down(48,0,0);verify_studio(studio_time(s)==5000,"next key shortcut");
    stu_key_down(14,1,0);verify_studio(!stu_at(s,2,5000) && stu_nkeys(s)==12,"Shift+K removes key");
    stu_key_down(14,0,0);verify_studio(stu_at(s,2,5000) && stu_nkeys(s)==13,"K inserts key");
    demo_widget(STU_DURATION);stu_entry_text("4");stu_key_down(40,0,0);
    verify_studio(stu_edit && stu_duration(s)==8000,"do not silently discard future keys");
    stu_key_down(41,0,0);demo_type(STU_DURATION,"12");verify_studio(stu_duration(s)==12000,"extend clip");
    stu_ui_close();studio_free(s);return 1;
}
fn demo_editing(){
    let s=studio_new();let path="build/studio-test/edit.studio";
    verify_studio(stu_ui_open(0,s,path,1024,720),"compact layout");
    stu_action(STU_WORLD);stu_action(STU_RESET_VIEW);stu_draw();
    verify_studio(!studio_showcase(s) && !studio_count(s),"blank document");
    demo_widget(STU_ADD+1);stu_draw();
    verify_studio(studio_count(s)==1 && stu_selected(s)==1,"add sphere button");
    let x=stu_vx+stu_vw/2;let y=stu_vy+stu_vh/2;
    let pose=studio_object(s,0);verify_studio(stu_pick(x,y)==1,"centered sphere ID");
    demo_widget(STU_TOOL+2);demo_drag(x,y,x+36,y,1);
    verify_studio(load64(pose+40)>0,"rotate selected object");
    demo_widget(STU_TOOL+3);demo_drag(x,y,x+60,y,1);
    verify_studio(load64(pose+56)==98304 && load64(pose+72)==98304,"uniform scale tool");
    let cam=stu_pose(s,0);let angle=load64(cam+32);let pitch=load64(cam+40);
    demo_drag(x,y,x+40,y+20,3);
    verify_studio(load64(cam+32)==angle-12000 && load64(cam+40)==pitch+6000,"orbit with right drag");
    demo_drag(x,y,x+40,y+40,2);
    verify_studio(load64(cam+8)!=0 && load64(cam+16)!=0,"pan with middle drag");
    let distance=load64(cam+48);stu_wheel(x,y,1,0);verify_studio(load64(cam+48)<distance,"wheel dolly");
    let snap=stu_checksum(cam,128);stu_press(x,y,3,1,0);stu_motion(x+20,y+65,0);stu_key_down(41,0,0);
    verify_studio(snap==stu_checksum(cam,128) && !stu_drag,"Esc cancels camera gesture");
    demo_type(STU_NAME,"Hero 01");verify_studio(demo_equal(stu_name(s,1),"Hero 01"),"rename by editing title");
    demo_type(STU_FIELD+1,"-2.125");demo_type(STU_FIELD+4,"90");demo_type(STU_FIELD+7,"1,25");
    verify_studio(load64(pose+8)==-139264 && load64(pose+32)==1570796 && load64(pose+56)==81920,"typed model units and decimal comma");
    demo_widget(STU_FIELD+7);stu_entry_text("-1");stu_key_down(40,0,0);
    verify_studio(stu_edit && load64(pose+56)==81920,"invalid scale cannot replace valid value");
    stu_key_down(41,0,0);
    let box=stu_find(STU_FIELD+1);let left=load64(box+8)+14;let cy=load64(box+16)+14;
    let before=load64(pose+8);demo_drag(left,cy,left+20,cy,1);
    verify_studio(load64(pose+8)>before,"drag position field");stu_action(STU_UNDO);
    verify_studio(load64(pose+8)==before,"one undo restores field drag");
    demo_widget(STU_PALETTE+2);verify_studio(stu_as_rgb(pose)==0xff895d,"palette click");
    demo_type(STU_FIELD+11,"88");verify_studio(load64(pose+88)==label_round(88*4096,255),"RGB field to Q12");
    let slider=stu_find(STU_SLIDER+14);let sx=load64(slider+8);let sy=load64(slider+16)+10;
    demo_drag(sx,sy,sx+(load64(slider+24)-1)*3/4,sy,1);
    verify_studio(label_abs(load64(pose+112)-3072)<18,"roughness slider");
    demo_type(STU_FIELD+15,"2.75");verify_studio(load64(pose+120)==11264,"emission");
    demo_widget(STU_PUT);demo_widget(STU_NEXT);verify_studio(studio_time(s)==42,"frame forward button");
    demo_type(STU_FIELD+13,"0.5");verify_studio(stu_nkeys(s)==2 && stu_at(s,1,42),"animated material auto-key");
    demo_widget(STU_PLAY);stu_tick(s,100);verify_studio(stu_playing(s) && studio_time(s)==142,"play button");
    stu_key_down(44,0,0);verify_studio(!stu_playing(s),"space pauses");demo_widget(STU_LOOP);
    verify_studio(!load64(s+24),"loop toggle");
    stu_key_down(31,0,0);stu_key_down(32,0,0);stu_draw();
    verify_studio(studio_count(s)==3 && stu_selected(s)==3 && load64(stu_selected_pose())==3,"add box and point light");
    demo_type(STU_FIELD+15,"24");verify_studio(load64(stu_selected_pose()+120)==24*STU_COLOR,"point light intensity");
    demo_widget(STU_PALETTE+4);verify_studio(stu_as_rgb(stu_selected_pose())==stu_palette(4),"point light tint");
    demo_widget(STU_DUPLICATE);verify_studio(studio_count(s)==4 && stu_selected(s)==4,"duplicate current pose");
    demo_widget(STU_REMOVE);verify_studio(studio_count(s)==3 && stu_selected(s)==3,"delete inspector action");
    demo_widget(STU_ROW);stu_draw();demo_widget(STU_LENS+3);
    verify_studio(load64(studio_camera(s)+48)==85000,"camera lens preset");
    demo_type(STU_FIELD+6,"6.5");verify_studio(load64(cam+48)==425984,"camera distance field");
    demo_widget(STU_SAVE);verify_studio(!stu_modified(s),"save toolbar action");
    stu_key_down(32,0,0);stu_action(STU_RELOAD);stu_draw();
    verify_studio(stu_modal==3 && !stu_find(STU_SAVE) && stu_find(STU_CANCEL),"reload confirmation blocks controls");
    demo_widget(STU_CANCEL);verify_studio(!stu_modal && studio_count(s)==4,"cancel reload");
    stu_action(STU_RELOAD);stu_draw();demo_widget(STU_DISCARD);
    verify_studio(!stu_modal && !stu_modified(s) && studio_count(s)==3,"confirmed reload");
    stu_key_down(58,0,0);stu_draw();verify_studio(stu_modal==1 && stu_find(STU_CANCEL),"shortcut palette");
    stu_key_down(41,0,0);stu_key_down(30,0,0);stu_key_down(41,0,0);stu_draw();
    verify_studio(stu_modal==2 && !stu_exit,"prompt before closing a modified document");
    demo_widget(STU_SAVE_EXIT);verify_studio(!stu_modified(s) && stu_exit,"save and close");
    stu_ui_close();studio_free(s);return 1;
}
