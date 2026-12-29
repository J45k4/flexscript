// Remove all grid cells whose interiors approach a foreign shape. Sweep the
// obstacle's own rows once, instead of scanning every item for every row.
// The horizontal projection of a slanted capsule is bounded by an end arc
// up to the tangency, then by the straight side. Round limits outward.
fn pcz_left_bound(distance,dx,dy,length,radius) {
    if distance<=0 {return -radius;}
    if !dy || distance*length<=radius*dx {
        let square=radius*radius-distance*distance;
        if square<=0 {return 0;}
        let root=cg_sqrt(square);
        if root*root<square {root=root+1;}
        return -root;
    }
    let numerator=distance*dx-radius*length;
    if numerator<0 {return (numerator-dy+1)/dy;}
    return numerator/dy;
}
fn pcz_obstacle(grid,cells,w,h,shape,radius) {
    let ax=j_integer(shape,"ax");let ay=j_integer(shape,"ay");
    let bx=j_integer(shape,"bx");let by=j_integer(shape,"by");
    if ay>by {let x=ax;ax=bx;bx=x;let y=ay;ay=by;by=y;}
    let mirror=ax>bx;if mirror {ax=-ax;bx=-bx;}
    let rect=j_integer(shape,"rect");
    let dx=bx-ax;let dy=by-ay;let square=dx*dx+dy*dy;let length=cg_sqrt(square);
    if length*length<square {length=length+1;}
    let i=pc_max(0,pct_floor_cell(grid,ay-radius));
    let end=pc_min(h,pct_ceil_cell(grid,by+radius));
    while i<end && !cg_error {
        cg_step();
        let lower=i*grid;let upper=lower+grid;let left=0;let right=0;
        if rect || !dy || !dx {
            let distance=pc_max(0,pc_max(lower-by,ay-upper));
            let growth=-pcz_left_bound(distance,0,0,0,radius);
            left=ax-growth;right=bx+growth;
        }else {
            left=ax+pcz_left_bound(lower-ay,dx,dy,length,radius);
            right=bx-pcz_left_bound(by-upper,dx,dy,length,radius);
        }
        if mirror {let x=left;left=-right;right=-x;}
        pcz_paint(grid,cells+i*w,w,left-grid/2+1,right+grid/2,0);
        i=i+1;
    }
    return !cg_error;
}
fn pcz_obstacles(board,zone,cells,w,h) {
    let grid=j_integer(zone,"grid");let margin=pc_max(j_integer(board,"clearance"),j_integer(zone,"rule_clearance"));
    let net=j_string(zone,"net");let layers=j_integer(zone,"layers");
    let shape=er_first(j_get(board,"copper"));
    while shape && !cg_error {
        if (j_integer(shape,"layers")&layers) && !m_eq(net,j_string(shape,"net")) {
            let clearance=pc_max(margin,j_integer(shape,"rule_clearance"));
            pcz_obstacle(grid,cells,w,h,shape,j_integer(shape,"radius")+clearance);
        }
        shape=load64(shape+24);
    }
    let holes=er_first(j_get(board,"holes"));let gap=j_integer(j_get(board,"fab"),"min_hole_to_copper");
    while holes && !cg_error {
        if m_eq(j_string(holes,"kind"),"mount") {
            let opening=j_get(holes,"opening");
            if opening {pcz_obstacle(grid,cells,w,h,opening,j_integer(opening,"radius")+margin);}
            if !opening || gap>margin {pcz_obstacle(grid,cells,w,h,holes,j_integer(holes,"drill")/2+pc_max(margin,gap));}
        }else if gap && (j_integer(holes,"layers")&layers) && !m_eq(net,j_string(holes,"net")) {
            pcz_obstacle(grid,cells,w,h,holes,j_integer(holes,"drill")/2+gap);
        }
        holes=load64(holes+24);
    }
    return !cg_error;
}
