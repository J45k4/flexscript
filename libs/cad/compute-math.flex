// Fixed-point leaf operations shared by the host and the RDNA kernels.
// Only scalar arguments and flat buffers belong here. No arena or project
// pointers, callbacks, device intrinsics, or floating point approximations.
fn cg_gyroid_value(u,v,w,band) {
    let f=load64(u)*load64(v+32)+load64(v+8)*load64(w+40)+load64(w+16)*load64(u+24);
    if f<0 {f= -f;}
    return f/1000000-band;
}
// Quadratic interpolation correction for a gyroid clipped at grid nodes.
// The extra trig row stores six dimensionless coefficients at
// scale 1e9. Each product sum is below 3.5e18 for >= 8 steps per period.
fn cg_gyroid_adjusted(u,v,w,scale) {
    let a=load64(u)*load64(v+32)/1000;
    let b=load64(v+8)*load64(w+40)/1000;
    let c=load64(w+16)*load64(u+24)/1000;
    let d=load64(u+24)*load64(v+8)/1000;
    let e=load64(v+32)*load64(w+16)/1000;
    let f=load64(w+40)*load64(u)/1000;
    let total=a*load64(scale)+b*load64(scale+8)+c*load64(scale+16)
        +d*load64(scale+24)+e*load64(scale+32)+f*load64(scale+40);
    return total/1000000000000;
}
// The eight bits follow X, Y, Z in order, and equality is always outside.
fn cg_cell_mask(p,row,slab,level) {
    let q=p+slab;
    return (load64(p)<level)|((load64(p+8)<level)<<1)
        |((load64(p+row)<level)<<2)|((load64(p+row+8)<level)<<3)
        |((load64(q)<level)<<4)|((load64(q+8)<level)<<5)
        |((load64(q+row)<level)<<6)|((load64(q+row+8)<level)<<7);
}

// The upper sheet is oriented towards increasing samples, the lower one
// towards decreasing samples. Strict comparisons on this integer field
// put equality outside on both sides. Bit 16 identifies a two-level mask.
fn cg_band_masks(p,row,slab,band) {
    return 65536|cg_cell_mask(p,row,slab,band)|((255^cg_cell_mask(p,row,slab,1-band))<<8);
}

// AABBs are ordered (min X,Y,Z, max X,Y,Z). The inequalities are strict:
// touching at exactly the requested margin is never a candidate.
fn cg_box_near(a,b,margin) {
    return load64(a+24)+margin>load64(b) && load64(b+24)+margin>load64(a)
        && load64(a+32)+margin>load64(b+8) && load64(b+32)+margin>load64(a+8)
        && load64(a+40)+margin>load64(b+16) && load64(b+40)+margin>load64(a+16);
}
// The same millidegree-to-fixed-point rotation is used for tessellation,
// chord tests, and device batches. Reduce the angle before the series.
fn cg_sin(angle) {
    angle=angle%360000;
    if angle>180000 {angle=angle-360000;}
    if angle< -180000 {angle=angle+360000;}
    if angle>90000 {angle=180000-angle;}
    if angle< -90000 {angle= -180000-angle;}
    if !angle {return 0;}
    if angle==90000 {return 1000000;}
    if angle== -90000 {return -1000000;}
    let x=angle*3141593/180000;
    let square=x*x/1000000;let term=x;let sum=x;let i=1;
    while i<8 {
        term= -term*square/(1000000*(i*2)*(i*2+1));
        sum=sum+term;i=i+1;
    }
    return sum;
}
fn cg_cos(angle) {return cg_sin(angle+90000);}

fn rm_scaled(x,scale) {
    if x> -9000000000000 && x<9000000000000 {return x*scale/1000000;}
    return x/1000000*scale+(x%1000000)*scale/1000000;
}
// Both the device and the host's cached rotations use the same rounding.
fn rm_rotate_to(dst,p,x,y,z,radius,s,c) {
    if radius {
        let r=radius+load64(p+16)-z;
        store64(dst,x+rm_scaled(r,s));store64(dst+8,load64(p+8));store64(dst+16,z+rm_scaled(r,c)-radius);
    }else {
        let u=load64(p)-x;let v=load64(p+8)-y;
        store64(dst,x+(u*c-v*s)/1000000);store64(dst+8,y+(u*s+v*c)/1000000);store64(dst+16,load64(p+16));
    }
    return dst;
}
fn rm_map_to(dst,p,x,y,z,span,angle,radius) {
    let axial=load64(p+16)-z;
    if radius {axial=load64(p)-x;}
    let a=axial*angle/span;
    return rm_rotate_to(dst,p,x,y,z,radius,cg_sin(a),cg_cos(a));
}
