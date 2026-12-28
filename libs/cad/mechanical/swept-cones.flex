fn cm_path_isqrt(n) {
    if n<=0 {return 0;}
    let bits=0;let v=n;
    if v>=(1<<32) {v=v>>32;bits=bits+32;}
    if v>=(1<<16) {v=v>>16;bits=bits+16;}
    if v>=(1<<8) {v=v>>8;bits=bits+8;}
    if v>=(1<<4) {v=v>>4;bits=bits+4;}
    if v>=(1<<2) {v=v>>2;bits=bits+2;}
    if v>=2 {bits=bits+1;}
    let x=1<<((bits+2)>>1);
    let y=(x+n/x)>>1;
    while y<x {x=y;y=(x+n/x)>>1;}
    return x;
}

fn cm_path_radius(x,y) {
    let d=x*x+y*y;
    let r=cm_path_isqrt(d);
    if d-r*r>r {r=r+1;}
    return r;
}

// An axial interval and a radial interval can overlap even when a ball and
// a grooved race are disjoint at *every* angle. Bound r+t*z with supporting
// lines. Its maximum is at a vertex by convexity. A projection onto any
// vector of length <= 1 is a linear lower bound on r everywhere, including
// the interior of a triangle crossing the rotation axis.
fn cm_path_cone_vertices(tri,center,k,out) {
    let a=(k+8)%24;let b=(k+16)%24;let i=0;let u=0;let v=0;
    while i<72 {
        let x=load64(tri+i+a)-load64(center+a);
        let y=load64(tri+i+b)-load64(center+b);
        // Keep both the squared lengths and support dot products in i64.
        if cg_abs(x)>1000000000 || cg_abs(y)>1000000000 {return 0;}
        u=u+x;v=v+y;
        store64(out+i,x);store64(out+i+8,y);store64(out+i+16,load64(tri+i+k));
        i=i+24;
    }
    u=u/3;v=v/3;
    let length=cm_path_radius(u,v)+2;
    i=0;
    while i<72 {
        let x=load64(out+i);let y=load64(out+i+8);
        // Round both bounds outwards, including truncation in the division.
        store64(out+i,(x*u+y*v)/length-2);
        store64(out+i+8,cm_path_radius(x,y)+2);
        i=i+24;
    }
    return 1;
}

fn cm_path_cone_separated(inner,outer,t,pad) {
    let hi=load64(inner+8)*4+load64(inner+16)*t;
    let lo=load64(outer)*4+load64(outer+16)*t;
    let i=24;
    while i<72 {
        let x=load64(inner+i+8)*4+load64(inner+i+16)*t;
        let y=load64(outer+i)*4+load64(outer+i+16)*t;
        if x>hi {hi=x;}if y<lo {lo=y;}
        i=i+24;
    }
    // A Euclidean displacement <= pad moves both r and z by at most pad.
    return hi+(4+cg_abs(t))*pad<lo;
}

fn cm_path_cone_candidate(a,b,axis,pad) {
    if !axis {return 1;}
    let x=axis+16;let y=x+72;
    if !cm_path_cone_vertices(a,load64(axis),load64(axis+8),x)
        || !cm_path_cone_vertices(b,load64(axis),load64(axis+8),y) {return 1;}
    let t=1;
    while t<=16 {
        if cm_path_cone_separated(x,y,t,pad) || cm_path_cone_separated(x,y,-t,pad)
            || cm_path_cone_separated(y,x,t,pad) || cm_path_cone_separated(y,x,-t,pad) {return 0;}
        t=t*2;
    }
    return 1;
}

// A disk of radius d in the (radius, height) plane projects onto (8,t)
// with half-width d*sqrt(64+t^2). The vertex bounds from the cone test
// apply to the entire triangle. Trying fewer directions only increases
// the number of cases that require the general time-interval search.
fn cm_path_disk_separated(bounds,r,z,d) {
    let t=0;
    while t<=8 {
        let amount=2+f64_to_i64_round(f64_mul(f64_from_i64(d),f64_sqrt(f64_from_i64(64+t*t))));
        // Four bits represent the possible separating directions
        // (+8,+t), (+8,-t), (-8,+t), (-8,-t), in that order.
        let i=0;let keep=15;
        while i<72 && keep {
            let lo=(load64(bounds+i)-r)*8;
            let hi=(r-load64(bounds+i+8))*8;
            let h=(load64(bounds+i+16)-z)*t;
            if lo+h<=amount {keep=keep&14;}
            if lo-h<=amount {keep=keep&13;}
            if hi+h<=amount {keep=keep&11;}
            if hi-h<=amount {keep=keep&7;}
            i=i+24;
        }
        if keep {return 1;}
        t=t+1;
    }
    return 0;
}
