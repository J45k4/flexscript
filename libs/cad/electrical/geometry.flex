// Shared integer capsule and perimeter predicates.
import "pcb-model.flex";
fn pc_sq(n) {return n*n;}
fn pc_point_distance(x,y,item) {
    if j_integer(item,"rect") {return pc_box_distance(x,y,j_integer(item,"ax"),j_integer(item,"ay"),j_integer(item,"bx"),j_integer(item,"by"));}
    let ax=j_integer(item,"ax");let ay=j_integer(item,"ay");let dx=j_integer(item,"bx")-ax;let dy=j_integer(item,"by")-ay;let length=dx*dx+dy*dy;
    if !length {return pc_sq(x-ax)+pc_sq(y-ay);}let dot=(x-ax)*dx+(y-ay)*dy;let t=0;if dot>=length {t=1000000;}else if dot>0 {t=dot*1000000/length;}
    return pc_sq(x-ax-dx*t/1000000)+pc_sq(y-ay-dy*t/1000000);
}
fn pc_cross(ax,ay,bx,by,cx,cy) {return (bx-ax)*(cy-ay)-(by-ay)*(cx-ax);}
fn pc_crosses(a,b) {
    let ax=j_integer(a,"ax");let ay=j_integer(a,"ay");let bx=j_integer(a,"bx");let by=j_integer(a,"by");let cx=j_integer(b,"ax");let cy=j_integer(b,"ay");let dx=j_integer(b,"bx");let dy=j_integer(b,"by");
    if pc_max(ax,bx)>=pc_min(cx,dx) && pc_max(cx,dx)>=pc_min(ax,bx) && pc_max(ay,by)>=pc_min(cy,dy) && pc_max(cy,dy)>=pc_min(ay,by) {
        let u=pc_cross(ax,ay,bx,by,cx,cy);let v=pc_cross(ax,ay,bx,by,dx,dy);let s=pc_cross(cx,cy,dx,dy,ax,ay);let t=pc_cross(cx,cy,dx,dy,bx,by);
        if ((u<=0 && v>=0)||(u>=0 && v<=0)) && ((s<=0 && t>=0)||(s>=0 && t<=0)) {return 1;}
    }
    return 0;
}
// Compare cross² with radius² * length² without overflowing a word.
// Remove the common (radius * floor(length))² term first. The remaining
// products are bounded by (2 * length + 1) * radius² at PCB input limits.
// Strict comparisons enforce minima, inclusive comparisons prove contact.
fn pc_perpendicular(cross,square,radius,strict) {
    let root=cg_sqrt(square);let rest=cross-root*radius;
    if rest<0 {return 1;}
    if !rest {return !strict || (radius && square>root*root);}
    if rest>=radius {return 0;}
    return rest*(2*root*radius+rest)+strict<=(square-root*root)*radius*radius;
}
fn pc_point_close(x,y,item,radius,strict) {
    let bound=radius*radius-strict;
    if j_integer(item,"rect") {return pc_point_distance(x,y,item)<=bound;}
    let ax=j_integer(item,"ax");let ay=j_integer(item,"ay");let dx=j_integer(item,"bx")-ax;let dy=j_integer(item,"by")-ay;
    let length=dx*dx+dy*dy;let dot=(x-ax)*dx+(y-ay)*dy;
    if !length || dot<=0 {return pc_sq(x-ax)+pc_sq(y-ay)<=bound;}
    if dot>=length {return pc_sq(x-ax-dx)+pc_sq(y-ay-dy)<=bound;}
    return pc_perpendicular(cg_abs(dx*(y-ay)-dy*(x-ax)),length,radius,strict);
}
// Exact rectangle-to-rectangle separation. For a segment, test both
// endpoints, all four corners, and interior crossings of the boundary.
fn pc_box_close(box,item,radius,strict) {
    let l=j_integer(box,"ax");let r=j_integer(box,"bx");let bottom=j_integer(box,"ay");let t=j_integer(box,"by");
    let ax=j_integer(item,"ax");let ay=j_integer(item,"ay");let bx=j_integer(item,"bx");let by=j_integer(item,"by");
    if j_integer(item,"rect") {
        let dx=pc_max(0,pc_max(l-bx,ax-r));let dy=pc_max(0,pc_max(bottom-by,ay-t));
        return dx*dx+dy*dy<=radius*radius-strict;
    }
    if pc_box_distance(ax,ay,l,bottom,r,t)<=radius*radius-strict || pc_box_distance(bx,by,l,bottom,r,t)<=radius*radius-strict {return 1;}
    if ax==bx && ay==by {return 0;}
    if pc_point_close(l,bottom,item,radius,strict) || pc_point_close(r,bottom,item,radius,strict)
        || pc_point_close(l,t,item,radius,strict) || pc_point_close(r,t,item,radius,strict) {return 1;}
    if pc_max(ax,bx)<l || pc_min(ax,bx)>r || pc_max(ay,by)<bottom || pc_min(ay,by)>t {return 0;}
    let p=pc_cross(ax,ay,bx,by,l,bottom);let q=pc_cross(ax,ay,bx,by,r,t);
    let u=pc_cross(ax,ay,bx,by,l,t);let v=pc_cross(ax,ay,bx,by,r,bottom);
    return pc_min(pc_min(p,q),pc_min(u,v))<=0 && pc_max(pc_max(p,q),pc_max(u,v))>=0;
}
fn pc_close(a,b,radius,strict) {
    if j_integer(a,"rect") {return pc_box_close(a,b,radius,strict);}
    if j_integer(b,"rect") {return pc_box_close(b,a,radius,strict);}
    if pc_crosses(a,b) {return 1;}
    return pc_point_close(j_integer(a,"ax"),j_integer(a,"ay"),b,radius,strict) || pc_point_close(j_integer(a,"bx"),j_integer(a,"by"),b,radius,strict) || pc_point_close(j_integer(b,"ax"),j_integer(b,"ay"),a,radius,strict) || pc_point_close(j_integer(b,"bx"),j_integer(b,"by"),a,radius,strict);
}
fn pc_distance(a,b) {
    let ax=j_integer(a,"ax");let ay=j_integer(a,"ay");let bx=j_integer(a,"bx");let by=j_integer(a,"by");let cx=j_integer(b,"ax");let cy=j_integer(b,"ay");let dx=j_integer(b,"bx");let dy=j_integer(b,"by");
    if pc_crosses(a,b) {return 0;}
    return pc_min(pc_min(pc_point_distance(ax,ay,b),pc_point_distance(bx,by,b)),pc_min(pc_point_distance(cx,cy,a),pc_point_distance(dx,dy,a)));
}
fn pc_inside_drill(a,b) {
    let radius=j_integer(a,"drill")/2-j_integer(b,"radius");if radius<=0 {return 0;}
    let bore=pc_pad_bore(a);let ax=j_integer(b,"ax");let ay=j_integer(b,"ay");let bx=j_integer(b,"bx");let by=j_integer(b,"by");
    if j_integer(b,"rect") && (!pc_point_close(ax,by,bore,radius,1) || !pc_point_close(bx,ay,bore,radius,1)) {return 0;}
    return pc_point_close(ax,ay,bore,radius,1) && pc_point_close(bx,by,bore,radius,1);
}
fn pc_conducts(a,b,radius) {
    return pc_close(a,b,radius,0) && !pc_inside_drill(a,b) && !pc_inside_drill(b,a);
}
fn pc_edge_clearance(board,item,margin) {
    return pc_boundary_clearance(board,item,j_integer(item,"radius")+margin);
}
fn pc_boundary_clearance(board,item,radius) {
    let ax=j_integer(item,"ax");let ay=j_integer(item,"ay");
    let bx=j_integer(item,"bx");let by=j_integer(item,"by");
    if pc_min(ax,bx)<radius || pc_min(ay,by)<radius
        || pc_max(ax,bx)>j_integer(board,"width")-radius || pc_max(ay,by)>j_integer(board,"height")-radius {
        return 1;
    }
    let edges=j_get(board,"outline_edges");
    if !edges {return 0;}
    let outline=j_integer(board,"outline_ring");
    if !cb_contains(outline,cg_v(ax*1000,ay*1000,0)) {return 1;}
    let edge=load64(edges+16);
    while edge && !cg_error {
        cg_step();
        if pc_close(item,edge,radius,1) {return 1;}
        edge=load64(edge+24);
    }
    return 0;
}
fn pc_mount_keepout(mount,shape,margin) {
    let opening=j_get(mount,"opening");
    if opening {return pc_close(opening,shape,j_integer(opening,"radius")+j_integer(shape,"radius")+margin,1);}
    return pc_mount_clearance(mount,shape,margin);
}
fn pc_mount_clearance(mount,shape,margin) {
    let radius=j_integer(mount,"drill")/2+j_integer(shape,"radius")+margin;
    return pc_close(mount,shape,radius,1);
}

fn pc_box_distance(x,y,left,bottom,right,top) {
    let dx=x-pc_max(left,pc_min(x,right));let dy=y-pc_max(bottom,pc_min(y,top));
    return dx*dx+dy*dy;
}
fn pc_shape_touches_rect(shape,left,bottom,right,top) {
    let ax=j_integer(shape,"ax");let ay=j_integer(shape,"ay");
    let bx=j_integer(shape,"bx");let by=j_integer(shape,"by");let r=j_integer(shape,"radius");
    let drill=j_integer(shape,"drill")/2;
    if drill {
        let bore=pc_pad_bore(shape);
        if pc_point_close(left,bottom,bore,drill,0) && pc_point_close(right,bottom,bore,drill,0)
            && pc_point_close(left,top,bore,drill,0) && pc_point_close(right,top,bore,drill,0) {return 0;}
    }
    if j_integer(shape,"rect") {return ax<right && ay<top && bx>left && by>bottom;}
    if pc_min(ax,bx)>right+r || pc_max(ax,bx)<left-r || pc_min(ay,by)>top+r || pc_max(ay,by)<bottom-r {return 0;}
    if pc_box_distance(ax,ay,left,bottom,right,top)<r*r
        || pc_box_distance(bx,by,left,bottom,right,top)<r*r {return 1;}
    if ax==bx && ay==by {return 0;}
    if pc_point_close(left,bottom,shape,r,1) || pc_point_close(right,bottom,shape,r,1)
        || pc_point_close(right,top,shape,r,1) || pc_point_close(left,top,shape,r,1) {return 1;}
    let a=cg_v(ax,ay,0);let b=cg_v(bx,by,0);
    let lo=cg_v(left,bottom,0);let hi=cg_v(right,top,0);
    let upper=cg_v(left,top,0);let lower=cg_v(right,bottom,0);
    return cs_intersects(a,b,lo,lower) || cs_intersects(a,b,lower,hi)
        || cs_intersects(a,b,hi,upper) || cs_intersects(a,b,upper,lo);
}
