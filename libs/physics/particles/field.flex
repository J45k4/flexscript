import "render.flex";

// A separate render grid samples a dimensionless volume fraction. Origin
// is the first grid vertex. Scalars are x-fastest binary64 words at +1024.
fn part_field_bytes(nx,ny,nz) {
    if nx<2 || ny<2 || nz<2 || nx>512 || ny>512 || nz>512 || nx*ny*nz>16777216 { return 0; }
    return 1024+nx*ny*nz*8;
}
fn part_field_init(f,bytes,nx,ny,nz,x,y,z,dx) {
    let size=part_field_bytes(nx,ny,nz);
    if f<=0 || !size || bytes<size || !part_finite3(x,y,z) || !part_positive(dx) { return 0; }
    part_vec(f,x,y,z); store64(f+24,dx); part_vec(f+32,nx,ny,nz); store64(f+56,size);
    // Keep distinct cuts off the endpoints after Q16 conversion. Without
    // this small guard three vertices near a grid corner can round onto
    // the same line, leaving an unmatched edge on the neighbouring face.
    store64(f+728,part_min(0x3fd0000000000000,f64_div(0x3f00000000000000,dx)));
    part_zero(f+1024,size-1024); return f;
}
fn part_field_new(nx,ny,nz,x,y,z,dx) {
    let size=part_field_bytes(nx,ny,nz);
    if !size || !part_finite3(x,y,z) || !part_positive(dx) { return 0; }
    return part_field_init(alloc(size),size,nx,ny,nz,x,y,z,dx);
}
fn part_field_close(f) {
    if !f { return 0; }
    return syscall(11,f,load64(f+56),0,0,0,0);
}
fn part_field_count(f) { return (load64(f+56)-1024)/8; }
fn part_field_at(f,i,j,k) {
    if i<0 || j<0 || k<0 || i>=load64(f+32) || j>=load64(f+40) || k>=load64(f+48) { return 0; }
    return f+1024+8*(i+load64(f+32)*(j+load64(f+40)*k));
}
fn part_field_coord(f,axis,i) { return f64_add(load64(f+axis),f64_mul(load64(f+24),part_i(i))); }
fn part_field_bound(f,axis,value) {
    let q=f64_div(f64_sub(value,load64(f+axis)),load64(f+24));
    let n=load64(f+32+axis);
    if q<=0 { return 0; }
    if q>=part_i(n) { return n; }
    return part_floor(q);
}
fn part_deposit(f,p) {
    let h=part_twice(part_radius(p)); let support=part_twice(h);
    let volume=part_cube(h);
    if part_kind(p)!=2 { volume=f64_mul(0x4010c152382d7366,part_cube(part_radius(p))); }
    let low=f+672; let high=low+24; let k=0;
    while k<24 {
        let c=load64(p+k); let n=load64(f+32+k);
        let lo=part_field_bound(f,k,f64_sub(c,support)); let hi=part_field_bound(f,k,f64_add(c,support));
        if hi<n { hi=hi+1; }
        if lo>=hi { return 0; }
        store64(low+k,lo); store64(high+k,hi); k=k+8;
    }
    let bound=part_sq(support);
    let z=load64(low+16);
    while z<load64(high+16) {
        let dz2=part_sq(f64_sub(part_field_coord(f,16,z),load64(p+16)));
        let y=load64(low+8);
        while y<load64(high+8) {
            let yz2=f64_add(dz2,part_sq(f64_sub(part_field_coord(f,8,y),load64(p+8))));
            if yz2<bound {
                let x=load64(low); let slot=part_field_at(f,x,y,z);
                while x<load64(high) {
                    let d2=f64_add(yz2,part_sq(f64_sub(part_field_coord(f,0,x),load64(p))));
                    if d2<bound { part_add(slot,f64_mul(volume,part_kernel(f64_sqrt(d2),h))); }
                    slot=slot+8; x=x+1;
                }
            }
            y=y+1;
        }
        z=z+1;
    }
    return 1;
}
fn part_splat_field(w,f,mask) {
    if !w || !f || part_fault(w) { return 0; }
    part_zero(f+1024,load64(f+56)-1024);
    let i=0;
    while i<part_count(w) {
        let p=part_at(w,i);
        if part_kind(p)&mask { part_deposit(f,p); }
        i=i+1;
    }
    return 1;
}
// Q12 occupancy in the low lane of one scene volume word per vertex.
fn part_field_q12(f,dst,capacity) {
    if !f || dst<=0 || capacity<part_field_count(f) { return -1; }
    let i=0;
    while i<part_field_count(f) {
        let u=f64_to_i64_nearest(f64_mul(load64(f+1024+i*8),0x40b0000000000000));
        if u>65535 { u=65535; }
        store64(dst+i*8,u); i=i+1;
    }
    return i;
}

// Six tetrahedra on the 000-111 diagonal. Neighbouring cubes agree on
// every shared face diagonal. Interpolate from high density to low for
// identical arithmetic on shared edges, including the two-triangle case.
fn part_cut(f,out,inside,outside,iso) {
    let a=load64(inside+24); let b=load64(outside+24);
    let t=f64_div(f64_sub(a,iso),f64_sub(a,b));
    let margin=load64(f+728);
    t=part_max(margin,part_min(f64_sub(part_one(),margin),t));
    part_diff(out,outside,inside); part_scale(out,out,t); part_axpy(out,part_one(),inside);
    return out;
}
fn part_oriented(f,a,b,c,inside,outside,id) {
    let u=part_diff(f+576,b,a); let v=part_diff(f+600,c,a);
    let n=part_cross(f+624,u,v);
    if f64_lt(part_dot(n,part_diff(u,outside,inside)),0) { return part_triangle(f+64,a,c,b,id); }
    return part_triangle(f+64,a,b,c,id);
}
fn part_tetra(f,a,b,c,d,iso,id) {
    let list=f+448; let hi=0; let lo=3; let k=0;
    while k<4 {
        let p=a;
        if k==1 { p=b; } else if k==2 { p=c; } else if k==3 { p=d; }
        if load64(p+24)>=iso { store64(list+8*hi,p); hi=hi+1; }
        else { store64(list+8*lo,p); lo=lo-1; }
        k=k+1;
    }
    if !hi || hi==4 { return 0; }
    let h=load64(list); let l=load64(list+24);
    let x=part_cut(f,f+480,h,l,iso);
    if hi==1 {
        let y=part_cut(f,f+504,h,load64(list+8),iso);
        let z=part_cut(f,f+528,h,load64(list+16),iso);
        return part_oriented(f,x,y,z,h,l,id);
    }
    if hi==3 {
        let y=part_cut(f,f+504,load64(list+8),l,iso);
        let z=part_cut(f,f+528,load64(list+16),l,iso);
        return part_oriented(f,x,y,z,h,l,id);
    }
    let y=part_cut(f,f+504,h,load64(list+16),iso);
    let z=part_cut(f,f+528,load64(list+8),load64(list+16),iso);
    let t=part_cut(f,f+552,load64(list+8),l,iso);
    part_oriented(f,x,y,z,h,l,id); part_oriented(f,x,z,t,h,l,id); return 1;
}
fn part_cube_cut(f,base,x,y,z,iso,id) {
    let v=f+192; let mask=0; let k=0;
    let dy=load64(f+32); let dz=dy*load64(f+40);
    while k<8 {
        let value=load64(base+8*((k&1)+((k>>1)&1)*dy+(k>>2)*dz));
        store64(v+k*32+24,value);
        if value>=iso { mask=mask|(1<<k); }
        k=k+1;
    }
    if !mask || mask==255 { return 0; }
    k=0;
    while k<8 {
        part_vec(v+k*32,part_field_coord(f,0,x+(k&1)),part_field_coord(f,8,y+((k>>1)&1)),part_field_coord(f,16,z+(k>>2)));
        k=k+1;
    }
    let d=v+224;
    part_tetra(f,v,v+32,v+96,d,iso,id); part_tetra(f,v,v+96,v+64,d,iso,id);
    part_tetra(f,v,v+64,v+192,d,iso,id); part_tetra(f,v,v+192,v+128,d,iso,id);
    part_tetra(f,v,v+128,v+160,d,iso,id); part_tetra(f,v,v+160,v+32,d,iso,id);
    return 1;
}
fn part_field_triangles(f,dst,capacity,iso,id) {
    if !f || !part_positive(iso) || id<1 || id>65535 || !part_writer(f+64,dst,capacity) { return -1; }
    let z=0;
    while z+1<load64(f+48) {
        let y=0;
        while y+1<load64(f+40) {
            let x=0; let base=part_field_at(f,0,y,z);
            while x+1<load64(f+32) {
                part_cube_cut(f,base,x,y,z,iso,id);
                if load64(f+88) { return -1; }
                x=x+1; base=base+8;
            }
            y=y+1;
        }
        z=z+1;
    }
    return part_written(f+64);
}
