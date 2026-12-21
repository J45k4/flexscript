import "icons.flex";

fn stu_input_box(action,x,y,w,h,value,font){
    let active=stu_edit==action;let bg=STU_WELL;let fg=STU_INK;
    if stu_hover(action){bg=STU_BUTTON;}
    if active{
        value=stu_input;hud_panel(x-1,y-1,w+2,h+2,6,STU_FOCUS);bg=STU_BG;
        if stu_replace{bg=STU_FOCUS_BG;fg=STU_FOCUS;}
    }
    hud_panel(x,y,w,h,5,bg);let left=x+w-8-hud_width(font,value);
    if action==STU_NAME{left=label_min(left,x+8);if !active{left=x+8;}}
    let saved=hud_clip_l;hud_clip_l=x+5;
    hud_fit(font,left,y+h/2,x+w-5-left,value,fg);
    if active && !stu_replace{hud_rect(left+hud_width(font,value)+2,y+5,1,h-10,STU_FOCUS);}
    hud_clip_l=saved;return stu_hit(action,x,y,w,h);
}
fn stu_field_widget(field,x,cy,w,label,c){
    let id=stu_selected(stu_s);let n=load64(stu_pose(stu_s,id)+field*8);
    let value=stu_display(id,field,n);let action=STU_FIELD+field;
    let font=hud_mono;
    if hud_width(font,value)>w-27 && label{font=hud_small;}
    stu_input_box(action,x,cy-14,w,28,value,font);
    if label && stu_edit!=action && hud_width(font,value)<=w-23{
        hud_text(hud_small,x+8,cy,label,c);
    }
    return 1;
}
fn stu_triple(x,cy,w,first){
    let j=0;while j<3{
        let label=stu_axis_label(j);
        if first==10{if j==0{label="R";}else if j==1{label="G";}else{label="B";}}
        let left=x+(w+6)*j/3;let width=x+(w+6)*(j+1)/3-left-6;
        stu_field_widget(first+j,left,cy,width,label,stu_axis_color(j));j=j+1;
    }return 1;
}
fn stu_property(x,y,w,title,field){
    hud_text(hud_body,x,y,title,STU_MUTED);
    stu_button(STU_RESET+(field-1)/3,x+w-23,y-11,23,22,0,STU_ICON_RESET,0);
    return stu_triple(x,y+29,w,field);
}
fn stu_slider(x,y,w,title,field){
    let n=load64(stu_selected_pose()+field*8);let action=STU_SLIDER+field;
    let end=stu_slider_max(field);
    let amount=label_clamp(label_round(n*w,end),0,w);
    let active=stu_hover(action) || (stu_drag==action);
    let c=STU_MUTED;if active{c=STU_INK;}
    hud_text(hud_body,x,y,title,c);
    stu_field_widget(field,x+w-72,y,72,0,0);
    hud_panel(x,y+22,w,4,2,STU_RIM);hud_panel(x,y+22,amount,4,2,STU_FOCUS);
    if active{hud_disc(x+amount,y+24,8,STU_FOCUS_BG);}
    hud_disc(x+amount,y+24,5,STU_FOCUS);
    return stu_hit(action,x,y+14,w+1,21);
}
fn stu_color_section(x,y,w,light,gap){
    let title="Material";let base="Base color";
    let id=stu_selected(stu_s);let link=studio_linked(stu_s,id);
    if link{base="Tint";}
    let sun=0;let radius=0;
    if light{
        title="Point light";base="Light color";
        let info=studio_light_info(stu_s,id);
        if info{sun=load64(info+256)==2;radius=load64(info+264);}
        if sun{title="Sun";}
    }
    hud_rect(x,y,w,1,STU_RIM);hud_text(hud_title,x,y+24,title,STU_INK);
    if link{hud_fit(hud_small,x+91,y+24,w-91,link,STU_FOCUS);}
    if light && STU_LINK_ENABLED{
        let label="Use sun";if sun{label="Use point";}
        stu_button(STU_LIGHT_TYPE,x+w-90,y+11,90,26,label,0,1);
    }
    let rgb=stu_as_rgb(stu_selected_pose());let cy=y+54;
    hud_text(hud_body,x,cy,base,STU_MUTED);
    hud_panel(x+w-89,cy-7,14,14,4,rgb);hud_right(hud_mono,x+w,cy,hud_hex(rgb),STU_INK);
    let i=0;if link && hud_h<790{cy=cy-35;i=8;}
    while i<8{
        let color=stu_palette(i);let action=STU_PALETTE+i;
        let left=x+(w+7)*i/8;let width=x+(w+7)*(i+1)/8-left-7;
        if stu_hover(action) || color==rgb{hud_panel(left-2,cy+18,width+4,29,6,STU_INK);}
        hud_panel(left,cy+20,width,25,5,color);stu_hit(action,left-2,cy+18,width+4,29);
        if color==rgb{stu_icon(STU_ICON_CHECK,left+width/2,cy+32,STU_WELL);}
        i=i+1;
    }
    stu_triple(x,cy+68+gap,w,10);
    let sy=cy+109+gap*2;
    if light{
        stu_slider(x,sy,w,"Intensity",15);
        if STU_LINK_ENABLED{
            let label="Radius  /  m";if sun{label="Angular radius  /  sin";}
            hud_text(hud_body,x,sy+65,label,STU_MUTED);
            stu_input_box(STU_LIGHT_SIZE,x+w-88,sy+51,88,28,hud_fixed(radius,65536,5),hud_mono);
        }
    }
    else{
        stu_slider(x,sy,w,"Metallic",13);stu_slider(x,sy+51+gap,w,"Roughness",14);
        stu_slider(x,sy+102+gap*2,w,"Emission",15);
        if link && load64(link+256)>=0{
            let line=sy+158+gap*2;
            hud_text(hud_small,x,line,"Speed",STU_MUTED);
            stu_input_box(STU_LINK_RATE,x+40,line-14,64,28,hud_fixed(load64(link+272),65536,2),hud_mono);
            hud_text(hud_small,x+w-141,line,"Offset  /  s",STU_MUTED);
            stu_input_box(STU_LINK_OFFSET,x+w-78,line-14,78,28,hud_fixed(load64(link+264),1000,3),hud_mono);
        }
    }
    return 1;
}
fn stu_camera_section(x,w,gap){
    hud_text(hud_title,x,175,"Camera rig",STU_INK);
    stu_property(x,205+gap,w,"Target  /  m",1);
    let y=275+gap*2;let half=(w-8)/2;
    hud_text(hud_body,x,y,"Orbit  /  deg",STU_MUTED);
    hud_text(hud_body,x+half+8,y,"Tilt  /  deg",STU_MUTED);
    stu_field_widget(4,x,y+29,half,0,0);stu_field_widget(5,x+half+8,y+29,half,0,0);
    y=y+72+gap;
    hud_text(hud_body,x,y,"Distance  /  m",STU_MUTED);stu_field_widget(6,x+w-106,y,106,0,0);
    y=y+36+gap;hud_rect(x,y,w,1,STU_RIM);
    hud_text(hud_title,x,y+26,"Lens",STU_INK);
    hud_text(hud_body,x,y+64,"Focal length  /  mm",STU_MUTED);stu_field_widget(7,x+w-90,y+64,90,0,0);
    let i=0;while i<5{
        let focal=stu_lens(i);let style=1;if focal==load64(stu_selected_pose()+56){style=3;}
        let left=x+i*(w+6)/5;
        stu_button(STU_LENS+i,left,y+94,x+(i+1)*(w+6)/5-left-6,29,hud_number(focal/1000),0,style);i=i+1;
    }
    if STU_OPTICS_ENABLED{
        hud_text(hud_body,x,y+145,"Roll  /  deg",STU_MUTED);stu_field_widget(8,x+w-90,y+145,90,0,0);
        hud_text(hud_body,x,y+180,"Focus  /  m",STU_MUTED);stu_field_widget(9,x+w-90,y+180,90,0,0);
        hud_text(hud_body,x,y+215,"Aperture  /  f",STU_MUTED);stu_field_widget(10,x+w-90,y+215,90,0,0);
        hud_text(hud_body,x,y+250,"Shutter  /  deg",STU_MUTED);stu_field_widget(11,x+w-90,y+250,90,0,0);
        stu_button(STU_RESET_VIEW,x,y+272,w,30,"Reset camera",STU_RESET_VIEW,1);
        if y+348<hud_h-36{
            hud_text(hud_small,x,y+330,"Zero focus follows the target.",STU_DIM);
            hud_text(hud_small,x,y+348,"Zero aperture selects a pinhole.",STU_DIM);
        }
        return 1;
    }
    stu_button(STU_RESET_VIEW,x,y+147,w,33,"Reset camera",STU_RESET_VIEW,1);
    hud_rect(x,y+191,w,1,STU_RIM);
    hud_text(hud_bold,x,y+211,"Navigation",STU_INK);
    hud_text(hud_body,x,y+237,"Right drag",STU_MUTED);hud_right(hud_body,x+w,y+237,"Orbit",STU_INK);
    hud_text(hud_body,x,y+261,"Middle drag",STU_MUTED);hud_right(hud_body,x+w,y+261,"Pan",STU_INK);
    hud_text(hud_body,x,y+285,"Mouse wheel",STU_MUTED);hud_right(hud_body,x+w,y+285,"Dolly",STU_INK);
    return 1;
}
fn stu_inspector(){
    let id=stu_selected(stu_s);let pose=stu_selected_pose();let kind=load64(pose);
    let x=stu_side+18;let w=hud_w-stu_side-36;let gap=label_clamp((hud_h-720)/14,0,10);
    hud_rect(stu_side,56,hud_w-stu_side,hud_h-84,STU_PANEL);
    hud_rect(stu_side,56,1,hud_h-84,STU_RIM);
    hud_text(hud_title,x,78,"Inspector",STU_INK);
    if id{
        if STU_OPTICS_ENABLED{stu_button(STU_FOCUS_PICK,x+w-124,63,58,30,"Focus",0,1);}
        stu_button(STU_DUPLICATE,x+w-62,63,30,30,0,STU_DUPLICATE,0);
        stu_button(STU_REMOVE,x+w-28,63,30,30,0,STU_REMOVE,0);
    }
    hud_rect(x,99,w,1,STU_RIM);let c=STU_FOCUS;if id{c=stu_as_rgb(pose);}
    stu_type_icon(kind,x+9,125,c);
    if stu_edit==STU_NAME{
        stu_input_box(STU_NAME,x+28,110,w-28,30,stu_name(stu_s,id),hud_bold);
    }else{
        hud_fit(hud_bold,x+29,125,w-64,stu_name(stu_s,id),STU_INK);
        if id{
            stu_icon(STU_ICON_EDIT,x+w-12,125,STU_DIM);
            stu_hit(STU_NAME,x+23,109,w-23,32);
        }
    }
    hud_rect(x,151,w,1,STU_RIM);
    if !id{return stu_camera_section(x,w,gap);}
    hud_text(hud_title,x,175,"Transform",STU_INK);
    let label="Position  /  m";let info=studio_light_info(stu_s,id);
    if info && load64(info+256)==2{label="Direction to sun";}
    stu_property(x,205+gap,w,label,1);
    if kind==3{return stu_color_section(x,272+gap*2,w,1,gap);}
    stu_property(x,267+gap*2,w,"Rotation  /  deg",4);
    if kind==4 || kind==1{
        let label="Uniform scale";if kind==1{label="Radius  /  m";}
        hud_text(hud_body,x,344+gap*3,label,STU_MUTED);
        stu_field_widget(7,x+w-100,344+gap*3,100,0,0);
    }else{stu_property(x,329+gap*3,w,"Half extents  /  m",7);}
    return stu_color_section(x,387+gap*4,w,0,gap);
}
