// Separating axes for rectangular footprints in an XY placement plane.
import "../../lib/f64-math.flex";

fn rt_planar_radius(axis_x,axis_y,cosine,sine,half_x,half_y) {
    let along=f64_magnitude(f64_add(f64_mul(axis_x,cosine),f64_mul(axis_y,sine)));
    let across=f64_magnitude(f64_sub(f64_mul(axis_y,cosine),f64_mul(axis_x,sine)));
    return f64_add(f64_mul(half_x,along),f64_mul(half_y,across));
}

// Each footprint holds centre X, centre Y, yaw in radians, and half extents
// X and Y in binary64 words. Touching edges count as overlap.
fn rt_planar_boxes_apart(a,b) {
    let ac=f64_cos(load64(a+16)); let as=f64_sin(load64(a+16));
    let bc=f64_cos(load64(b+16)); let bs=f64_sin(load64(b+16));
    let dx=f64_sub(load64(b),load64(a)); let dy=f64_sub(load64(b+8),load64(a+8));
    let i=0;
    while i<4 {
        let x=ac; let y=as;
        if i>=2 { x=bc; y=bs; }
        if i%2 { let tangent=x; x=f64_sub(0,y); y=tangent; }
        let separation=f64_magnitude(f64_add(f64_mul(dx,x),f64_mul(dy,y)));
        let radius=f64_add(rt_planar_radius(x,y,ac,as,load64(a+24),load64(a+32)),
                           rt_planar_radius(x,y,bc,bs,load64(b+24),load64(b+32)));
        if f64_gt(separation,radius) { return 1; }
        i=i+1;
    }
    return 0;
}
