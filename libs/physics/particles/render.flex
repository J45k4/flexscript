import "particles.flex";

// The host scene and mesh builder use signed Q16 metres. Point records
// occupy 80 bytes: xyz, radius, velocity xyz, kind, serial, material.
fn part_q16(x) { return f64_to_i64_nearest(f64_mul(x,0x40f0000000000000)); }
fn part_qpoint(out,p) {
    return part_vec(out,part_q16(load64(p)),part_q16(load64(p+8)),part_q16(load64(p+16)));
}
fn part_point_count(w,mask) {
    let n=0; let i=0;
    while i<part_count(w) {
        if part_kind(part_at(w,i))&mask { n=n+1; }
        i=i+1;
    }
    return n;
}
fn part_points(w,dst,capacity,mask) {
    if !w || dst<=0 || capacity<0 || part_fault(w) || part_point_count(w,mask)>capacity { return -1; }
    let i=0; let n=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if part_kind(p)&mask {
            let v=part_qpoint(dst+n*80,p);
            store64(v+24,part_q16(part_radius(p))); part_qpoint(v+32,p+24);
            store64(v+56,part_kind(p)); store64(v+64,part_id(p)); store64(v+72,part_material(p));
            n=n+1;
        }
        i=i+1;
    }
    return n;
}
// Fill an existing fx_sim_new buffer with 112-byte sprite samples.
// Size is diameter in mm. The sprite pass owns all graphics work.
fn part_mm(x) { return f64_to_i64_nearest(f64_mul(x,0x408f400000000000)); }
fn part_splats(w,sim,mask,rgb,opacity,stretch,blend) {
    if !w || sim<=0 || part_fault(w) || rgb<0 || rgb>0xffffff || opacity<0 || opacity>1000 ||
       stretch<0 || stretch>1 || blend<0 || blend>3 || part_point_count(w,mask)>load64(sim) { return -1; }
    let i=0; let n=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if part_kind(p)&mask {
            let v=sim+24+n*112;
            part_vec(v,part_mm(load64(p)),part_mm(load64(p+8)),part_mm(load64(p+16)));
            let size=part_mm(part_twice(part_radius(p))); if size<1 { size=1; }
            part_vec(v+24,size,rgb,opacity); part_vec(v+48,0,0,0);
            part_vec(v+72,part_mm(load64(p+24)),part_mm(load64(p+32)),part_mm(load64(p+40)));
            store64(v+96,stretch); store64(v+104,blend); n=n+1;
        }
        i=i+1;
    }
    store64(sim+8,n); store64(sim+16,part_mm(part_time(w))); return n;
}

// Shared writer for sphere patches and liquid isosurfaces. A null buffer
// with zero capacity measures the exact triangle count after quantization.
fn part_writer(s,dst,capacity) {
    if dst<0 || capacity<0 || (!dst && capacity) || capacity>115292150460684697 { return 0; }
    store64(s,dst); store64(s+8,capacity); store64(s+16,0); store64(s+24,0); return s;
}
fn part_written(s) { if load64(s+24) { return -1; } return load64(s+16); }
fn part_triangle(s,a,b,c,id) {
    if load64(s+24) { return 0; }
    let p=s+32; let n=load64(s+16);
    part_qpoint(p,a); part_qpoint(p+24,b); part_qpoint(p+48,c);
    let i=0;
    while i<72 {
        if load64(p+i)< -268435456 || load64(p+i)>=268435456 { store64(s+24,1); return 0; }
        i=i+8;
    }
    let x=load64(p+24)-load64(p); let y=load64(p+32)-load64(p+8); let z=load64(p+40)-load64(p+16);
    let u=load64(p+48)-load64(p); let v=load64(p+56)-load64(p+8); let t=load64(p+64)-load64(p+16);
    if y*t==z*v && z*u==x*t && x*v==y*u { return 0; }
    if load64(s) {
        if n>=load64(s+8) { store64(s+24,1); return 0; }
        let out=load64(s)+80*n;
        i=0; while i<72 { store64(out+i,load64(p+i)); i=i+8; }
        store64(out+72,id);
    }
    store64(s+16,n+1); return 1;
}
fn part_midpoint(out,p,a,b) {
    part_diff(out,a,p); part_axpy(out,part_one(),b); part_axpy(out,part_neg(part_one()),p);
    part_unit(out); part_scale(out,out,part_radius(p)); part_axpy(out,part_one(),p);
    return out;
}
fn part_patch(s,p,a,b,c,detail,t) {
    if !detail { return part_triangle(s,a,b,c,part_material(p)); }
    let ab=part_midpoint(t,p,a,b); let bc=part_midpoint(t+24,p,b,c); let ca=part_midpoint(t+48,p,c,a);
    part_patch(s,p,a,ab,ca,detail-1,t+72); part_patch(s,p,ab,b,bc,detail-1,t+72);
    part_patch(s,p,ca,bc,c,detail-1,t+72); part_patch(s,p,ab,bc,ca,detail-1,t+72);
    return 1;
}
fn part_triangles(w,dst,capacity,mask,detail) {
    if !w || part_fault(w) || detail<0 || detail>2 { return -1; }
    let s=part_writer(w+512,dst,capacity);
    if !s { return -1; }
    let k=0;
    while k<part_count(w) && !load64(s+24) {
        let p=part_at(w,k);
        if part_kind(p)&mask {
            let r=part_radius(p); let i=0;
            while i<8 {
                let a=part_copy(s+112,p); let b=part_copy(s+136,p); let c=part_copy(s+160,p);
                let flip=0;
                if i&1 { part_add(a,part_neg(r)); flip=flip^1; } else { part_add(a,r); }
                if i&2 { part_add(b+8,part_neg(r)); flip=flip^1; } else { part_add(b+8,r); }
                if i&4 { part_add(c+16,part_neg(r)); flip=flip^1; } else { part_add(c+16,r); }
                if flip { part_patch(s,p,a,c,b,detail,s+184); }
                else { part_patch(s,p,a,b,c,detail,s+184); }
                i=i+1;
            }
        }
        k=k+1;
    }
    return part_written(s);
}
