import "panels.flex";

fn stu_hint(){
    let a=stu_hot;
    if stu_edit{return "Enter to apply     /     Esc to cancel     /     Ctrl+A to replace";}
    if stu_modal{return "Esc to return to the editor";}
    if stu_drag==STU_ORBIT{return "Orbiting camera     /     Esc to cancel";}
    if stu_drag==STU_PAN{return "Panning camera     /     Esc to cancel";}
    if stu_drag==STU_TRANSFORM{return "X  Y  Z to constrain     /     Shift for fine control     /     Esc to cancel";}
    if stu_drag==STU_RETIME{return "Drag to retime key     /     Esc to cancel";}
    if a==STU_HELP{return "Keyboard and mouse shortcuts   F1";}
    if a==STU_SAVE{return "Save scene   Ctrl+S";}
    if a==STU_RELOAD{return "Reload from disk   Ctrl+O";}
    if a==STU_UNDO{return "Undo last edit   Ctrl+Z";}
    if a==STU_REDO{return "Redo last edit   Ctrl+Shift+Z";}
    if a==STU_NAME{return "Rename object   F2";}
    if a==STU_REMOVE{return "Remove selected object and its keys   Delete";}
    if a==STU_DUPLICATE{return "Duplicate current pose   Ctrl+D";}
    if a==STU_RESET_VIEW{return "Restore camera defaults   Home";}
    if a==STU_FRAME{return "Frame selection   F";}
    if a==STU_FOCUS_PICK{return "Focus the lens at the selected object's centre   D";}
    if a==STU_FIELD+9 && !stu_selected(stu_s){return "Axial focus in metres. Zero tracks the camera target. D focuses the selected object.";}
    if a==STU_FIELD+10 && !stu_selected(stu_s){return "Aperture from f/0.25 to f/256. Zero gives a pinhole. Use path tracing to see depth of field.";}
    if a==STU_FIELD+11 && !stu_selected(stu_s){return "Motion blur for F12 and film renders. At 24 fps a 180 degree shutter exposes for 1/48 second.";}
    if a==STU_QUALITY{return "Toggle half-resolution rendering   H";}
    if a==STU_TRACE{return "Switch between raster and progressive path tracing   P";}
    if a==STU_RENDER{return "Render the playhead to a clean PNG and multilayer EXR   F12     /     Esc to cancel";}
    if a==STU_CAMERA{return "Edit the camera rig and focal length   C";}
    if a==STU_WORLD{return "Toggle the orbital background   B";}
    if a>STU_ADD && a<=STU_ADD+3{return "Add a sphere, box or point light   1  2  3";}
    if a==STU_ADD+4{return "Add mesh   4     /     Drop an asset from the project directory to link it";}
    if a==STU_LINK_RATE{return "Playback speed. Use a negative value for reverse or zero to hold the offset.";}
    if a==STU_LINK_OFFSET{return "Source time at the beginning of the project, in seconds.";}
    if a==STU_LIGHT_SIZE{return "Point radius in metres, or sine of the sun's angular radius.";}
    if a==STU_LIGHT_TYPE{return "Switch between a point source and a distant sun.";}
    if a>=STU_TOOL && a<STU_TOOL+4{return "Select   Q     /     Move   W     /     Rotate   E     /     Scale   R";}
    if a>STU_FIELD && a<STU_FIELD+16{return "Click to type     /     Drag to adjust     /     Hold Shift for fine control";}
    if a==STU_DURATION{return "Click to edit clip length in seconds   (1 to 600)";}
    if a==STU_LOOP{return "Loop playback   L";}
    if a==STU_PLAY{return "Play or pause   Space";}
    if a==STU_PREV || a==STU_NEXT{return "Step by one frame   Left / Right";}
    if a==STU_PREV_KEY || a==STU_NEXT_KEY{return "Jump to previous or next key   [ / ]";}
    if a==STU_SCRUB{return "Drag to scrub     /     Drag a gold key to retime it";}
    if a==STU_PUT{return "Set first key   K     /     Subsequent edits on this track add keys automatically";}
    if a==STU_ERASE{return "Remove key at playhead   Shift+K";}
    if a>=STU_ROW && a<=STU_ROW+STU_OBJECTS{return "Click to select     /     Double-click to frame     /     Tab to cycle";}
    return "Click  Select       Right drag  Orbit       Middle drag  Pan       Wheel  Dolly";
}
fn stu_footer(){
    let y=hud_h-28;hud_rect(0,y,hud_w,28,STU_BAR);hud_rect(0,y,hud_w,1,STU_RIM);
    let status=load64(stu_s+64);let c=STU_FOCUS;
    if stu_modified(stu_s){c=STU_KEY;}
    if !stu_preview_ok{status="Preview failed";c=STU_RED;}
    hud_disc(18,y+14,3,c);hud_fit(hud_small,30,y+14,stu_vx-37,status,STU_MUTED);
    hud_rect(stu_vx-1,y+7,1,14,STU_RIM);
    hud_fit(hud_small,stu_vx+16,y+14,hud_w-stu_vx-185,stu_hint(),STU_MUTED);
    let dimensions=hud_join(hud_number(stu_pw),hud_join(" x ",hud_number(stu_ph)));
    hud_right(hud_small,hud_w-17,y+14,hud_join("Preview   ",dimensions),STU_DIM);return 1;
}
fn stu_help_row(x,y,key,text){
    hud_text(hud_body,x,y,text,STU_MUTED);hud_right(hud_bold,x+274,y,key,STU_INK);return 1;
}
fn stu_dialog(x,y,w,h,title){
    hud_tint(0,0,hud_w,hud_h,0x04070c,174);
    hud_panel(x-1,y-1,w+2,h+2,12,STU_RIM);hud_panel(x,y,w,h,11,STU_PANEL);
    hud_text(hud_brand,x+24,y+31,title,STU_INK);
    stu_button(STU_CANCEL,x+w-49,y+15,32,32,0,STU_ICON_CLOSE,0);
    hud_rect(x+24,y+59,w-48,1,STU_RIM);return 1;
}
fn stu_shortcuts(){
    let x=(hud_w-672)/2;let y=(hud_h-507)/2;
    stu_dialog(x,y,672,507,"Keyboard and mouse");x=x+26;y=y+87;
    hud_text(hud_bold,x,y,"Scene",STU_FOCUS);hud_text(hud_bold,x+344,y,"Camera and timeline",STU_FOCUS);
    stu_help_row(x,y+33,"1 / 2 / 3","Sphere / box / light");
    stu_help_row(x,y+61,"Q / W / E / R","Select / move / rotate / scale");
    stu_help_row(x,y+89,"X / Y / Z","Constrain during drag");
    stu_help_row(x,y+117,"Shift","Fine adjustment");
    stu_help_row(x,y+145,"Tab / Shift+Tab","Cycle selection");
    stu_help_row(x,y+173,"F2","Rename object");
    stu_help_row(x,y+201,"Ctrl+D / Delete","Duplicate / delete");
    stu_help_row(x,y+229,"Ctrl+Z / Ctrl+Y","Undo / redo");
    stu_help_row(x,y+257,"Ctrl+S / Ctrl+O","Save / reload");
    stu_help_row(x,y+285,"B / H","Backdrop / preview size");
    if STU_TRACE_ENABLED{stu_help_row(x,y+313,"P / F12","Path preview / render still");}
    else{stu_help_row(x,y+313,"Esc","Cancel edit or close");}
    x=x+344;
    stu_help_row(x,y+33,"Right drag","Orbit camera");
    stu_help_row(x,y+61,"Middle drag","Pan camera");
    stu_help_row(x,y+89,"Wheel","Dolly camera");
    stu_help_row(x,y+117,"C / Home","Select / reset camera");
    if STU_OPTICS_ENABLED{stu_help_row(x,y+145,"F / D","Frame / focus selection");}
    else{stu_help_row(x,y+145,"F","Frame selection");}
    stu_help_row(x,y+173,"Space / L","Play or pause / loop");
    stu_help_row(x,y+201,"Left / Right","Step one frame");
    stu_help_row(x,y+229,"[ / ]","Jump between keys");
    stu_help_row(x,y+257,"K / Shift+K","Set / remove a key");
    stu_help_row(x,y+285,"Drag on ruler","Scrub time");
    stu_help_row(x,y+313,"Drag gold key","Retime key");
    hud_rect(x-344,y+344,620,1,STU_RIM);
    hud_text(hud_body,x-344,y+373,"Click a value to type or drag to adjust. Once a track has keys, edits record the current pose.",STU_MUTED);
    return 1;
}
fn stu_confirm(){
    let x=(hud_w-486)/2;let y=(hud_h-205)/2;
    let title="Save changes before closing?";let button="Discard";
    if stu_modal==3{title="Reload saved scene?";button="Reload";}
    stu_dialog(x,y,486,205,title);
    hud_text(hud_body,x+24,y+86,"Unsaved changes to this scene will be lost.",STU_MUTED);
    hud_fit(hud_bold,x+24,y+112,438,stu_filename,STU_INK);
    stu_button(STU_CANCEL,x+24,y+147,91,34,"Cancel",0,1);
    if stu_modal==2{
        stu_button(STU_DISCARD,x+221,y+147,96,34,button,0,4);
        stu_button(STU_SAVE_EXIT,x+328,y+147,134,34,"Save and close",0,2);
    }else{stu_button(STU_DISCARD,x+356,y+147,106,34,button,0,4);}
    return 1;
}
fn stu_draw(){
    stu_hit_count=0;hud_unclip();
    stu_viewport();stu_topbar();stu_tree();stu_toolbar();
    stu_inspector();stu_timeline_panel();stu_footer();
    if stu_modal{
        stu_hit_count=0;
        if stu_modal==1{stu_shortcuts();}else{stu_confirm();}
    }
    stu_hot=stu_action_at(stu_mx,stu_my);stu_dirty=0;return 1;
}
