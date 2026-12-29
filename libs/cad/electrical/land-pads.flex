// An oval is a centerline with round ends. A rect is stored as the two
// opposite corners of a box. A drill has its own (possibly slotted) axis.
import "patterns.flex";

fn pc_land_axis(id,kind,net,mask,x,y,w,h,shape,drill) {
    let a=0;let b=0;let r=0;
    if m_eq(shape,"rect") {
        a=cg_v(x-(w+1)/2,y-(h+1)/2,0);b=cg_v(x+(w+1)/2,y+(h+1)/2,0);
    }else {
        r=(pc_min(w,h)+1)/2;let dx=pc_max(0,(w+1)/2-r);let dy=pc_max(0,(h+1)/2-r);
        a=cg_v(x-dx,y-dy,0);b=cg_v(x+dx,y+dy,0);
    }
    let item=pc_item(id,kind,net,mask,a,b,r,drill);
    if m_eq(shape,"rect") {cg_j_int(item,"rect",1);}
    return item;
}
fn pc_land_pad(part,pin,net,at,side,land,all) {
    let x=load64(at);let y=load64(at+8);let w=load64(land+16);let h=load64(land+24);
    let dx=load64(land+32);let dy=load64(land+40);let drill=pc_min(dx,dy);
    let number=load64(land+56);let shape=load64(land+48);
    if j_integer(part,"rotation")%180 {let tmp=w;w=h;h=tmp;tmp=dx;dx=dy;dy=tmp;}
    let mask=1;if side<0 {mask=2;}if drill {mask=all;}
    if !m_len(number) {
        mask=0;
        if m_len(net) {return cg_fail("An unplated mounting hole cannot be connected to a net");}
    }
    let id=m_cat(j_string(part,"ref"),m_cat("-",pin));
    let pad=pc_land_axis(id,"pad",net,mask,x,y,w,h,shape,drill);
    cg_j_text(pad,"pad_number",number);cg_j_text(pad,"shape",shape);
    cg_j_int(pad,"width",w);cg_j_int(pad,"height",h);
    if drill {
        let kind="pad";if !mask {kind="mount";cg_j_int(pad,"npth",1);}
        let bore=pc_land_axis(id,kind,net,mask,x,y,dx,dy,"oval",drill);
        cg_j_text(bore,"ref",j_string(part,"ref"));
        // NPTH openings can be wider than the machined hole. Keep the
        // physical drill separate from the authored copper exclusion.
        if !mask {j_add(bore,"opening",pc_land_axis(id,"mount","",3,x,y,w,h,shape,0));}
        cg_j_int(bore,"ring_um",pc_min(w-dx,h-dy)/2);cg_j_int(bore,"footprint_hole",1);
        j_add(pad,"bore",bore);cg_j_int(pad,"drill_x",dx);cg_j_int(pad,"drill_y",dy);
    }
    return pad;
}
fn pc_pad_bore(pad) {
    let hole=j_get(pad,"bore");if hole {return hole;}
    return pad;
}
