import "actions.flex";

// Mouse button numbers and scancodes are SDL's physical codes. Input is kept
// independent of the window adapter so tests drive exactly the same handlers.
fn stu_cancel_drag(){
    stu_cancel(stu_s);stu_drag=0;stu_down_id=0;stu_drag_button=0;stu_dirty=1;return 1;
}
fn stu_start_drag(a,id){
    stu_drag=a;stu_drag_id=id;stu_drag_moved=0;stu_drag_axis=0;
    stu_drag_x=stu_mx;stu_drag_y=stu_my;
    bytes_copy(stu_origin,stu_pose(stu_s,id),128);
    stu_compute_basis(stu_pose(stu_s,0));store64(stu_s+16,0);
    if a!=STU_SCRUB && a!=STU_PICK{stu_begin(stu_s);}return 1;
}
fn stu_near_key(x,id){
    let best=0;let distance=8;let i=0;
    while i<stu_nkeys(stu_s){
        let key=stu_key(stu_s,i);
        if id<0 || load64(key)==id{
            let d=label_abs(x-stu_ticks_x(load64(key+8)));
            if d<distance{distance=d;best=key;}
        }
        i=i+1;
    }return best;
}
fn stu_press_time(x,y){
    let id=stu_selected(stu_s);let key=0;let lane=y-stu_timeline;
    if lane>=84 && lane<119{key=stu_near_key(x,id);}
    if lane>=122{key=stu_near_key(x,-1);}
    if key{
        store64(stu_s+16,0);studio_seek(stu_s,load64(key+8));
        if lane<119{return stu_start_drag(STU_RETIME,id);}
        return stu_start_drag(STU_SCRUB,id);
    }
    stu_start_drag(STU_SCRUB,id);return studio_seek(stu_s,stu_time_at(x));
}
fn stu_change_slider(a,x){
    let field=a-STU_SLIDER;
    let n=label_round(label_clamp(x-stu_drag_value,0,stu_drag_width)*stu_slider_max(field),stu_drag_width);
    return stu_value(stu_s,stu_drag_id,field,n);
}
fn stu_press(x,y,button,clicks,mods){
    if stu_drag || stu_down_id{return 0;}
    stu_mx=x;stu_my=y;stu_dirty=1;
    let hit=stu_hit_at(x,y);let a=0;if hit{a=load64(hit);}stu_hot=a;
    if stu_modal && a!=STU_CANCEL && a!=STU_DISCARD && a!=STU_SAVE_EXIT{return 0;}
    if stu_edit{
        if stu_edit==a{return 0;}
        if !stu_submit(){return 0;}
    }
    if !a || (a!=STU_VIEW && button!=1){return 0;}
    stu_drag_button=button;stu_down_id=a;
    let id=stu_selected(stu_s);
    if a==STU_VIEW{
        if button==2 || (mods&3 && button==3){return stu_start_drag(STU_PAN,0);}
        if button==3 || (mods&768){return stu_start_drag(STU_ORBIT,0);}
        if button!=1{return 0;}
        let picked=stu_pick(x,y);
        if !picked{return stu_start_drag(STU_ORBIT,0);}
        stu_select(picked);
        if clicks>1{stu_down_id=0;return stu_action(STU_FRAME);}
        if stu_tool && (load64(stu_selected_pose())!=3 || stu_tool==1){return stu_start_drag(STU_TRANSFORM,picked);}
        return stu_start_drag(STU_PICK,picked);
    }
    if a>STU_HANDLE && a<=STU_HANDLE+3 && id{
        stu_start_drag(STU_TRANSFORM,id);stu_drag_axis=a-STU_HANDLE;return 1;
    }
    if a==STU_SCRUB{return stu_press_time(x,y);}
    if a>STU_FIELD && a<STU_FIELD+16{
        stu_start_drag(a,id);stu_drag_value=load64(stu_origin+(a-STU_FIELD)*8);return 1;
    }
    if a>STU_SLIDER && a<STU_SLIDER+16{
        stu_start_drag(a,id);stu_drag_value=load64(hit+8);stu_drag_width=load64(hit+24)-1;
        stu_change_slider(a,x);return 1;
    }
    if a>=STU_ROW && a<=STU_ROW+STU_OBJECTS && clicks>1{
        stu_select(a-STU_ROW);stu_down_id=0;return stu_action(STU_FRAME);
    }
    return 1;
}
fn stu_transform(dx,dy,slow){
    let id=stu_drag_id;let p=stu_pose(stu_s,id);let axis=stu_drag_axis;
    bytes_copy(p,stu_origin,128);
    if stu_tool==1 && !axis{return stu_move_view(id,dx/slow,dy/slow);}
    let distance=dx-dy;
    if axis{
        let rx=load64(stu_basis+(axis-1)*8);let uy=load64(stu_basis+24+(axis-1)*8);
        let norm=rx*rx+uy*uy;
        if norm>40000000000{distance=label_round((dx*rx-dy*uy)*1000000,norm);}
        else{distance=dy-dx;}
    }
    if stu_tool==1{
        let n=load64(p+axis*8)+distance*stu_units_per_px(id)/slow;
        store64(p+axis*8,stu_bounded(id,axis,n));
    }else if stu_tool==2{
        if !axis{axis=2;}
        let field=axis+3;
        let n=load64(p+field*8)+distance*8727/slow;
        store64(p+field*8,stu_bounded(id,field,n));
    }else if stu_tool==3{
        let j=1;while j<=3{
            if !axis || axis==j || load64(p)==1 || load64(p)==4{
                let base=load64(p+48+j*8);
                let value=base+label_round(base*distance,120*slow);
                store64(p+48+j*8,stu_bounded(id,6+j,value));
            }
            j=j+1;
        }
    }
    return stu_apply(stu_s,id);
}
fn stu_motion(x,y,mods){
    stu_mx=x;stu_my=y;
    let a=stu_action_at(x,y);
    if a!=stu_hot{stu_hot=a;stu_dirty=1;}
    if !stu_drag{return 0;}
    let dx=label_clamp(x-stu_drag_x,-16384,16384);let dy=label_clamp(y-stu_drag_y,-16384,16384);
    if !stu_drag_moved && label_abs(dx)+label_abs(dy)<3{return 0;}
    stu_drag_moved=1;stu_dirty=1;let slow=1;if mods&3{slow=10;}
    if stu_drag==STU_PICK{return 0;}
    if stu_drag==STU_SCRUB{return studio_seek(stu_s,stu_time_at(x));}
    if stu_drag==STU_RETIME{return stu_retime(stu_s,stu_time_at(x));}
    if stu_drag==STU_PAN{return stu_move_view(0,-dx/slow,-dy/slow);}
    if stu_drag==STU_ORBIT{
        let p=stu_pose(stu_s,0);
        store64(p+32,stu_bounded(0,4,load64(stu_origin+32)-dx*300/slow));
        store64(p+40,stu_bounded(0,5,load64(stu_origin+40)+dy*300/slow));
        return stu_apply(stu_s,0);
    }
    if stu_drag==STU_TRANSFORM{return stu_transform(dx,dy,slow);}
    if stu_drag>STU_SLIDER && stu_drag<STU_SLIDER+16{return stu_change_slider(stu_drag,x);}
    if stu_drag>STU_FIELD && stu_drag<STU_FIELD+16{
        let field=stu_drag-STU_FIELD;
        let value=stu_drag_value+(dx-dy)*stu_field_step(stu_drag_id,field)/slow;
        return stu_value(stu_s,stu_drag_id,field,value);
    }
    return 0;
}
fn stu_release_button(x,y,button,mods){
    if button!=stu_drag_button{return 0;}
    let a=stu_down_id;stu_down_id=0;stu_drag_button=0;stu_dirty=1;
    if stu_drag{
        stu_motion(x,y,mods);let drag=stu_drag;stu_drag=0;
        if stu_commit(stu_s){
            if drag==STU_RETIME{stu_note(stu_s,"Key moved");}
            else if drag==STU_ORBIT || drag==STU_PAN{stu_note(stu_s,"Camera adjusted");}
            else{stu_note(stu_s,"Value updated");}
        }
        if !stu_drag_moved{
            if drag>STU_FIELD && drag<STU_FIELD+16{return stu_start_entry(drag);}
            if drag==STU_ORBIT && button==1 && !(mods&768){return stu_select(0);}
        }
        return 1;
    }
    if a && a==stu_action_at(x,y){return stu_action(a);}return 0;
}
fn stu_wheel(x,y,amount,mods){
    if stu_edit || stu_drag || stu_modal || !amount{return 0;}
    amount=label_clamp(amount,-20,20);let a=stu_action_at(x,y);stu_dirty=1;
    if x<stu_vx && y>=160 && y<stu_timeline-76{
        stu_scroll=label_clamp(stu_scroll-amount,0,stu_scroll_max());return 1;
    }
    if a==STU_SCRUB{return stu_step(stu_s,amount);}
    if a>STU_FIELD && a<STU_FIELD+16{
        let id=stu_selected(stu_s);let field=a-STU_FIELD;
        let n=load64(stu_selected_pose()+field*8);let step=stu_field_step(id,field);
        if mods&3{step=label_max(1,step/10);}
        stu_begin(stu_s);stu_value(stu_s,id,field,n+amount*step);return stu_commit(stu_s);
    }
    if x<stu_vx || x>=stu_side || y<stu_vy || y>=stu_timeline{return 0;}
    let cam=stu_pose(stu_s,0);let distance=load64(cam+48);
    let factor=10;if mods&3{factor=50;}
    while amount>0{distance=distance*factor/(factor+1);amount=amount-1;}
    while amount<0{distance=distance*(factor+1)/factor;amount=amount+1;}
    stu_begin(stu_s);stu_value(stu_s,0,6,distance);
    if stu_commit(stu_s){stu_note(stu_s,"Camera adjusted");return 1;}return 0;
}
fn stu_key_down(code,mods,repeat){
    stu_dirty=1;let shift=mods&3;let ctrl=mods&192;
    if stu_modal{
        if code==41 || (code==58 && stu_modal==1){return stu_action(STU_CANCEL);}
        if ctrl && code==22 && stu_modal==2{return stu_action(STU_SAVE_EXIT);}
        return 0;
    }
    if stu_edit{
        if code==41{stu_edit=0;stu_note(stu_s,"Entry cancelled");return 1;}
        if code==40 || code==88 || code==43{return stu_submit();}
        if ctrl && code==4{stu_replace=1;return 1;}
        if ctrl && code==22{return stu_action(STU_SAVE);}
        if code==42 || code==76{
            let n=label_len(stu_input);
            if stu_replace || code==76{n=0;}else if n{n=n-1;}
            store8(stu_input+n,0);stu_replace=0;return 1;
        }return 0;
    }
    if stu_drag || stu_down_id{
        if code==41{return stu_cancel_drag();}
        if stu_drag==STU_TRANSFORM && code>=27 && code<=29 && !repeat{
            let axis=code-26;if stu_drag_axis==axis{axis=0;}stu_drag_axis=axis;
            return stu_motion(stu_mx,stu_my,mods);
        }return 0;
    }
    if code==79{return stu_action(STU_NEXT);}if code==80{return stu_action(STU_PREV);}
    if repeat{return 0;}
    if ctrl{
        if code==22{return stu_action(STU_SAVE);}
        if code==18 || code==15{return stu_action(STU_RELOAD);}
        if code==29 && !shift{return stu_action(STU_UNDO);}
        if code==28 || code==29{return stu_action(STU_REDO);}
        if code==7{return stu_action(STU_DUPLICATE);}
        if code==20{return stu_request_close();}
        if code==74{return stu_action(STU_FIRST);}
        return 0;
    }
    if STU_TRACE_ENABLED{
        if code==19{return stu_action(STU_TRACE);}
        if code==69 || (code==41 && load64(stu_s+120)){return stu_action(STU_RENDER);}
    }
    if code==41{return stu_request_close();}
    if code==58{return stu_action(STU_HELP);}if code==59{return stu_action(STU_NAME);}
    if code==44{return stu_action(STU_PLAY);}if code==15{return stu_action(STU_LOOP);}
    if code==47{return stu_action(STU_PREV_KEY);}if code==48{return stu_action(STU_NEXT_KEY);}
    if code==74{return stu_action(STU_RESET_VIEW);}if code==77{return stu_action(STU_LAST);}
    if code==9{return stu_action(STU_FRAME);}if code==6{return stu_action(STU_CAMERA);}
    if STU_OPTICS_ENABLED && code==7{return stu_action(STU_FOCUS_PICK);}
    if code==5{return stu_action(STU_WORLD);}if code==11{return stu_action(STU_QUALITY);}
    if code==14{if shift{return stu_action(STU_ERASE);}return stu_action(STU_PUT);}
    if code==76 || code==42{return stu_action(STU_REMOVE);}
    if code>=30 && code<=32+STU_MESH_ENABLED{return stu_action(STU_ADD+code-29);}
    if code==20{return stu_action(STU_TOOL);}if code==26{return stu_action(STU_TOOL+1);}
    if code==8{return stu_action(STU_TOOL+2);}if code==21{return stu_action(STU_TOOL+3);}
    if code==43 || code==81 || code==82{
        let n=studio_count(stu_s)+1;let step=1;
        if code==82 || (code==43 && shift){step=-1;}
        return stu_select((stu_selected(stu_s)+n+step)%n);
    }
    return 0;
}
