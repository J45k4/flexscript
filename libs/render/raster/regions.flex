import "../../scene.flex";

// Project a conservative screen rectangle for a gas grid or a jet. Keep
// effects outside the frustum out of the pass entirely. All sizes are Q16.
fn raster_projection(v,d,focal) {
    let a=v*65536/d;
    if sc_abs(a)>(1<<60)/focal {
        if a<0 {return -1000000;}return 1000000;
    }
    return (a*focal)>>32;
}
fn raster_interval(rect,mid,r,near,far,focal,extent) {
    let a=mid-r;let b=mid+r;
    let da=near;let db=near;if a>0 {da=far;}if b<0 {db=far;}
    let lo=extent/2+raster_projection(a,da,focal)-2;
    let hi=extent/2+raster_projection(b,db,focal)+2;
    store64(rect,lo);store64(rect+8,hi);
    return lo<extent && hi>=0;
}
fn raster_extent(v,x,y,z) {
    return 4+((sc_abs(load64(v))*x+sc_abs(load64(v+8))*y+sc_abs(load64(v+16))*z)>>16);
}
fn raster_coord(v,x,y,z) {return (load64(v)*x+load64(v+8)*y+load64(v+16)*z)>>16;}
fn raster_region(w,rect,width,height,x,y,z,rx,ry,rz) {
    // Distortion can fold a projected rectangle. Fall back to the full
    // viewport for effects in that case. The depth test still applies.
    if load64(w+776) || load64(w+784) {
        store64(rect,0);store64(rect+8,width-1);store64(rect+16,0);store64(rect+24,height-1);return 1;
    }
    x=x-load64(w);y=y-load64(w+8);z=z-load64(w+16);
    let d=raster_coord(w+72,x,y,z);let delta=raster_extent(w+72,rx,ry,rz);
    let near=d-delta;let far=d+delta;
    if far<64 {return 0;}if near<64 {near=64;}
    let f=height*load64(w+96);
    return raster_interval(rect,raster_coord(w+24,x,y,z),raster_extent(w+24,rx,ry,rz),near,far,f,width)
        && raster_interval(rect+16,-raster_coord(w+48,x,y,z),raster_extent(w+48,rx,ry,rz),near,far,f,height);
}
fn raster_rotated_extent(m,r) {
    return 4+((sc_abs(load64(m))+sc_abs(load64(m+24))+sc_abs(load64(m+48)))*r>>16);
}
fn raster_regions(p,w,dst,width,height) {
    let j=0;let visible=0;
    while j<load64(w+488) {
        let a=w+1024+j*72;let r=load64(a+56)*4+8;let len=load64(a+48);
        let x=load64(a+24)*len>>17;let y=load64(a+32)*len>>17;let z=load64(a+40)*len>>17;
        if raster_region(w,dst+72,width,height,load64(a)+x,load64(a+8)+y,load64(a+16)+z,
           sc_abs(x)+r,sc_abs(y)+r,sc_abs(z)+r) {
            sc_words(dst,a,72);dst=dst+104;visible=visible+1;
        }
        j=j+1;
    }
    store64(p+488,visible);
    if load64(w+320) {
        let r=(load64(w+312)+1)>>1;
        let x=r;let y=r;let z=r;let rx=r;let ry=r;let rz=r;
        if load64(w+600) {
            let m=w+608;
            x=sc_axis(m,r,r,r);y=sc_axis(m+8,r,r,r);z=sc_axis(m+16,r,r,r);
            rx=raster_rotated_extent(m,r);ry=raster_rotated_extent(m+8,r);rz=raster_rotated_extent(m+16,r);
        }
        if !raster_region(w,p+576,width,height,load64(w+288)+x,load64(w+296)+y,load64(w+304)+z,rx,ry,rz) {
            store64(p+320,0);
        }
    }
    return visible || load64(p+320);
}
