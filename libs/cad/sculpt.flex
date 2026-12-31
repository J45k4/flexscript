// Topology-preserving edits. A stroke samples the original neighbours and
// returns independent positions. Unchanged points are immutable and shared.
import "subdivide.flex";

fn cad_point_um(x,y,z) {
    if x< -5000000 || x>5000000 || y< -5000000 || y>5000000 || z< -5000000 || z>5000000 {
        return cg_fail("Point exceeds +/-5000 mm");
    }
    return cg_v(x*1000,y*1000,z*1000);
}
fn cfm_falloff(distance,radius) {
    if distance>=radius {return 0;}
    let t=(radius-distance)*1000000/radius;
    return (t*t/1000000)*(3000000-2*t)/1000000;
}
fn cfm_distance(p,center,radius) {
    let x=load64(p)-load64(center);let y=load64(p+8)-load64(center+8);let z=load64(p+16)-load64(center+16);
    if cg_abs(x)>=radius || cg_abs(y)>=radius || cg_abs(z)>=radius {return radius;}
    if radius>1000000000 {return cg_distance(p,center);}
    return cg_sqrt(x*x+y*y+z*z);
}
fn cfm_accumulate(buf,id,v) {
    let p=buf+id*32;
    store64(p,load64(p)+load64(v));store64(p+8,load64(p+8)+load64(v+8));
    store64(p+16,load64(p+16)+load64(v+16));store64(p+24,load64(p+24)+1);
    return 0;
}
// Average incident unit normals, or neighbouring positions. A boundary edge
// contributes once, exactly like an interior edge.
fn cfm_neighbours(c,normals) {
    let n=cad_cage_vertices(c);
    let buf=ct_storage(n*32);if !buf {return 0;}
    let i=0;
    while i<n*32 {store64(buf+i,0);i=i+8;}
    let twins=0;
    if !normals {twins=cfm_twins(c,cg_zero_words(1));if !twins {return 0;}}
    i=0;
    while i<cad_cage_triangles(c) && cg_charge(3) {
        let t=cad_cage_face(c,i);let a=load64(t);let b=load64(t+8);let d=load64(t+16);
        let x=cad_cage_point(c,a);let y=cad_cage_point(c,b);let z=cad_cage_point(c,d);
        if normals {
            let normal=cg_triangle_normal(x,y,z);
            if normal {
                cfm_accumulate(buf,a,normal);cfm_accumulate(buf,b,normal);cfm_accumulate(buf,d,normal);
            }
        }else {
            cfm_accumulate(buf,a,y);cfm_accumulate(buf,b,z);cfm_accumulate(buf,d,x);
            if !load64(twins+24*i) {cfm_accumulate(buf,b,x);}
            if !load64(twins+24*i+8) {cfm_accumulate(buf,d,y);}
            if !load64(twins+24*i+16) {cfm_accumulate(buf,a,z);}
        }
        i=i+1;
    }
    if cg_error {return 0;}
    return buf;
}
fn cad_cage_normals(c) {
    if !cfm_valid(c) {return 0;}
    let sums=cfm_neighbours(c,1);if !sums {return 0;}
    let out=cg_reserve(cad_cage_vertices(c));let i=0;
    while i<cad_cage_vertices(c) && !cg_error {
        let v=cg_normal(sums+32*i);
        if !v {return cg_fail("Cannot compute a normal for an isolated or collapsed vertex");}
        cg_push(out,v);i=i+1;
    }
    if cg_error {return 0;}
    return out;
}
fn cfm_offset(p,delta,weight) {
    let dst=m_take(24);let j=0;
    while j<24 {
        store64(dst+j,load64(p+j)+loop_round(load64(delta+j)*weight,1000000));j=j+8;
    }
    if !cfm_point_ok(dst) {return cg_fail("Deformation exceeds +/-5000 mm");}
    return dst;
}
fn cfm_brush(c,mode,center,radius,delta,amount) {
    if !cfm_valid(c) {return 0;}
    if !cfm_point_ok(center) || radius<1 || radius>5000000 {return cg_fail("Expected a brush centre and positive radius in micrometres");}
    if mode==0 && !cfm_point_ok(delta) {return cg_fail("Expected a grab displacement");}
    if mode==1 && (amount< -5000000 || amount>5000000) {return cg_fail("Inflation exceeds +/-5000 mm");}
    if mode==2 && (amount<0 || amount>1000) {return cg_fail("Smoothing strength must be 0..1000");}
    radius=radius*1000;
    let sums=0;
    if mode {sums=cfm_neighbours(c,mode==1);if !sums {return 0;}}
    let n=cad_cage_vertices(c);let out=cg_reserve(n);let i=0;
    while i<n && !cg_error {
        let p=cad_cage_point(c,i);
        let w=cfm_falloff(cfm_distance(p,center,radius),radius);
        if w {
            if mode==1 {
                delta=cg_normal(sums+i*32);
                if !delta {return cg_fail("Cannot inflate a vertex with no normal");}
                w=loop_round(w*amount,1000000);
            }
            if mode==2 {
                let v=sums+i*32;let count=load64(v+24);
                if !count {return cg_fail("Cannot smooth an isolated vertex");}
                delta=cg_v(loop_round(load64(v),count)-load64(p),loop_round(load64(v+8),count)-load64(p+8),
                    loop_round(load64(v+16),count)-load64(p+16));
                w=loop_round(w*amount,1000);
            }
            p=cfm_offset(p,delta,w);
        }
        cg_push(out,p);i=i+1;
    }
    return cfm_result(c,out);
}
fn cad_grab(c,center,radius_um,delta) {return cfm_brush(c,0,center,radius_um,delta,0);}
fn cad_inflate(c,center,radius_um,depth_um) {return cfm_brush(c,1,center,radius_um,0,depth_um);}
fn cad_smooth(c,center,radius_um,strength) {return cfm_brush(c,2,center,radius_um,0,strength);}

// A key contains displacements from its own neutral cage. It can be added
// to another pose on the same topology without erasing any previous keys.
fn cad_shape_key(base,target) {
    if !cfm_valid(base) || !cfm_matches(base,target) {return cg_fail("Shape key topology differs from its base");}
    let n=cad_cage_vertices(base);let deltas=cg_reserve(n);let i=0;
    while i<n && !cg_error {
        cg_push(deltas,cg_sub(cad_cage_point(target,i),cad_cage_point(base,i)));
        i=i+1;
    }
    if cg_error {return 0;}
    return cg_v(base,deltas,0);
}
fn cad_shape_delta(key,i) {if !key {return 0;}return cg_at(load64(key+8),i);}
fn cad_shape_apply(c,key,weight) {
    if !cfm_valid(c) || !key || !cfm_matches(c,load64(key)) {return cg_fail("Shape key needs the original vertex and triangle order");}
    if weight< -1000 || weight>1000 {return cg_fail("Shape key weight must be -1000..1000");}
    if !weight {return c;}
    let n=cad_cage_vertices(c);let points=cg_reserve(n);let i=0;
    while i<n && !cg_error {
        cg_push(points,cfm_offset(cad_cage_point(c,i),cad_shape_delta(key,i),weight*1000));
        i=i+1;
    }
    return cfm_result(c,points);
}
