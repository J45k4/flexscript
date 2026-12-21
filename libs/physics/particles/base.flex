// CPU particle dynamics. Scalars are IEEE binary64 words, SI units, +Y up.
// gpu.flex registers the existing native f64 operations. No GPU is required.
import "../../../lib/gpu.flex";

fn part_i(x) { return f64_from_i64(x); }
fn part_ratio(a,b) { return f64_div(part_i(a),part_i(b)); }
fn part_one() { return 0x3ff0000000000000; }
fn part_neg(x) { return x^0x8000000000000000; }
fn part_half(x) { return f64_mul(x,0x3fe0000000000000); }
fn part_twice(x) { return f64_add(x,x); }
fn part_sq(x) { return f64_mul(x,x); }
fn part_cube(x) { return f64_mul(part_sq(x),x); }
fn part_min(x,y) { if f64_lt(x,y) { return x; } return y; }
fn part_max(x,y) { if f64_gt(x,y) { return x; } return y; }
fn part_positive(x) { return x>0 && f64_is_finite(x); }
fn part_nonneg(x) { return f64_is_finite(x) && !f64_lt(x,0); }
fn part_finite3(x,y,z) { return f64_is_finite(x) && f64_is_finite(y) && f64_is_finite(z); }
fn part_floor(x) {
    let n=f64_to_i64_trunc(x);
    if x<0 && f64_lt(x,part_i(n)) { n=n-1; }
    return n;
}
fn part_zero(p,size) {
    let i=0;
    while i<size { store64(p+i,0); i=i+8; }
    return p;
}
fn part_add(p,x) { store64(p,f64_add(load64(p),x)); return p; }
fn part_vec(p,x,y,z) { store64(p,x); store64(p+8,y); store64(p+16,z); return p; }
fn part_copy(p,q) { return part_vec(p,load64(q),load64(q+8),load64(q+16)); }
fn part_diff(p,a,b) {
    return part_vec(p,f64_sub(load64(a),load64(b)),f64_sub(load64(a+8),load64(b+8)),f64_sub(load64(a+16),load64(b+16)));
}
fn part_scale(p,a,t) {
    return part_vec(p,f64_mul(load64(a),t),f64_mul(load64(a+8),t),f64_mul(load64(a+16),t));
}
fn part_axpy(p,t,a) {
    part_add(p,f64_mul(t,load64(a)));
    part_add(p+8,f64_mul(t,load64(a+8)));
    part_add(p+16,f64_mul(t,load64(a+16)));
    return p;
}
fn part_dot(a,b) {
    return f64_add(f64_add(f64_mul(load64(a),load64(b)),f64_mul(load64(a+8),load64(b+8))),f64_mul(load64(a+16),load64(b+16)));
}
fn part_cross(p,a,b) {
    return part_vec(p,
        f64_sub(f64_mul(load64(a+8),load64(b+16)),f64_mul(load64(a+16),load64(b+8))),
        f64_sub(f64_mul(load64(a+16),load64(b)),f64_mul(load64(a),load64(b+16))),
        f64_sub(f64_mul(load64(a),load64(b+8)),f64_mul(load64(a+8),load64(b))));
}
fn part_len(a) { return f64_sqrt(part_dot(a,a)); }
fn part_dist2(a,b) {
    return f64_add(f64_add(part_sq(f64_sub(load64(a),load64(b))),part_sq(f64_sub(load64(a+8),load64(b+8)))),
                   part_sq(f64_sub(load64(a+16),load64(b+16))));
}
fn part_unit(p) {
    let d=part_len(p);
    if !part_positive(d) { return 0; }
    part_scale(p,p,f64_div(part_one(),d)); return d;
}

// One fixed arena. Each internal node replaces one live particle by eight,
// so capacity N needs at most floor((N-1)/7) additional dormant records.
// World +0,8 live and pair budgets, +16 bytes, +24 pool, +32 high water,
// +40 free list, +48,56 roots and count, +64,72 active leaves and count.
// +80,88 cell table and mask, +96,104 occupied slots and count, +112,120
// pairs and count, +128,136 candidate tests and limit, +144 grid epoch,
// +152 cell width, +160 fault, +168 time, +176 ticks, +184 next serial.
// +192 gravity, +216 sweeps, +224 bounce cutoff, +232 max dt, +240 rho0,
// +248 sound speed, +256 kinematic viscosity, +264 cohesion coefficient.
// +272 focus, +296,304 inner/outer radii, +312 depth, +320 merge speed,
// +328 focus enabled, +336,344,352 splits, merges and deferred splits.
// +360 contacts, +368 planes, +376 liquid roots, +384 pair high water,
// +392 occupied grid levels, +400 optional rigid focus anchor.
// +512..1535 scratch. +1536..6655 holds up to 16 planes.
fn part_table_size(cap) { let n=2; while n<2*cap { n=n*2; } return n; }
fn part_world_bytes(cap,pairs) {
    if cap<1 || cap>1000000 || pairs<0 || pairs>32000000 { return 0; }
    return 6656+(cap+(cap-1)/7)*320+cap*24+48*part_table_size(cap)+pairs*16;
}
fn part_world_init(w,bytes,cap,pairs) {
    let size=part_world_bytes(cap,pairs);
    if w<=0 || !size || bytes<size { return 0; }
    part_zero(w,512);
    store64(w,cap); store64(w+8,pairs); store64(w+16,size);
    let next=w+6656; store64(w+24,next); next=next+(cap+(cap-1)/7)*320;
    store64(w+48,next); store64(w+64,next+cap*8); store64(w+96,next+cap*16);
    next=next+cap*24;
    let slots=part_table_size(cap);
    store64(w+80,part_zero(next,slots*48)); store64(w+88,slots-1);
    store64(w+112,next+slots*48);
    store64(w+136,64*cap+16*pairs);
    store64(w+216,4); store64(w+224,part_ratio(1,10)); store64(w+232,part_ratio(1,240));
    store64(w+240,part_i(1000)); store64(w+248,part_i(20));
    store64(w+256,part_ratio(1,1000000));
    return w;
}
fn part_world(cap,pairs) {
    let size=part_world_bytes(cap,pairs);
    if !size { return 0; }
    return part_world_init(alloc(size),size,cap,pairs);
}
fn part_close(w) {
    if !w { return 0; }
    return syscall(11,w,load64(w+16),0,0,0,0);
}
fn part_count(w) { return load64(w+72); }
fn part_root_count(w) { return load64(w+56); }
fn part_at(w,i) {
    if i<0 || i>=part_count(w) { return 0; }
    return load64(load64(w+64)+i*8);
}
fn part_root(w,i) {
    if i<0 || i>=part_root_count(w) { return 0; }
    return load64(load64(w+48)+i*8);
}
fn part_fault(w) { return load64(w+160); }
fn part_fail(w,code) { if !part_fault(w) { store64(w+160,code); } return 0; }
fn part_time(w) { return load64(w+168); }
fn part_ticks(w) { return load64(w+176); }
fn part_contacts(w) { return load64(w+360); }
fn part_peak_pairs(w) { return load64(w+384); }
fn part_splits(w) { return load64(w+336); }
fn part_merges(w) { return load64(w+344); }
fn part_deferred(w) { return load64(w+352); }
fn part_gravity(w,x,y,z) {
    if !part_finite3(x,y,z) { return 0; }
    part_vec(w+192,x,y,z); return w;
}
fn part_settings(w,sweeps,cutoff,maxDt) {
    if sweeps<1 || sweeps>64 || !part_nonneg(cutoff) || !part_positive(maxDt) { return 0; }
    store64(w+216,sweeps); store64(w+224,cutoff); store64(w+232,maxDt); return w;
}
fn part_fluid(w,rho,sound,viscosity,cohesion) {
    if !part_positive(rho) || !part_positive(sound) || !part_nonneg(viscosity) || !part_nonneg(cohesion) ||
       (load64(w+376) && rho!=load64(w+240)) { return 0; }
    store64(w+240,rho); store64(w+248,sound); store64(w+256,viscosity); store64(w+264,cohesion);
    return w;
}

// Particle +0 position, +24 velocity, +48 angular velocity, +72 mass,
// +80 inverse mass, +88 radius, +96 inverse inertia, +104 type mask,
// +112 level, +120 serial, +128 parent, +136..192 children (plane normal
// at +136 for walls), +200 grid/free link, +208 density, +216 pressure,
// +224,248 accumulated contact impulse and angular impulse about centre,
// +272 unresolved energy, +280..304 static/dynamic/rolling friction and
// restitution, +312 one-based render material.
fn part_kind(p) { return load64(p+104); }
fn part_mass(p) { return load64(p+72); }
fn part_radius(p) { return load64(p+88); }
fn part_level(p) { return load64(p+112); }
fn part_id(p) { return load64(p+120); }
fn part_parent(p) { return load64(p+128); }
fn part_child(p,i) {
    if i<0 || i>=8 || part_kind(p)>=4 { return 0; }
    return load64(p+136+8*i);
}
fn part_live(p) { return p && part_kind(p) && part_kind(p)!=8 && !load64(p+136); }
fn part_density(p) { return load64(p+208); }
fn part_pressure(p) { return load64(p+216); }
fn part_reaction(p) { return p+224; }
fn part_torque(p) { return p+248; }
fn part_clear_reaction(p) { part_zero(p+224,48); return p; }
fn part_material(p) { return load64(p+312); }
fn part_tag(p,id) {
    if !part_live(p) || id<1 || id>65535 { return 0; }
    store64(p+312,id); return p;
}
fn part_velocity(p,x,y,z) {
    if !p || (!part_live(p) && part_kind(p)!=8) || !part_finite3(x,y,z) { return 0; }
    part_vec(p+24,x,y,z); return p;
}
fn part_spin(p,x,y,z) {
    if !part_live(p) || !part_finite3(x,y,z) { return 0; }
    part_vec(p+48,x,y,z); return p;
}
fn part_surface(p,stick,slide,rolling,bounce) {
    if !p || (!part_live(p) && part_kind(p)!=8) || !part_nonneg(stick) || !part_nonneg(slide) || f64_gt(slide,stick) ||
       !part_nonneg(rolling) || !part_nonneg(bounce) || f64_gt(bounce,part_one()) { return 0; }
    store64(p+280,stick); store64(p+288,slide); store64(p+296,rolling); store64(p+304,bounce);
    return p;
}
fn part_default_surface(p) {
    return part_surface(p,part_ratio(3,5),part_ratio(9,20),part_ratio(1,10),part_ratio(1,10));
}
fn part_inertia(m,r) { return f64_mul(0x3fd999999999999a,f64_mul(m,part_sq(r))); }
fn part_take(w) {
    let p=load64(w+40);
    if p { store64(w+40,load64(p+200)); }
    else {
        let n=load64(w+32);
        p=load64(w+24)+n*320; store64(w+32,n+1);
    }
    part_zero(p,320);
    store64(w+184,load64(w+184)+1); store64(p+120,load64(w+184));
    return p;
}
fn part_release(w,p) {
    store64(p+104,0); store64(p+200,load64(w+40)); store64(w+40,p); return 0;
}
fn part_size(p,m,r) {
    store64(p+72,m); store64(p+88,r);
    if m>0 {
        store64(p+80,f64_div(part_one(),m));
        store64(p+96,f64_div(part_one(),part_inertia(m,r)));
    }
    return p;
}
fn part_valid_size(m,r) {
    return part_positive(r) && part_positive(m) && part_positive(part_inertia(m,r)) &&
           part_positive(f64_div(part_one(),part_inertia(m,r))) && part_positive(f64_div(part_one(),m));
}
fn part_new(w,type,x,y,z,r,m) {
    let n=part_count(w);
    if type!=1 && type!=2 && type!=4 { return 0; }
    if n>=load64(w) || !part_finite3(x,y,z) || !part_positive(r) || !part_positive(part_sq(r)) || part_fault(w) { return 0; }
    if !(type==4 && f64_eq(m,0)) && !part_valid_size(m,r) { return 0; }
    let p=part_size(part_take(w),m,r);
    part_vec(p,x,y,z); store64(p+104,type); store64(p+312,1);
    if type==2 {
        store64(w+376,load64(w+376)+1);
        store64(p+208,load64(w+240));
    } else { part_default_surface(p); }
    let k=part_root_count(w);
    store64(load64(w+48)+8*k,p); store64(w+56,k+1);
    store64(load64(w+64)+8*n,p); store64(w+72,n+1);
    return p;
}
fn part_grain(w,x,y,z,r,m) { return part_new(w,1,x,y,z,r,m); }
fn part_liquid(w,x,y,z,r) { return part_new(w,2,x,y,z,r,f64_mul(load64(w+240),part_cube(part_twice(r)))); }
// A zero-mass sphere moves at the prescribed velocity and reports reactions.
fn part_rigid(w,x,y,z,r,m) { return part_new(w,4,x,y,z,r,m); }
fn part_plane(w,nx,ny,nz,offset) {
    let k=load64(w+368);
    if k>=16 || part_fault(w) || !f64_is_finite(offset) || !part_finite3(nx,ny,nz) { return 0; }
    let p=part_zero(w+1536+320*k,320);
    let n=part_vec(p+136,nx,ny,nz);
    if !part_unit(n) { return 0; }
    part_scale(p,n,offset); store64(p+104,8);
    store64(w+368,k+1); return part_default_surface(p);
}
