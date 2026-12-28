fn cm_path_axial(op) {
    if !op || load64(op) || !load64(op+16) {return -1;}
    let v=load64(op+16);let k=0;
    while k<24 {
        if cg_abs(load64(v+k))==1000000 && !load64(v+(k+8)%24) && !load64(v+(k+16)%24) {return k;}
        k=k+8;
    }
    return -1;
}

// A rigid body turning about a point always stays in the sphere centred at
// that point containing its vertices. If a parent hinge carries that point,
// the sphere sweeps a torus, even if the two speeds are unrelated.
fn cm_path_spin_radius(body,op) {
    let v=load64(op+16);if !v {return 0;}
    let x=load64(v);let y=load64(v+8);let z=load64(v+16);
    if cg_abs(x*x+y*y+z*z-1000000000000)>40000000 {return 0;}
    // Do not repeatedly scan a large mesh to get a spin bound.
    if load64(body+24)>2048*144 {return 0;}
    let origin=load64(op+8);
    let p=load64(body+16);let end=p+load64(body+24);let max2=0;
    while p<end {
        let i=0;
        while i<72 {
            x=load64(p+i)-load64(origin);y=load64(p+i+8)-load64(origin+8);
            z=load64(p+i+16)-load64(origin+16);
            if cg_abs(x)>100000000 || cg_abs(y)>100000000 || cg_abs(z)>100000000 {return 0;}
            let r2=x*x+y*y+z*z;if r2>max2 {max2=r2;}
            i=i+24;
        }
        p=p+144;
    }
    if !max2 {return 0;}
    let radius=1+f64_to_i64_round(f64_sqrt(f64_from_i64(max2)));
    // A unit-axis length error <= 20 ppm can change a Rodrigues rotation
    // by <= 101 ppm. Allow 200 ppm before transform composition padding.
    return radius+radius/5000;
}

fn cm_path_coaxial(p,q,k) {
    if k<0 || cm_path_axial(q)!=k {return 0;}
    let a=load64(p+8);let b=load64(q+8);
    return load64(a+(k+8)%24)==load64(b+(k+8)%24)
        && load64(a+(k+16)%24)==load64(b+(k+16)%24);
}

// Keep this fast path local. At these coordinates 20 um covers rounding
// three six-place rotation matrices, pivot translations, and composition.
fn cm_path_compact(body) {
    let i=64;
    while i<112 {
        if cg_abs(load64(body+i))>250000000 {return 0;}
        i=i+8;
    }
    return 1;
}

fn cm_path_local_pivot(op) {
    let v=load64(op+8);
    return cg_abs(load64(v))<=250000000 && cg_abs(load64(v+8))<=250000000 && cg_abs(load64(v+16))<=250000000;
}

fn cm_path_orbit_candidate(a,b,op,parent,limit) {
    let k=cm_path_axial(parent);let other=load64(b+8);
    if k<0 || (other && (!cm_path_coaxial(parent,other,k) || !cm_path_local_pivot(other)))
        || !cm_path_compact(load64(a)) || !cm_path_compact(load64(b))
        || !cm_path_local_pivot(op) || !cm_path_local_pivot(parent) {return 1;}
    let center=load64(op+8);let pivot=load64(parent+8);
    let x=(k+8)%24;let y=(k+16)%24;
    let r=cm_path_radius(load64(center+x)-load64(pivot+x),load64(center+y)-load64(pivot+y));
    let z=load64(center+k);let d=cm_path_spin_radius(load64(a),op);
    if !d {return 1;}
    d=d+limit+20000;
    let body=load64(b);let p=load64(body+16);let end=p+load64(body+24);
    let bounds=m_take(72);
    while p<end {
        if load64(p+72+k)<=z+d && load64(p+96+k)>=z-d {
            if !cm_path_cone_vertices(p,pivot,k,bounds)
                || !cm_path_disk_separated(bounds,r,z,d) {return 1;}
        }
        p=p+144;
    }
    return 0;
}

// Further rejection for a spin on the spot relative to a stationary part
// or a second ball. A single point-to-mesh query covers *all* spin angles.
fn cm_path_spin_candidate(a,b,op,other,limit) {
    if !cm_path_compact(load64(a)) || !cm_path_compact(load64(b))
        || !cm_path_local_pivot(op) {return 1;}
    let k=-1;
    if other {
        if !load64(other+16) || !cm_path_local_pivot(other) {return 1;}
        if load64(op) || load64(other) {
            k=cm_path_axial(load64(op));
            if k<0 || cm_path_axial(load64(other))!=k
                || !cm_path_local_pivot(load64(op)) || !cm_path_local_pivot(load64(other)) {return 1;}
        }
    }else if load64(op) {return 1;}
    let radius=cm_path_spin_radius(load64(a),op);
    if !radius {return 1;}
    let d=radius+limit+20000;let p=load64(op+8);
    let body=load64(b);
    if other {
        let q=load64(other+8);let size=cm_path_spin_radius(body,other);
        if !size {return 1;}
        d=d+size;
        if k>=0 {return cg_abs(load64(p+k)-load64(q+k))<=d;}
        let x=load64(p)-load64(q);let y=load64(p+8)-load64(q+8);let z=load64(p+16)-load64(q+16);
        return d>=1000000000 || x*x+y*y+z*z<=d*d;
    }
    let mm=f64_from_i64(1000000);
    return cm_col_nearest_surface(f64_div(f64_from_i64(load64(p)),mm),
        f64_div(f64_from_i64(load64(p+8)),mm),f64_div(f64_from_i64(load64(p+16)),mm),
        load64(body+16),load64(body+32),load64(body+48),f64_div(f64_from_i64(d),mm),0,0);
}
