import "geometry.flex";
fn pc_rect_intersects(a,b,gap) {
    return (load64(a+32)&load64(b+32)) && load64(a)<load64(b+16)+gap && load64(a+16)+gap>load64(b)
        && load64(a+8)<load64(b+24)+gap && load64(a+24)+gap>load64(b+8);
}
fn pc_rect_shape(box,item,gap) {
    return (load64(box+32)&j_integer(item,"layers")) && pc_shape_touches_rect(item,
        load64(box)-gap,load64(box+8)-gap,load64(box+16)+gap,load64(box+24)+gap);
}
fn pc_rect_outside(board,box,gap) {
    let x=load64(box)-gap;let y=load64(box+8)-gap;let r=load64(box+16)+gap;let t=load64(box+24)+gap;
    if x<0 || y<0 || r>j_integer(board,"width") || t>j_integer(board,"height") {return 1;}
    let outline=j_integer(board,"outline_ring");
    if !outline {return 0;}
    let a=cg_v(x*1000,y*1000,0);let b=cg_v(r*1000,y*1000,0);
    let c=cg_v(r*1000,t*1000,0);let d=cg_v(x*1000,t*1000,0);
    if !cb_contains(outline,a) || !cb_contains(outline,b) || !cb_contains(outline,c) || !cb_contains(outline,d) {return 1;}
    let i=0;
    while i<cg_count(outline) {
        let p=cg_at(outline,i);let q=cg_at(outline,(i+1)%cg_count(outline));
        if cs_intersects(a,b,p,q) || cs_intersects(b,c,p,q) || cs_intersects(c,d,p,q) || cs_intersects(d,a,p,q) {return 1;}
        i=i+1;
    }
    return 0;
}
fn pc_keepout_row(grid,row,w,y,board,layer) {
    let regions=j_integer(board,"keepouts");let i=0;
    while i<cg_count(regions) {
        let box=cg_at(regions,i);
        if (load64(box+56)&16) && (load64(box+32)&layer) && y+grid/2>load64(box+8) && y-grid/2<load64(box+24) {
            pcz_paint(grid,row,w,load64(box)-grid/2+1,load64(box+16)+grid/2,0);
        }
        i=i+1;
    }
    return 0;
}
