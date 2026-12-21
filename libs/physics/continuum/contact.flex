import "thermal.flex";

// A thermally configured body and a finite element exchange heat on contact.
// Limit the flux by the sensible two-capacity equilibrium. Pending heat is
// included so simultaneous, ordered contacts cannot empty a reservoir twice.
fn fem_reservoir_capacity(b,e) {
    if b {
        e=load64(b+136);
        if !e { return load64(b+152); }
    }
    if e { return fem_heat_capacity(e); }
    return 0;
}
fn fem_reservoir_temp(b,e) {
    if b {
        e=load64(b+136);
        if !e { return load64(b+160); }
    }
    return fem_pending_temperature(e);
}
fn fem_reservoir_add(b,e,q) {
    if b {
        e=load64(b+136);
        if !e { return fem_acc(b+160,f64_div(q,load64(b+152))); }
    }
    return fem_acc(e+104,q);
}
fn fem_contact_heat(w,a,b,e,dissipation,dt) {
    fem_acc(w+304,dissipation);
    let ca=fem_reservoir_capacity(a,0); let cb=fem_reservoir_capacity(b,e);
    if !ca && !cb { fem_acc(w+360,dissipation); return 0; }
    if !ca { fem_reservoir_add(b,e,dissipation); return 0; }
    if !cb { fem_reservoir_add(a,0,dissipation); return 0; }
    let g=load64(a+168);
    if b && g {
        let gb=load64(b+168);
        g=f64_div(f64_mul(g,gb),f64_add(g,gb));
    }
    let reduced=f64_div(f64_mul(ca,cb),f64_add(ca,cb));
    let delta=f64_sub(fem_reservoir_temp(b,e),fem_reservoir_temp(a,0));
    let q=f64_mul(delta,fem_min(reduced,f64_mul(dt,g)));
    let half=fem_half(dissipation);
    fem_reservoir_add(a,0,f64_add(half,q));
    fem_reservoir_add(b,e,f64_sub(half,q));
    return 1;
}

// Common normal, restitution and Coulomb impulse for sphere pairs,
// sphere vs triangle, sphere vs half-space and FEM node vs half-space.
// Normal points from B towards A. Triangle barycentric weights at s+144,
// vertex addresses at s+168. Position correction is separate from velocity.
fn fem_resolve(w,a,node,b,e,depth,dt,s) {
    let n=s; let rel=fem_copy(s+24,a+24);
    let invA=0; let invB=0; let ra=0; let rb=0; let ia=0; let ib=0;
    if node { invA=load64(a+104); }
    else {
        invA=load64(a+112); ra=load64(a+120); ia=load64(a+128);
        // Use a single world-space contact point on both bodies. The
        // membrane carries its momentum on the mid-surface. For two
        // overlapping spheres split the overlap in proportion to radii.
        if e { ra=f64_sub(f64_add(ra,fem_half(load64(e+56))),depth); }
        if b {
            rb=load64(b+120);
            let factor=f64_sub(fem_one(),f64_div(depth,f64_add(ra,rb)));
            ra=f64_mul(ra,factor); rb=f64_mul(rb,factor);
        }
        fem_axpy(rel,fem_neg(ra),fem_cross(s+96,a+48,n));
    }
    if b {
        invB=load64(b+112); ib=load64(b+128);
        fem_axpy(rel,fem_neg(fem_one()),b+24);
        fem_axpy(rel,fem_neg(rb),fem_cross(s+96,b+48,n));
    } else if e {
        let k=0;
        while k<24 {
            let weight=load64(s+144+k); let p=load64(s+168+k);
            fem_axpy(rel,fem_neg(weight),p+24);
            invB=f64_add(invB,f64_mul(fem_sq(weight),load64(p+104)));
            k=k+8;
        }
    }
    let inv=f64_add(invA,invB);
    if !inv {
        if !node { fem_contact_heat(w,a,b,e,0,dt); }
        return 0;
    }
    let vn=fem_dot(rel,n); let heat=0;
    if f64_lt(vn,0) {
        let jn=f64_div(f64_mul(fem_neg(vn),f64_add(fem_one(),load64(w+152))),inv);
        let impulse=fem_scale(s+72,n,jn);
        heat=f64_mul(jn,f64_sub(fem_neg(vn),fem_half(f64_mul(inv,jn))));
        let tangent=fem_copy(s+48,rel); fem_axpy(tangent,fem_neg(vn),n);
        let speed=fem_length(tangent);
        if speed && load64(w+160) {
            let eff=f64_add(inv,f64_add(f64_mul(fem_sq(ra),ia),f64_mul(fem_sq(rb),ib)));
            let jt=fem_min(f64_div(speed,eff),f64_mul(load64(w+160),jn));
            fem_axpy(impulse,fem_neg(f64_div(jt,speed)),tangent);
            let torque=fem_cross(s+96,n,impulse);
            if ia { fem_axpy(a+48,fem_neg(f64_mul(ra,ia)),torque); }
            if ib { fem_axpy(b+48,fem_neg(f64_mul(rb,ib)),torque); }
            heat=f64_add(heat,f64_mul(jt,f64_sub(speed,fem_half(f64_mul(eff,jt)))));
        }
        fem_axpy(a+24,invA,impulse);
        if b { fem_axpy(b+24,fem_neg(invB),impulse); }
        else if e {
            let k=0;
            while k<24 {
                let p=load64(s+168+k);
                let coeff=f64_mul(load64(p+104),load64(s+144+k));
                fem_axpy(p+24,fem_neg(coeff),impulse);
                k=k+8;
            }
        }
    }
    // Relax multi-point overlaps. A lone plane is exact.
    let push=f64_div(depth,inv);
    if b || e { push=f64_mul(push,0x3fe8000000000000); }
    fem_axpy(a,f64_mul(invA,push),n);
    if b { fem_axpy(b,fem_neg(f64_mul(invB,push)),n); }
    else if e {
        let k=0;
        while k<24 {
            let p=load64(s+168+k);
            let coeff=f64_mul(load64(p+104),load64(s+144+k));
            fem_axpy(p,fem_neg(f64_mul(coeff,push)),n);
            k=k+8;
        }
    }
    if node { fem_acc(w+304,heat); fem_acc(w+360,heat); }
    else { fem_contact_heat(w,a,b,e,fem_max(0,heat),dt); }
    store64(w+312,load64(w+312)+1); return 1;
}
fn fem_floor_contact(w,a,node,dt) {
    let radius=0;
    if !node { radius=load64(a+120); }
    let depth=f64_sub(f64_add(load64(w+192),radius),fem_dot(a,w+168));
    if depth<=0 { return 0; }
    let s=fem_copy(load64(w+104),w+168);
    return fem_resolve(w,a,node,0,0,depth,dt,s);
}
fn fem_sphere_pair(w,a,b,dt) {
    let radius=f64_add(load64(a+120),load64(b+120));
    let n=fem_diff(load64(w+104),a,b);
    let d2=fem_dot(n,n);
    if d2>fem_sq(radius) { return 0; }
    let d=f64_sqrt(d2);
    if !d {
        fem_diff(n,b+24,a+24);
        if !fem_unit(n) { fem_vec(n,fem_one(),0,0); }
    } else { fem_scale(n,n,f64_div(fem_one(),d)); }
    return fem_resolve(w,a,0,b,0,f64_sub(radius,d),dt,n);
}

// Euclidean closest point on a triangle, including vertex and edge regions.
// The returned weights are also the exact Jacobian of normal displacement.
fn fem_triangle_weights(p,a,b,c,s) {
    let ab=fem_diff(s+216,b,a); let ac=fem_diff(s+240,c,a);
    let ap=fem_diff(s+264,p,a); let out=s+144;
    let d1=fem_dot(ab,ap); let d2=fem_dot(ac,ap);
    if f64_le(d1,0) && f64_le(d2,0) { return fem_vec(out,fem_one(),0,0); }
    let bp=fem_diff(s+288,p,b);
    let d3=fem_dot(ab,bp); let d4=fem_dot(ac,bp);
    if f64_ge(d3,0) && f64_le(d4,d3) { return fem_vec(out,0,fem_one(),0); }
    let vc=f64_sub(f64_mul(d1,d4),f64_mul(d3,d2));
    if f64_le(vc,0) && f64_ge(d1,0) && f64_le(d3,0) {
        let den=f64_sub(d1,d3);
        if !fem_positive(den) { return 0; }
        let v=f64_div(d1,den); return fem_vec(out,f64_sub(fem_one(),v),v,0);
    }
    let cp=fem_diff(s+312,p,c);
    let d5=fem_dot(ab,cp); let d6=fem_dot(ac,cp);
    if f64_ge(d6,0) && f64_le(d5,d6) { return fem_vec(out,0,0,fem_one()); }
    let vb=f64_sub(f64_mul(d5,d2),f64_mul(d1,d6));
    if f64_le(vb,0) && f64_ge(d2,0) && f64_le(d6,0) {
        let den=f64_sub(d2,d6);
        if !fem_positive(den) { return 0; }
        let v=f64_div(d2,den); return fem_vec(out,f64_sub(fem_one(),v),0,v);
    }
    let va=f64_sub(f64_mul(d3,d6),f64_mul(d5,d4));
    let u=f64_sub(d4,d3); let v=f64_sub(d5,d6);
    if f64_le(va,0) && f64_ge(u,0) && f64_ge(v,0) {
        let den=f64_add(u,v);
        if !fem_positive(den) { return 0; }
        let t=f64_div(u,den); return fem_vec(out,0,f64_sub(fem_one(),t),t);
    }
    let denom=f64_add(va,f64_add(vb,vc));
    if !fem_positive(denom) { return 0; }
    return fem_vec(out,f64_div(va,denom),f64_div(vb,denom),f64_div(vc,denom));
}
fn fem_sphere_face(w,body,e,a,b,c,dt) {
    let s=load64(w+104);
    let weights=fem_triangle_weights(body,a,b,c,s);
    if !weights { return 0; }
    fem_vec(s+168,a,b,c);
    let point=fem_scale(s+192,a,load64(weights));
    fem_axpy(point,load64(weights+8),b); fem_axpy(point,load64(weights+16),c);
    let n=fem_diff(s,body,point);
    let r=f64_add(load64(body+120),fem_half(load64(e+56)));
    let sq=fem_dot(n,n);
    if sq>fem_sq(r) { return 0; }
    let d=f64_sqrt(sq);
    if d {
        fem_scale(n,n,f64_div(fem_one(),d));
    } else {
        fem_cross(n,s+216,s+240);
        if !fem_unit(n) { return 0; }
        if f64_gt(fem_dot(n,body+24),0) { fem_scale(n,n,fem_neg(fem_one())); }
    }
    return fem_resolve(w,body,0,0,e,f64_sub(r,d),dt,s);
}
fn fem_sphere_element(w,body,e,dt) {
    if fem_state(e) { return 0; }
    if fem_arity(e)==3 { return fem_sphere_face(w,body,e,load64(e),load64(e+8),load64(e+16),dt); }
    let i=0; let count=0;
    while i<4 {
        let other=fem_neighbor(e,i);
        if !other || fem_state(other) {
            let a=load64(e+((i+1)%4)*8); let b=load64(e+((i+2)%4)*8); let c=load64(e+((i+3)%4)*8);
            count=count+fem_sphere_face(w,body,e,a,b,c,dt);
        }
        i=i+1;
    }
    return count;
}

// Keys have signed integer order, including negative positions and +/-0.
fn fem_key(x) { if x<0 { return -(x&0x7fffffffffffffff); } return x; }
fn fem_empty_box(p) {
    fem_vec(p,0x7fffffffffffffff,0x7fffffffffffffff,0x7fffffffffffffff);
    fem_vec(p+24,0x8000000000000000,0x8000000000000000,0x8000000000000000);
    return 0;
}
fn fem_element_box(p,e) {
    if !e || fem_state(e) { return fem_empty_box(p); }
    let t=fem_half(load64(e+56)); let k=0;
    while k<24 {
        let x=load64(load64(e)+k);
        let lo=x; let hi=x; let i=1;
        while i<fem_arity(e) {
            x=load64(load64(e+i*8)+k);
            if fem_key(x)<fem_key(lo) { lo=x; }
            if fem_key(x)>fem_key(hi) { hi=x; }
            i=i+1;
        }
        store64(p+k,fem_key(f64_sub(lo,t))); store64(p+24+k,fem_key(f64_add(hi,t)));
        k=k+8;
    }
    return 0;
}
fn fem_refit(w) {
    let tree=load64(w+336); let leaves=load64(w+344); let i=0;
    while i<leaves {
        fem_element_box(tree+48*(leaves+i),fem_element(w,i)); i=i+1;
    }
    i=leaves-1;
    while i>0 {
        let p=tree+i*48; let l=tree+i*96; let k=0;
        while k<24 {
            let lo=load64(l+k); let hi=load64(l+k+24);
            if load64(l+k+48)<lo { lo=load64(l+k+48); }
            if load64(l+k+72)>hi { hi=load64(l+k+72); }
            store64(p+k,lo); store64(p+k+24,hi); k=k+8;
        }
        i=i-1;
    }
    return tree;
}
fn fem_tree_contact(w,b,box,index,dt) {
    let p=load64(w+336)+index*48;
    if load64(box+24)<load64(p) || load64(box)>load64(p+24) ||
       load64(box+32)<load64(p+8) || load64(box+8)>load64(p+32) ||
       load64(box+40)<load64(p+16) || load64(box+16)>load64(p+40) { return 0; }
    let leaves=load64(w+344);
    if index>=leaves { return fem_sphere_element(w,b,fem_element(w,index-leaves),dt); }
    return fem_tree_contact(w,b,box,index*2,dt)+fem_tree_contact(w,b,box,index*2+1,dt);
}
fn fem_sphere_box(box,b) {
    let k=0; let r=load64(b+120);
    while k<24 {
        let x=load64(b+k);
        store64(box+k,fem_key(f64_sub(x,r))); store64(box+24+k,fem_key(f64_add(x,r)));
        k=k+8;
    }
    return box;
}

// Refit the mesh AABB tree once and sort only sphere intervals. Iterating
// keys in stable order makes simultaneous contacts deterministic.
fn fem_collide(w,dt) {
    let i=0; let count=0;
    if load64(w+200) {
        while i<fem_node_count(w) {
            let p=fem_node(w,i);
            if load64(p+104) { count=count+fem_floor_contact(w,p,1,dt); }
            i=i+1;
        }
    }
    if !fem_body_count(w) { return count; }
    if fem_element_count(w) { fem_refit(w); }
    let order=load64(w+352); let box=load64(w+104)+768;
    i=0;
    while i<fem_body_count(w) {
        let b=load64(order+i*8);
        if load64(b+144) {
            fem_sphere_box(box,b);
            if fem_element_count(w) { count=count+fem_tree_contact(w,b,box,1,dt); }
            if load64(w+200) { count=count+fem_floor_contact(w,b,0,dt); }
            store64(b+272,fem_key(f64_sub(load64(b),load64(b+120))));
            store64(b+280,fem_key(f64_add(load64(b),load64(b+120))));
        } else { store64(b+272,0x7fffffffffffffff); }
        let j=i;
        while j>0 && load64(load64(order+(j-1)*8)+272)>load64(b+272) {
            store64(order+j*8,load64(order+(j-1)*8)); j=j-1;
        }
        store64(order+j*8,b);
        i=i+1;
    }
    i=0;
    while i<fem_body_count(w) {
        let a=load64(order+i*8); let j=i+1;
        if load64(a+144) {
            while j<fem_body_count(w) && load64(load64(order+j*8)+272)<=load64(a+280) {
                count=count+fem_sphere_pair(w,a,load64(order+j*8),dt);
                j=j+1;
            }
        }
        i=i+1;
    }
    return count;
}
