import "viewport.flex";
import "inspector.flex";

fn stu_topbar(){
    hud_rect(0,0,hud_w,56,STU_PANEL);hud_rect(0,55,hud_w,1,STU_RIM);
    stu_logo(31,28);hud_text(hud_brand,56,28,"Orbit Studio",STU_INK);
    hud_rect(184,17,1,22,STU_RIM);stu_icon(STU_ICON_FILE,208,28,STU_DIM);
    let at=hud_w-416;let room=at-252;
    if STU_TRACE_ENABLED{
        room=room-108;
        if load64(stu_s+120){stu_button(STU_RENDER,at-102,12,98,32,"Cancel",0,5);}
        else{stu_button(STU_RENDER,at-102,12,98,32,"Render",0,3);}
    }
    hud_fit(hud_bold,228,28,room,stu_filename,STU_INK);
    if stu_modified(stu_s){hud_disc(242+label_min(room,hud_width(hud_bold,stu_filename)),28,4,STU_KEY);}
    let undo=0;let redo=0;
    if stu_can_undo(stu_s){undo=STU_UNDO;}if stu_can_redo(stu_s){redo=STU_REDO;}
    stu_button(undo,at+8,12,34,32,0,STU_UNDO,0);
    stu_button(redo,at+46,12,34,32,0,STU_REDO,0);
    hud_rect(at+92,17,1,22,STU_RIM);
    stu_button(STU_HELP,at+104,12,77,32,"Help",STU_HELP,0);
    stu_button(STU_RELOAD,at+193,12,100,32,"Reload",STU_RELOAD,1);
    stu_button(STU_SAVE,at+304,12,94,32,"Save",STU_SAVE,2);return 1;
}
fn stu_add_tile(kind,x,y,w,label){
    let action=STU_ADD+kind;let c=STU_BUTTON;let fg=STU_MUTED;
    if stu_hover(action){c=STU_HOVER;fg=STU_INK;}
    hud_panel(x,y,w,54,6,c);stu_type_icon(kind,x+w/2,y+17,fg);
    hud_center(hud_small,x+w/2,y+39,label,STU_INK);return stu_hit(action,x,y,w,54);
}
fn stu_tree_row(id,cy){
    let p=stu_pose(stu_s,id);let kind=load64(p);let a=STU_ROW+id;let c=STU_MUTED;
    let bg=0;if id==stu_selected(stu_s){bg=STU_FOCUS_BG;c=STU_FOCUS;}
    else if stu_hover(a){bg=STU_BUTTON;c=STU_INK;}
    if bg{hud_panel(10,cy-16,stu_vx-20,32,6,bg);}
    let icon=c;if kind==3{icon=STU_KEY;}
    stu_type_icon(kind,29,cy,icon);
    hud_fit(hud_bold,49,cy,stu_vx-102,stu_name(stu_s,id),c);
    if stu_animated(stu_s,id){hud_diamond(stu_vx-44,cy,4,STU_KEY);}
    if id{hud_disc(stu_vx-25,cy,5,stu_as_rgb(p));}
    return stu_hit(a,10,cy-16,stu_vx-20,32);
}
fn stu_tree(){
    hud_rect(0,56,stu_vx,stu_timeline-56,STU_PANEL);
    hud_rect(stu_vx-1,56,1,stu_timeline-56,STU_RIM);
    hud_text(hud_title,17,78,"Scene",STU_INK);
    let n=studio_count(stu_s);
    let count=hud_join(hud_number(n)," objects");if n==1{count="1 object";}
    hud_right(hud_small,stu_vx-17,78,count,STU_DIM);
    let w=(stu_vx-38)/3;
    if STU_MESH_ENABLED{w=(stu_vx-44)/4;}
    let label="Sphere";if w<45{label="Ball";}
    stu_add_tile(1,13,101,w,label);stu_add_tile(2,19+w,101,w,"Box");
    stu_add_tile(3,25+w*2,101,w,"Light");
    if STU_MESH_ENABLED{stu_add_tile(4,31+w*3,101,w,"Mesh");}
    let i=0;let rows=stu_rows();stu_scroll=label_clamp(stu_scroll,0,stu_scroll_max());
    while i<rows && i+stu_scroll<=n{stu_tree_row(stu_scroll+i,185+34*i);i=i+1;}
    if stu_scroll_max(){
        let length=34*rows;let bar=length*rows/(n+1);
        hud_panel(stu_vx-6,168+(length-bar)*stu_scroll/stu_scroll_max(),3,bar,1,STU_DIM);
    }
    if !n{
        hud_center(hud_body,stu_vx/2,251,"Add a primitive above",STU_DIM);
        hud_center(hud_body,stu_vx/2,272,"to start editing.",STU_DIM);
    }
    let y=stu_timeline-76;hud_rect(16,y,stu_vx-32,1,STU_RIM);
    hud_text(hud_small,17,y+20,"BACKGROUND",STU_DIM);
    let c=STU_RIM;let x=stu_vx-51;let offset=10;let fg=STU_MUTED;
    if studio_showcase(stu_s){c=STU_FOCUS;offset=24;fg=STU_DARK;}
    if stu_hover(STU_WORLD){hud_panel(10,y+32,stu_vx-20,34,6,STU_BUTTON);}
    stu_icon(STU_ICON_WORLD,26,y+49,STU_MUTED);
    hud_text(hud_bold,44,y+49,"Orbital scene",STU_INK);
    hud_panel(x,y+39,34,20,10,c);hud_disc(x+offset,y+49,7,fg);
    return stu_hit(STU_WORLD,10,y+32,stu_vx-20,34);
}
fn stu_transport(y){
    stu_icon(STU_ICON_CLOCK,25,y,STU_DIM);hud_text(hud_time_font,45,y,hud_clock(studio_time(stu_s),24),STU_INK);
    hud_text(hud_small,132,y,"24 FPS",STU_DIM);
    let x=stu_side/2-24;
    stu_button(STU_PREV_KEY,x-96,y-15,32,30,0,STU_PREV_KEY,0);
    stu_button(STU_PREV,x-60,y-15,32,30,0,STU_PREV,0);
    let icon=STU_PLAY;if stu_playing(stu_s){icon=STU_ICON_PAUSE;}
    stu_button(STU_PLAY,x-20,y-16,40,32,0,icon,2);
    stu_button(STU_NEXT,x+28,y-15,32,30,0,STU_NEXT,0);
    stu_button(STU_NEXT_KEY,x+64,y-15,32,30,0,STU_NEXT_KEY,0);
    let style=0;if load64(stu_s+24){style=3;}
    stu_button(STU_LOOP,x+106,y-15,32,30,0,STU_LOOP,style);
    let right=stu_side-16;
    let length=hud_join(stu_length_text(stu_s)," s");let size=label_max(57,hud_width(hud_mono,length)+18);
    stu_input_box(STU_DURATION,right-173-size,y-14,size,28,length,hud_mono);
    hud_rect(right-157,y-10,1,20,STU_RIM);
    let key=stu_at(stu_s,stu_selected(stu_s),studio_time(stu_s));let erase=0;
    let text="Add key";if key{erase=STU_ERASE;text="Keyed";}
    stu_button(STU_PUT,right-143,y-15,100,30,text,STU_PUT,5);
    stu_button(erase,right-35,y-15,35,30,0,STU_ERASE,1);return 1;
}
fn stu_ruler(y){
    let step=1000;let duration=stu_duration(stu_s);let width=stu_track_r-stu_track_l;
    while step*width/duration<58{
        if step==1000{step=2000;}else if step==2000{step=5000;}else{step=step*2;}
    }
    let t=0;while t<=duration{
        let x=stu_ticks_x(t);let major=(t%step)==0;
        if major{
            hud_rect(x,y+23,1,89,STU_RIM);
            hud_center(hud_small,x,y+12,hud_join(hud_number(t/1000),"s"),STU_DIM);
        }else{hud_rect(x,y+26,1,5,STU_RIM);}
        t=t+step/5;
    }
    return 1;
}
fn stu_timeline_panel(){
    let y=stu_timeline;let w=stu_side;
    hud_rect(0,y,w,162,STU_PANEL);hud_rect(0,y,w,1,STU_RIM);
    stu_transport(y+25);y=y+50;
    hud_rect(stu_vx,y,w-stu_vx,112,STU_WELL);hud_rect(0,y,w,1,STU_RIM);
    hud_rect(0,y+31,w,1,STU_RIM);hud_rect(0,y+71,w,1,STU_RIM);
    hud_rect(stu_vx-1,y,1,112,STU_RIM);stu_ruler(y);
    let id=stu_selected(stu_s);
    hud_text(hud_small,17,y+15,"TIMELINE",STU_DIM);
    stu_type_icon(load64(stu_selected_pose()),26,y+51,STU_FOCUS);
    hud_fit(hud_bold,47,y+51,stu_vx-58,stu_name(stu_s,id),STU_INK);
    stu_icon(STU_ICON_TRACKS,26,y+91,STU_DIM);hud_text(hud_body,47,y+91,"All tracks",STU_MUTED);
    hud_right(hud_mono,stu_vx-17,y+91,hud_number(stu_nkeys(stu_s)),STU_DIM);
    let first=stu_lower(stu_s,id,0);let last=stu_lower(stu_s,id+1,0)-1;
    if last>first{
        let a=stu_ticks_x(load64(stu_key(stu_s,first)+8));let b=stu_ticks_x(load64(stu_key(stu_s,last)+8));
        hud_panel(a,y+42,b-a,19,4,0x35312d);hud_rect(a,y+51,b-a,1,0x795b3b);
    }
    let j=0;while j<stu_nkeys(stu_s){
        let key=stu_key(stu_s,j);let x=stu_ticks_x(load64(key+8));
        hud_diamond(x,y+91,4,STU_DIM);
        if load64(key)==id{hud_diamond(x,y+51,6,STU_KEY);}
        j=j+1;
    }
    let cursor=stu_ticks_x(studio_time(stu_s));hud_rect(cursor-1,y+19,2,93,STU_FOCUS);
    hud_panel(cursor-7,y+16,14,9,3,STU_FOCUS);hud_diamond(cursor,y+24,6,STU_FOCUS);
    if stu_at(stu_s,id,studio_time(stu_s)){
        hud_diamond(cursor,y+51,8,STU_WELL);hud_diamond(cursor,y+51,6,STU_KEY);
        hud_diamond(cursor,y+51,2,STU_WELL);
    }
    return stu_hit(STU_SCRUB,stu_vx,y,stu_vw,112);
}
