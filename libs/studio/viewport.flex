import "icons.flex";

// The callback owns the rendering policy. Both images always use the same
// top-left origin, extent and pixel mapping, including half-resolution mode.
fn stu_pick(x,y){
    x=x-stu_vx;y=y-stu_vy;
    if !stu_preview_ok || x<0 || y<0 || x>=stu_vw || y>=stu_vh{return 0;}
    let id=load64(stu_ids+((y*stu_ph/stu_vh)*stu_pw+x*stu_pw/stu_vw)*8);
    if id<=0 || id>studio_count(stu_s){return 0;}return id;
}
fn stu_blit_view(){
    let y=0;while y<stu_vh{
        let src=stu_preview+(y*stu_ph/stu_vh)*stu_pw*4;
        let dst=hud_pixels+((y+stu_vy)*hud_w+stu_vx)*4;
        if stu_pw==stu_vw{bytes_copy(dst,src,stu_vw*4);}
        else{
            let x=0;while x<stu_vw{
                bytes_store32(dst+x*4,bytes_load32(src+(x*stu_pw/stu_vw)*4));x=x+1;
            }
        }y=y+1;
    }return 1;
}
fn stu_outline(){
    stu_selection_visible=0;let id=stu_selected(stu_s);if !id{return 0;}
    let left=stu_pw;let right=-1;let top=stu_ph;let bottom=-1;
    let y=0;let p=stu_ids;
    while y<stu_ph{
        let x=0;while x<stu_pw{
            if load64(p)==id{
                if x<left{left=x;}if x>right{right=x;}if y<top{top=y;}bottom=y;
                if !x || !y || x==stu_pw-1 || y==stu_ph-1 || load64(p-8)!=id || load64(p+8)!=id ||
                   load64(p-stu_pw*8)!=id || load64(p+stu_pw*8)!=id{
                    let px=stu_vx+x*stu_vw/stu_pw;let py=stu_vy+y*stu_vh/stu_ph;
                    let w=1+((x+1)*stu_vw/stu_pw)-(x*stu_vw/stu_pw);
                    let h=1+((y+1)*stu_vh/stu_ph)-(y*stu_vh/stu_ph);
                    hud_rect(px-1,py-1,w,h,STU_FOCUS);
                }
            }
            x=x+1;p=p+8;
        }y=y+1;
    }
    if right<0{return 0;}
    stu_pivot_x=stu_vx+(left+right+1)*stu_vw/(2*stu_pw);
    stu_pivot_y=stu_vy+(top+bottom+1)*stu_vh/(2*stu_ph);
    stu_selection_visible=1;return 1;
}
fn stu_axes(cx,cy,interactive){
    let scale=24;if interactive{scale=70;}
    let i=0;while i<3{
        let dx=label_round(load64(stu_basis+i*8)*scale,1000000);
        let dy=label_round(-load64(stu_basis+24+i*8)*scale,1000000);
        // Keep the depth handle reachable even in an exact front/top view.
        if dx*dx+dy*dy<256{
            dx=-15;dy=15;if interactive{dx=-25;dy=25;}
        }
        let x=cx+dx;let y=cy+dy;let c=stu_axis_color(i);
        if dx*dx+dy*dy>=64{
            hud_line(cx,cy,x,y,c);
            if interactive{
                hud_line(cx+1,cy+1,x+1,y+1,c);
                if stu_hover(STU_HANDLE+1+i){hud_disc(x,y,13,STU_INK);}
                if stu_tool==3{hud_panel(x-9,y-9,19,19,3,c);}
                else{hud_disc(x,y,10,c);}
                hud_center(hud_small,x,y,stu_axis_label(i),STU_WELL);
                if x>=stu_vx+9 && x<stu_vx+stu_vw-9 && y>=stu_vy+9 && y<stu_vy+stu_vh-9{
                    stu_hit(STU_HANDLE+1+i,x-11,y-11,23,23);
                }
            }else{
                hud_disc(x,y,8,c);hud_center(hud_small,x,y,stu_axis_label(i),STU_WELL);
            }
        }
        i=i+1;
    }
    hud_disc(cx,cy,4,STU_BAR);hud_ring(cx,cy,4,3,STU_INK);return 1;
}
// Never spin when a host cannot advance, a modal owns input or the view
// has converged. The SDL loop still polls input between individual samples.
fn stu_refining(){
    if !STU_TRACE_ENABLED || !stu_preview_ok || stu_modal{return 0;}
    if load64(stu_s+192){return 1;}
    if load64(stu_s+112) || (!load64(stu_s+88) && !load64(stu_s+120)){return 0;}
    return load64(stu_s+104)>0 && load64(stu_s+104)<load64(stu_s+96);
}
fn stu_viewport(){
    stu_hit(STU_VIEW,stu_vx,stu_vy,stu_vw,stu_vh);hud_clip(stu_vx,stu_vy,stu_vw,stu_vh);
    stu_pw=stu_vw;stu_ph=stu_vh;
    if stu_pw>960{stu_ph=stu_ph*960/stu_pw;stu_pw=960;}
    if stu_ph>600{stu_pw=stu_pw*600/stu_ph;stu_ph=600;}
    if stu_half{stu_pw=stu_pw/2;stu_ph=stu_ph/2;}
    stu_selection_visible=0;
    store64(stu_s+112,stu_playing(stu_s) || (stu_drag && stu_drag!=STU_PICK));
    store64(stu_s+192,0);
    stu_preview_ok=orbit_preview(stu_context,stu_s,stu_preview,stu_ids,stu_pw,stu_ph)==1;
    let cx=stu_vx+stu_vw/2;let cy=stu_vy+stu_vh/2;
    if !stu_preview_ok{
        hud_rect(stu_vx,stu_vy,stu_vw,stu_vh,STU_BG);
        hud_center(hud_title,cx,cy-12,"Preview unavailable",STU_RED);
        hud_center(hud_body,cx,cy+15,"Your scene is still editable. Save to keep your work.",STU_MUTED);
        hud_unclip();return 0;
    }
    stu_blit_view();stu_compute_basis(stu_pose(stu_s,0));stu_outline();
    if stu_tool && stu_selection_visible && !stu_playing(stu_s) && (stu_tool==1 || load64(stu_selected_pose())!=3){
        stu_axes(stu_pivot_x,stu_pivot_y,1);
    }
    stu_axes(stu_side-50,stu_vy+54,0);
    hud_unclip();return 1;
}
fn stu_tool_label(index){
    if index==1{return "Move";}if index==2{return "Rotate";}
    if index==3{return "Scale";}return "Select";
}
fn stu_toolbar(){
    let left=stu_vx+12;let y=62;
    hud_rect(stu_vx,56,stu_vw,44,STU_BAR);
    let i=0;while i<4{
        let style=0;if stu_tool==i{style=3;}
        stu_button(STU_TOOL+i,left+34*i,y,32,31,0,STU_TOOL+i,style);i=i+1;
    }
    if stu_vw>530 && (!STU_TRACE_ENABLED || stu_vw>712){
        hud_rect(left+148,68,1,18,STU_RIM);
        hud_text(hud_bold,left+164,77,stu_tool_label(stu_tool),STU_MUTED);
    }
    let right=stu_side-12;
    stu_button(STU_RESET_VIEW,right-32,y,32,31,0,STU_RESET_VIEW,0);
    stu_button(STU_FRAME,right-66,y,32,31,0,STU_FRAME,0);
    hud_rect(right-79,68,1,18,STU_RIM);
    let quality="Full";if stu_half{quality="Half";}
    stu_button(STU_QUALITY,right-141,y+2,49,27,quality,0,1);
    let lens=hud_join(hud_fixed(load64(stu_pose(stu_s,0)+56),1000,1)," mm");
    let mode_x=right-147;
    if !STU_TRACE_ENABLED || stu_vw>=600{
        stu_button(STU_CAMERA,right-249,y,102,31,lens,STU_CAMERA,0);mode_x=right-255;
    }
    if STU_TRACE_ENABLED{
        let label="Raster";let style=1;let progress=load64(stu_s+104);
        if load64(stu_s+88) || load64(stu_s+120){
            label="Path trace";style=3;
            if load64(stu_s+112){label="Raster in motion";}
            else if progress{
                let phase="Path   ";if load64(stu_s+120){phase="Still   ";style=5;}
                label=hud_join(phase,hud_join(hud_number(progress),hud_join(" / ",hud_number(load64(stu_s+96)))));
            }
        }
        stu_button(STU_TRACE,mode_x-149,y+2,149,27,label,0,style);
    }
    hud_rect(stu_vx,99,stu_vw,1,STU_RIM);return 1;
}
