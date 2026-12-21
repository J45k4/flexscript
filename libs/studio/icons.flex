import "controls.flex";

global STU_ICON_CLOSE=601;
global STU_ICON_PAUSE=602;
global STU_ICON_EDIT=603;
global STU_ICON_FILE=604;
global STU_ICON_RESET=605;
global STU_ICON_WORLD=607;
global STU_ICON_TRACKS=609;
global STU_ICON_CLOCK=610;
global STU_ICON_CHECK=611;

fn stu_logo(x,y){
    hud_disc(x,y,9,STU_FOCUS);hud_disc(x+2,y-2,5,STU_PANEL);
    let angle=0;let a=x+14;let b=y-7;
    while angle<360000{
        angle=angle+10000;let u=fixed3_cos(angle);let v=fixed3_sin(angle);
        let px=x+label_round(14*u+3*v,1000000);let py=y+label_round(-7*u+6*v,1000000);
        hud_line(a,b,px,py,STU_FOCUS);a=px;b=py;
    }
    hud_disc(x+12,y-9,2,STU_INK);return 1;
}
fn stu_box_icon(x,y,c){
    hud_line(x-7,y-4,x,y-8,c);hud_line(x,y-8,x+7,y-4,c);
    hud_line(x-7,y-4,x,y,c);hud_line(x,y,x+7,y-4,c);
    hud_line(x-7,y-4,x-7,y+4,c);hud_line(x+7,y-4,x+7,y+4,c);
    hud_line(x-7,y+4,x,y+8,c);hud_line(x,y+8,x+7,y+4,c);
    return hud_line(x,y,x,y+8,c);
}
fn stu_sphere_icon(x,y,c){
    hud_ring(x,y,8,3,c);hud_line(x-6,y-2,x-3,y-1,c);
    hud_line(x-3,y-1,x+2,y-1,c);hud_line(x+2,y-1,x+6,y-3,c);
    hud_line(x,y-7,x+3,y-2,c);hud_line(x+3,y-2,x+3,y+3,c);
    hud_line(x+3,y+3,x,y+7,c);return 1;
}
fn stu_bulb_icon(x,y,c){
    hud_ring(x,y,5,3,c);
    let i=0;while i<8{
        let dx=fixed3_cos(i*45000);let dy=fixed3_sin(i*45000);
        hud_line(x+label_round(7*dx,1000000),y+label_round(7*dy,1000000),
                 x+label_round(9*dx,1000000),y+label_round(9*dy,1000000),c);i=i+1;
    }return 1;
}
fn stu_camera_icon(x,y,c){
    hud_line(x-8,y-5,x+2,y-5,c);hud_line(x-8,y+5,x+2,y+5,c);
    hud_line(x-8,y-5,x-8,y+5,c);hud_line(x+2,y-5,x+2,y+5,c);
    hud_line(x+2,y-2,x+7,y-5,c);hud_line(x+2,y+2,x+7,y+5,c);
    return hud_line(x+7,y-5,x+7,y+5,c);
}
fn stu_type_icon(kind,x,y,c){
    if kind==4{
        hud_line(x-9,y+6,x,y-8,c);hud_line(x,y-8,x+9,y+6,c);
        hud_line(x+9,y+6,x,y+2,c);hud_line(x,y+2,x-9,y+6,c);
        return hud_line(x,y-8,x,y+2,c);
    }
    if kind==1{return stu_sphere_icon(x,y,c);}
    if kind==2{return stu_box_icon(x,y,c);}
    if kind==3{return stu_bulb_icon(x,y,c);}return stu_camera_icon(x,y,c);
}
fn stu_icon(k,x,y,c){
    if k==STU_CAMERA{return stu_camera_icon(x,y,c);}
    if k>STU_ADD && k<=STU_ADD+3+STU_MESH_ENABLED{return stu_type_icon(k-STU_ADD,x,y,c);}
    if k==STU_ICON_CLOSE{hud_line(x-5,y-5,x+5,y+5,c);return hud_line(x-5,y+5,x+5,y-5,c);}
    if k==STU_ICON_CHECK{hud_line(x-6,y,x-2,y+4,c);return hud_line(x-2,y+4,x+6,y-5,c);}
    if k==STU_HELP{hud_ring(x,y,8,3,c);return hud_center(hud_small,x,y,"?",c);}
    if k==STU_ICON_CLOCK{hud_ring(x,y,8,3,c);hud_line(x,y-5,x,y,c);return hud_line(x,y,x+3,y+2,c);}
    if k==STU_ICON_WORLD{
        hud_ring(x,y,8,3,c);hud_line(x-7,y,x+7,y,c);
        hud_line(x-3,y-6,x-3,y+6,c);return hud_line(x+3,y-6,x+3,y+6,c);
    }
    if k==STU_ICON_TRACKS{
        hud_rect(x-7,y-5,15,1,c);hud_rect(x-7,y,15,1,c);hud_rect(x-7,y+5,15,1,c);
        hud_diamond(x-3,y-5,2,c);hud_diamond(x+4,y,2,c);return hud_diamond(x,y+5,2,c);
    }
    if k==STU_ICON_EDIT{
        hud_line(x-6,y+3,x+4,y-7,c);hud_line(x-3,y+6,x+7,y-4,c);
        hud_line(x+4,y-7,x+7,y-4,c);hud_line(x-6,y+3,x-6,y+6,c);
        return hud_line(x-6,y+6,x-3,y+6,c);
    }
    if k==STU_DUPLICATE || k==STU_ICON_FILE || k==STU_SAVE{
        let dx=0;let dy=0;if k==STU_DUPLICATE{dx=2;dy=2;}
        hud_rect(x-6+dx,y-7+dy,1,14-dy,c);hud_rect(x+6,y-4+dy,1,11-dy,c);
        hud_rect(x-6+dx,y-7+dy,10-dx,1,c);hud_line(x+3,y-7+dy,x+6,y-4+dy,c);
        hud_rect(x-6+dx,y+6,13-dx,1,c);
        if k==STU_SAVE{
            hud_rect(x-3,y+1,7,1,c);hud_rect(x-3,y+1,1,5,c);hud_rect(x+3,y+1,1,5,c);
            hud_rect(x-3,y-6,1,4,c);hud_rect(x-3,y-3,6,1,c);hud_rect(x+2,y-6,1,4,c);
        }else if k==STU_DUPLICATE{
            hud_rect(x-7,y-8,1,12,c);hud_rect(x-7,y-8,9,1,c);
        }else{hud_rect(x-3,y,7,1,c);hud_rect(x-3,y+3,5,1,c);}return 1;
    }
    if k==STU_UNDO || k==STU_REDO{
        let d=1;if k==STU_REDO{d=-1;}
        hud_line(x-7*d,y-3,x+2*d,y-3,c);hud_line(x+2*d,y-3,x+6*d,y,c);
        hud_line(x+6*d,y,x+6*d,y+3,c);hud_line(x+6*d,y+3,x+3*d,y+6,c);
        hud_line(x-7*d,y-3,x-3*d,y-7,c);return hud_line(x-7*d,y-3,x-3*d,y+1,c);
    }
    if k==STU_RELOAD || k==STU_RESET_VIEW || k==STU_ICON_RESET{
        hud_line(x-5,y-4,x-1,y-7,c);hud_line(x-1,y-7,x+4,y-6,c);
        hud_line(x+4,y-6,x+7,y-1,c);hud_line(x+7,y-1,x+6,y+3,c);
        hud_line(x+6,y+3,x+2,y+6,c);hud_line(x+2,y+6,x-3,y+6,c);
        hud_line(x-3,y+6,x-6,y+3,c);
        hud_line(x-6,y-7,x-6,y-2,c);return hud_line(x-6,y-2,x-1,y-2,c);
    }
    if k==STU_REMOVE{
        hud_rect(x-7,y-5,15,1,c);hud_rect(x-3,y-7,7,1,c);
        hud_line(x-5,y-4,x-4,y+7,c);hud_line(x+5,y-4,x+4,y+7,c);
        hud_rect(x-4,y+7,9,1,c);hud_rect(x-2,y-2,1,7,c);return hud_rect(x+2,y-2,1,7,c);
    }
    if k==STU_TOOL{
        hud_line(x-5,y-7,x+7,y-1,c);hud_line(x-5,y-7,x-2,y+7,c);
        hud_line(x-2,y+7,x+1,y+1,c);hud_line(x+1,y+1,x+7,y-1,c);
        return hud_line(x+1,y+1,x+6,y+6,c);
    }
    if k==STU_TOOL+1{
        hud_rect(x-8,y,17,1,c);hud_rect(x,y-8,1,17,c);
        let d=-1;while d<=1{
            hud_line(x+8*d,y,x+5*d,y-3,c);hud_line(x+8*d,y,x+5*d,y+3,c);
            hud_line(x,y+8*d,x-3,y+5*d,c);hud_line(x,y+8*d,x+3,y+5*d,c);d=d+2;
        }return 1;
    }
    if k==STU_TOOL+2{
        stu_icon(STU_ICON_RESET,x,y,c);return hud_disc(x,y,2,c);
    }
    if k==STU_TOOL+3{
        hud_rect(x-7,y+1,7,7,c);hud_line(x-1,y+1,x+7,y-7,c);
        hud_rect(x+1,y-7,7,1,c);return hud_rect(x+7,y-7,1,7,c);
    }
    if k==STU_FRAME{
        let d=-1;while d<=1{
            hud_rect(x-7,y+7*d,5,1,c);hud_rect(x+3,y+7*d,5,1,c);
            hud_rect(x+7*d,y-7,1,5,c);hud_rect(x+7*d,y+3,1,5,c);d=d+2;
        }return hud_ring(x,y,3,2,c);
    }
    if k==STU_PLAY{return hud_triangle(x,y,1,c);}
    if k==STU_ICON_PAUSE{hud_rect(x-5,y-6,4,13,c);return hud_rect(x+2,y-6,4,13,c);}
    if k==STU_PREV || k==STU_NEXT || k==STU_PREV_KEY || k==STU_NEXT_KEY{
        let d=1;if k==STU_PREV || k==STU_PREV_KEY{d=-1;}
        hud_rect(x-5*d,y-6,2,13,c);
        if k==STU_PREV_KEY || k==STU_NEXT_KEY{return hud_diamond(x+2*d,y,5,c);}
        hud_line(x+5*d,y,x-d,y-5,c);return hud_line(x+5*d,y,x-d,y+5,c);
    }
    if k==STU_LOOP{
        hud_rect(x-6,y-4,12,1,c);hud_rect(x-5,y+4,12,1,c);
        hud_rect(x-7,y-3,1,4,c);hud_rect(x+7,y,1,4,c);
        hud_line(x+6,y-4,x+3,y-7,c);hud_line(x+6,y-4,x+3,y-1,c);
        hud_line(x-6,y+4,x-3,y+1,c);return hud_line(x-6,y+4,x-3,y+7,c);
    }
    if k==STU_PUT || k==STU_ERASE{
        hud_line(x-7,y,x,y-7,c);hud_line(x,y-7,x+7,y,c);
        hud_line(x-7,y,x,y+7,c);hud_line(x,y+7,x+7,y,c);
        hud_rect(x-3,y,7,1,c);
        if k==STU_PUT{hud_rect(x,y-3,1,7,c);}return 1;
    }
    return 0;
}

// Style: 0 toolbar, 1 neutral, 2 primary, 3 selected, 4 destructive, 5 key.
fn stu_button(a,x,y,w,h,label,icon,style){
    let bg=0;let fg=STU_MUTED;
    if style==1{bg=STU_BUTTON;fg=STU_INK;}
    if style==2{bg=STU_FOCUS;fg=STU_DARK;}
    if style==3{bg=STU_FOCUS_BG;fg=STU_FOCUS;}
    if style==4{bg=0x422933;fg=STU_RED;}
    if style==5{bg=0x433529;fg=STU_KEY;}
    if !a{fg=0x596474;}
    if stu_hover(a){
        if style==2{bg=0x91f5d6;}
        else if style==4{bg=0x593441;}
        else if style==3{bg=0x2a504a;}
        else if style==5{bg=0x543d2b;}
        else{bg=STU_HOVER;fg=STU_INK;}
    }
    if bg{hud_panel(x,y,w,h,6,bg);}
    let width=0;if label{width=hud_width(hud_bold,label);}
    if icon{width=width+16;if label{width=width+7;}}
    let left=x+(w-width)/2;
    if icon{stu_icon(icon,left+8,y+h/2,fg);left=left+23;}
    if label{hud_text(hud_bold,left,y+h/2,label,fg);}
    return stu_hit(a,x,y,w,h);
}
