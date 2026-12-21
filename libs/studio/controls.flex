import "files.flex";
import "paint.flex";

// One active window on the SDL main thread. Scene instances, history and file
// I/O have no dependency on this transient UI state.
global stu_s=0;
global stu_context=0;
global stu_path=0;
global stu_filename=0;
global stu_tools=0;
global stu_hit_count=0;
global stu_mx=0;
global stu_my=0;
global stu_hot=0;
global stu_dirty=1;
global stu_exit=0;
global stu_modal=0;
global stu_tool=0;
global stu_scroll=0;
global stu_edit=0;
global stu_replace=0;
global stu_input=0;
global stu_origin=0;
global stu_drag=0;
global stu_drag_button=0;
global stu_drag_x=0;
global stu_drag_y=0;
global stu_drag_axis=0;
global stu_drag_moved=0;
global stu_drag_id=0;
global stu_drag_value=0;
global stu_drag_width=0;
global stu_down_id=0;
global stu_vx=0;
global stu_vy=0;
global stu_vw=0;
global stu_vh=0;
global stu_side=0;
global stu_timeline=0;
global stu_track_l=0;
global stu_track_r=0;
global stu_preview=0;
global stu_ids=0;
global stu_pw=0;
global stu_ph=0;
global stu_preview_ok=0;
global stu_half=0;
global stu_pivot_x=0;
global stu_pivot_y=0;
global stu_selection_visible=0;
global stu_basis=0;

global STU_SAVE=1;
global STU_RELOAD=2;
global STU_UNDO=3;
global STU_REDO=4;
global STU_HELP=5;
global STU_CANCEL=6;
global STU_DISCARD=7;
global STU_SAVE_EXIT=8;
global STU_WORLD=9;
global STU_ADD=10;           // + 1 sphere, 2 box, 3 light, 4 mesh
global STU_REMOVE=63;
global STU_DUPLICATE=15;
global STU_NAME=16;
global STU_RESET_VIEW=17;
global STU_FRAME=18;
global STU_QUALITY=19;
global STU_TOOL=20;          // + 0 select, 1 move, 2 rotate, 3 scale
global STU_LOOP=24;
global STU_PLAY=25;
global STU_PREV=26;
global STU_NEXT=27;
global STU_PREV_KEY=28;
global STU_NEXT_KEY=29;
global STU_PUT=30;
global STU_ERASE=31;
global STU_SCRUB=32;
global STU_VIEW=33;
global STU_DURATION=34;
global STU_FIRST=35;
global STU_LAST=36;
global STU_CAMERA=37;
global STU_TRACE=38;
global STU_RENDER=39;
global STU_PALETTE=40;       // + 0..7
global STU_LENS=50;          // + 0..4
global STU_FOCUS_PICK=55;
global STU_LINK_RATE=56;
global STU_LINK_OFFSET=57;
global STU_LIGHT_SIZE=58;
global STU_LIGHT_TYPE=59;
global STU_RESET=60;         // + 0 position, 1 rotation, 2 scale
global STU_ROW=100;          // + track ID
global STU_FIELD=200;        // + pose word index
global STU_SLIDER=300;       // + pose word index
global STU_HANDLE=400;       // + axis 1..3
global STU_ORBIT=501;        // internal drags, never button targets
global STU_PAN=502;
global STU_TRANSFORM=503;
global STU_RETIME=504;
global STU_PICK=505;

fn stu_layout(w,h){
    if w<1024 || w>2560 || h<720 || h>1600 || !hud_canvas(w,h){return 0;}
    stu_vx=216;stu_side=w-304;
    if w<1200{stu_vx=190;stu_side=w-292;}
    stu_vy=100;stu_timeline=h-190;
    stu_vw=stu_side-stu_vx;stu_vh=stu_timeline-stu_vy;
    stu_track_l=stu_vx+16;stu_track_r=stu_side-22;
    stu_hit_count=0;stu_preview_ok=0;stu_dirty=1;return 1;
}
fn stu_ui_close(){
    stu_preview=hud_release(stu_preview,960*600*12);stu_ids=0;
    stu_tools=hud_release(stu_tools,16384);stu_hit_count=0;
    stu_s=0;stu_context=0;stu_path=0;return hud_paint_close();
}
fn stu_ui_open(context,state,path,w,h){
    if !state || !path || stu_s{return 0;}
    stu_s=state;stu_context=context;stu_path=path;stu_filename=path;
    let i=0;while load8(path+i){if load8(path+i)==47{stu_filename=path+i+1;}i=i+1;}
    stu_preview=alloc(960*600*12);stu_tools=alloc(16384);
    if stu_preview<=0 || stu_tools<=0 || !hud_paint_open() || !stu_layout(w,h){return stu_ui_close();}
    stu_ids=stu_preview+960*600*4;
    stu_origin=stu_tools+12288;stu_input=stu_origin+128;stu_basis=stu_origin+256;
    stu_mx=-1;stu_my=-1;stu_hot=0;stu_exit=0;stu_modal=0;stu_tool=0;
    stu_scroll=0;stu_edit=0;stu_drag=0;stu_half=0;stu_down_id=0;stu_drag_button=0;
    bytes_fill(state+88,0,40);bytes_fill(state+184,0,16);
    if STU_TRACE_ENABLED{
        store64(state+88,STU_TRACE_DEFAULT);store64(state+96,STU_TRACE_SAMPLES);
    }
    return stu_reveal();
}
fn stu_hit(action,x,y,w,h){
    if !action || stu_hit_count>=256 || w<=0 || h<=0{return 0;}
    let p=stu_tools+stu_hit_count*40;stu_hit_count=stu_hit_count+1;
    store64(p,action);store64(p+8,x);store64(p+16,y);store64(p+24,w);store64(p+32,h);
    return p;
}
fn stu_inside(p,x,y){
    return x>=load64(p+8) && y>=load64(p+16) && x<load64(p+8)+load64(p+24) && y<load64(p+16)+load64(p+32);
}
fn stu_hit_at(x,y){
    let i=stu_hit_count;
    while i>0{
        i=i-1;let p=stu_tools+i*40;if stu_inside(p,x,y){return p;}
    }return 0;
}
fn stu_find(action){
    let i=stu_hit_count;
    while i>0{i=i-1;let p=stu_tools+i*40;if load64(p)==action{return p;}}return 0;
}
fn stu_action_at(x,y){let p=stu_hit_at(x,y);if p{return load64(p);}return 0;}
fn stu_hover(action){return action && (action==stu_hot || action==stu_down_id);}
fn stu_rows(){return (stu_timeline-249)/34;}
fn stu_scroll_max(){return label_max(0,studio_count(stu_s)+1-stu_rows());}
fn stu_reveal(){
    let id=stu_selected(stu_s);let n=stu_rows();
    if id<stu_scroll{stu_scroll=id;}if id>=stu_scroll+n{stu_scroll=id-n+1;}
    stu_scroll=label_clamp(stu_scroll,0,stu_scroll_max());return 1;
}
fn stu_select(id){
    if id<0 || id>studio_count(stu_s){return 0;}
    store64(stu_s+8,id);stu_reveal();stu_dirty=1;return 1;
}
fn stu_selected_pose(){return stu_pose(stu_s,stu_selected(stu_s));}
fn stu_ticks_x(t){return stu_track_l+label_round(t*(stu_track_r-stu_track_l),stu_duration(stu_s));}
fn stu_time_at(x){
    let t=label_round((x-stu_track_l)*stu_duration(stu_s),stu_track_r-stu_track_l);
    return label_clamp(stu_frame_time(stu_frame(t)),0,stu_duration(stu_s));
}
fn stu_palette(i){
    if i==0{return 0xf3f4f6;}if i==1{return 0xe9bd87;}
    if i==2{return 0xff895d;}if i==3{return 0xf36186;}
    if i==4{return 0xa595ff;}if i==5{return 0x68adff;}
    if i==6{return 0x60debc;}return 0x647083;
}
fn stu_lens(i){
    if i==0{return 18000;}if i==1{return 35000;}if i==2{return 50000;}
    if i==3{return 85000;}return 135000;
}
fn stu_axis_color(i){
    if !i{return STU_RED;}if i==1{return STU_GREEN;}return STU_BLUE;
}
fn stu_axis_label(i){
    if !i{return "X";}if i==1{return "Y";}return "Z";
}
fn stu_field_scale(id,field){
    if field<=3{return STU_Q;}
    if !id{if field==6 || field==9 || field==10{return STU_Q;}return 1000;}
    if field<=6{return 314159265;}if field<=9{return STU_Q;}return STU_COLOR;
}
fn stu_field_factor(id,field){
    if id && field>=4 && field<=6{return 18000;}
    if id && field>=10 && field<=12{return 255;}return 1;
}
fn stu_field_places(id,field){
    if id && field>=10 && field<=12{return 0;}
    if field>=4 && field<=6 && (id || field!=6){return 1;}
    if !id && (field==7 || field==8 || field==11){return 1;}return 2;
}
fn stu_display(id,field,value){
    return hud_fixed(value*stu_field_factor(id,field),stu_field_scale(id,field),stu_field_places(id,field));
}
fn stu_field_step(id,field){
    if field<=3{return 1311;}
    if !id{
        if field==6 || field==9{return 3277;}
        if field==10{return 16384;}if field==11{return 1000;}return 500;
    }
    if field<=6{return 8727;}if field<=9{return 655;}
    if field<=12{return 16;}if field==15{return 410;}return 20;
}
fn stu_slider_max(field){
    if field==15{
        if load64(stu_selected_pose())==3{return STU_COLOR*32;}
        return STU_COLOR*4;
    }return STU_COLOR;
}

// Basis columns (right, up, back) in millionths. Camera pan and the handles
// use the same axes, so moving in the view plane works at arbitrary yaw.
fn stu_compute_basis(p){
    let sy=fixed3_sin(load64(p+32));let cy=fixed3_cos(load64(p+32));
    let sp=fixed3_sin(load64(p+40));let cp=fixed3_cos(load64(p+40));
    let b=stu_basis;
    store64(b,cy);store64(b+8,0);store64(b+16,-sy);
    store64(b+24,-sy*sp/1000000);store64(b+32,cp);store64(b+40,-cy*sp/1000000);
    store64(b+48,sy*cp/1000000);store64(b+56,sp);store64(b+64,cy*cp/1000000);
    let roll=load64(p+64);
    if roll{
        let sr=fixed3_sin(roll);let cr=fixed3_cos(roll);let i=0;
        while i<24{
            let x=load64(b+i);let y=load64(b+24+i);
            store64(b+i,label_round(x*cr+y*sr,1000000));
            store64(b+24+i,label_round(y*cr-x*sr,1000000));i=i+8;
        }
    }
    return 1;
}
fn stu_units_per_px(id){
    let cam=stu_pose(stu_s,0);let depth=load64(cam+48);
    if id{
        let i=0;while i<3{
            depth=depth-(load64(stu_origin+8+i*8)-load64(cam+8+i*8))*load64(stu_basis+48+i*8)/1000000;i=i+1;
        }
    }
    return label_max(1,label_max(4096,depth)*24000/(load64(cam+56)*stu_vh));
}
fn stu_move_view(id,dx,dy){
    let p=stu_pose(stu_s,id);let scale=stu_units_per_px(id);
    let j=0;while j<3{
        let d=label_round((dx*load64(stu_basis+j*8)-dy*load64(stu_basis+24+j*8))*scale,1000000);
        store64(p+8+j*8,stu_bounded(id,1+j,load64(stu_origin+8+j*8)+d));j=j+1;
    }return stu_apply(stu_s,id);
}
fn stu_camera_home(){
    stu_default_camera(stu_pose(stu_s,0),studio_showcase(stu_s));return stu_apply(stu_s,0);
}
fn stu_focus_selected(){
    let id=stu_selected(stu_s);if !id{return 0;}
    let p=stu_selected_pose();let cam=stu_pose(stu_s,0);stu_compute_basis(cam);
    // Thin lens focus uses axial depth, even for an off-axis subject.
    let depth=load64(cam+48);let i=0;
    while i<24{
        depth=depth-label_round((load64(p+8+i)-load64(cam+8+i))*load64(stu_basis+48+i),1000000);
        i=i+8;
    }
    if depth<1 || depth>stu_high(0,9){return stu_note(stu_s,"Outside focus range");}
    store64(cam+72,depth);
    if !load64(cam+80){store64(cam+80,183501);}
    if !stu_apply(stu_s,0){return 0;}
    stu_note(stu_s,"Focus set to selection");return 1;
}
fn stu_frame_selected(){
    let id=stu_selected(stu_s);if !id{return stu_camera_home();}
    let p=stu_selected_pose();let cam=stu_pose(stu_s,0);
    let radius=label_max(load64(p+56),label_max(load64(p+64),load64(p+72)));
    if load64(p)==3{radius=STU_Q/2;}
    let distance=radius*load64(cam+56)*4/24000;
    bytes_copy(cam+8,p+8,24);store64(cam+48,stu_bounded(0,6,distance));store64(cam+72,0);
    return stu_apply(stu_s,0);
}
