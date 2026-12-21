import "solver.flex";

// A bounded emitter. The destination contains 10 signed words per triangle:
// Q16 XYZ for A, B and C, followed by a positive one-based material handle.
// All geometry is local to the world. The emitter borrows world scratch.
fn fem_writer(w,dst,capacity,cold,hot,threshold) {
    if !w || dst<=0 || capacity<=0 || capacity>115292150460684697 { return 0; }
    if cold<1 { cold=1; }
    if hot<1 { hot=cold; }
    let writer=load64(w+104)+640;
    store64(writer,dst); store64(writer+8,capacity); store64(writer+16,0);
    store64(writer+24,cold); store64(writer+32,hot); store64(writer+40,threshold);
    store64(writer+48,0); store64(writer+56,0);
    return writer;
}
// Optional contiguous material palette at and above threshold. Bins are
// integer kelvins. A cold element always uses the original material.
fn fem_writer_ramp(writer,stepK,count) {
    if !writer || stepK<1 || stepK>100000 || count<1 || count>65535 || load64(writer+32)>65536-count { return 0; }
    store64(writer+48,count); store64(writer+56,stepK); return writer;
}
fn fem_surface_id(writer,temperature) {
    let threshold=load64(writer+40);
    if temperature<threshold { return load64(writer+24); }
    let id=load64(writer+32);
    let count=load64(writer+48);
    if count>1 {
        let k=f64_to_i64_nearest(f64_sub(temperature,threshold))/load64(writer+56);
        if k>=count { k=count-1; }
        id=id+k;
    }
    return id;
}
fn fem_full(writer) { return load64(writer+16)>=load64(writer+8); }
fn fem_q16(x) { return f64_to_i64_nearest(f64_mul(x,0x40f0000000000000)); }
fn fem_write_point(p,a) {
    return fem_vec(p,fem_q16(load64(a)),fem_q16(load64(a+8)),fem_q16(load64(a+16)));
}
fn fem_emit(writer,a,b,c,id) {
    if fem_full(writer) { return 0; }
    let n=load64(writer+16); let p=load64(writer)+n*80;
    fem_write_point(p,a); fem_write_point(p+24,b); fem_write_point(p+48,c);
    // Drop triangles that collapsed during fixed-point quantization.
    let x=load64(p+24)-load64(p); let y=load64(p+32)-load64(p+8); let z=load64(p+40)-load64(p+16);
    let u=load64(p+48)-load64(p); let v=load64(p+56)-load64(p+8); let t=load64(p+64)-load64(p+16);
    if y*t==z*v && z*u==x*t && x*v==y*u { return 0; }
    store64(p+72,id); store64(writer+16,n+1);
    return 1;
}
fn fem_quad(writer,a,b,c,d,id) {
    return fem_emit(writer,a,b,c,id)+fem_emit(writer,a,c,d,id);
}
fn fem_normal_at(w,p) { return load64(w+440)+((p-load64(w))/160)*24; }
fn fem_surface_normals(w) {
    fem_zero(load64(w+440),fem_node_count(w)*24);
    let s=load64(w+104); let i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);
        if !fem_state(e) && fem_arity(e)==3 {
            let a=load64(e); let b=load64(e+8); let c=load64(e+16);
            fem_diff(s,b,a); fem_diff(s+24,c,a);
            let area=fem_cross(s+48,s,s+24);
            fem_axpy(fem_normal_at(w,a),fem_one(),area);
            fem_axpy(fem_normal_at(w,b),fem_one(),area);
            fem_axpy(fem_normal_at(w,c),fem_one(),area);
        }
        i=i+1;
    }
    i=0;
    while i<fem_node_count(w) { fem_unit(load64(w+440)+i*24); i=i+1; }
    return 0;
}
fn fem_shell_points(w,e,s) {
    let i=0;
    while i<3 { fem_vertex(w,e,i,s+i*24); i=i+1; }
    let n=fem_cross(s+144,fem_diff(s+168,s+24,s),fem_diff(s+192,s+48,s));
    if !fem_unit(n) { return 0; }
    let t=fem_half(load64(e+56)); i=0;
    while i<3 {
        let v=s+i*24; let normal=n;
        if !fem_state(e) {
            let smooth=fem_normal_at(w,load64(e+i*8));
            if fem_dot(smooth,smooth)>0 { normal=smooth; }
        }
        fem_copy(v+72,v);
        fem_axpy(v,t,normal); fem_axpy(v+72,fem_neg(t),normal);
        i=i+1;
    }
    return 1;
}
fn fem_emit_shell(w,e,writer,id,pass) {
    let s=load64(w+104);
    if !fem_shell_points(w,e,s) { return 0; }
    if !pass { return fem_emit(writer,s,s+24,s+48,id); }
    fem_emit(writer,s+120,s+96,s+72,id);
    let i=0;
    while i<3 {
        let other=fem_neighbor(e,i);
        if fem_state(e) || !other || fem_state(other) {
            let a=s+24*((i+1)%3); let b=s+24*((i+2)%3);
            fem_quad(writer,a,a+72,b+72,b,id);
        }
        i=i+1;
    }
    return 1;
}
fn fem_emit_tet(w,e,writer,id) {
    let s=load64(w+104); let i=0;
    while i<4 { fem_vertex(w,e,i,s+i*24); i=i+1; }
    i=0;
    while i<4 {
        let other=fem_neighbor(e,i);
        if fem_state(e) || !other || fem_state(other) {
            let a=s+24*((i+1)%4); let b=s+24*((i+2)%4); let c=s+24*((i+3)%4);
            let normal=fem_cross(s+96,fem_diff(s+120,b,a),fem_diff(s+144,c,a));
            let inward=fem_diff(s+168,s+i*24,a);
            if f64_gt(fem_dot(normal,inward),0) { fem_emit(writer,a,c,b,id); }
            else { fem_emit(writer,a,b,c,id); }
        }
        i=i+1;
    }
    return 1;
}
fn fem_sphere_midpoint(out,center,a,b,radius) {
    fem_diff(out,a,center);
    fem_axpy(out,fem_one(),b); fem_axpy(out,fem_neg(fem_one()),center);
    fem_unit(out); fem_scale(out,out,radius); fem_axpy(out,fem_one(),center);
    return out;
}
fn fem_sphere_patch(writer,center,radius,a,b,c,id,depth,s) {
    if fem_full(writer) { return 0; }
    if !depth { return fem_emit(writer,a,b,c,id); }
    let ab=fem_sphere_midpoint(s,center,a,b,radius);
    let bc=fem_sphere_midpoint(s+24,center,b,c,radius);
    let ca=fem_sphere_midpoint(s+48,center,c,a,radius);
    fem_sphere_patch(writer,center,radius,a,ab,ca,id,depth-1,s+72);
    fem_sphere_patch(writer,center,radius,ab,b,bc,id,depth-1,s+72);
    fem_sphere_patch(writer,center,radius,ca,bc,c,id,depth-1,s+72);
    fem_sphere_patch(writer,center,radius,ab,bc,ca,id,depth-1,s+72);
    return 1;
}
fn fem_emit_sphere(w,writer,b,id,depth) {
    if depth<0 || depth>2 { return 0; }
    let s=load64(w+104); let r=load64(b+120);
    let i=0;
    while i<8 {
        let a=fem_copy(s,b); let c=fem_copy(s+24,b); let d=fem_copy(s+48,b);
        let sign=1;
        if i&1 { fem_acc(a,fem_neg(r)); sign=-sign; } else { fem_acc(a,r); }
        if i&2 { fem_acc(c+8,fem_neg(r)); sign=-sign; } else { fem_acc(c+8,r); }
        if i&4 { fem_acc(d+16,fem_neg(r)); sign=-sign; } else { fem_acc(d+16,r); }
        if sign>0 { fem_sphere_patch(writer,b,r,a,c,d,id,depth,s+72); }
        else { fem_sphere_patch(writer,b,r,a,d,c,id,depth,s+72); }
        i=i+1;
    }
    return 1;
}
fn fem_surface_capacity(w,includeBodies) {
    let cap=fem_element_count(w)*8;
    if includeBodies { cap=cap+load64(w+96)*128; }
    return cap;
}
fn fem_surface_emit(w,writer,includeBodies) {
    fem_surface_normals(w);
    let pass=0;
    while pass<2 && !fem_full(writer) {
        let i=0;
        while i<fem_element_count(w) && !fem_full(writer) {
            let e=fem_element(w,i);
            let id=fem_surface_id(writer,fem_temperature(e));
            if fem_state(e)==2 {
                if !pass { fem_emit_sphere(w,writer,fem_fragment(e),id,0); }
            } else if fem_state(e)<2 {
                if fem_arity(e)==3 { fem_emit_shell(w,e,writer,id,pass); }
                else if !pass { fem_emit_tet(w,e,writer,id); }
            }
            i=i+1;
        }
        if !pass && includeBodies {
            i=0;
            while i<fem_body_count(w) && !fem_full(writer) {
                let b=fem_body(w,i);
                if load64(b+144) && !load64(b+136) {
                    let id=load64(writer+24);
                    if load64(b+152) { id=fem_surface_id(writer,load64(b+160)); }
                    fem_emit_sphere(w,writer,b,id,2);
                }
                i=i+1;
            }
        }
        pass=pass+1;
    }
    return load64(writer+16);
}
fn fem_surface_triangles(w,dst,capacity,material,hotMaterial,threshold,includeBodies) {
    let writer=fem_writer(w,dst,capacity,material,hotMaterial,threshold);
    if !writer || !fem_prepare(w) { return 0; }
    return fem_surface_emit(w,writer,includeBodies);
}
