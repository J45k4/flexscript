// CPU binary64, using the same portable arithmetic and existing native
// lowerings as libs/cad/linalg.flex. No device, FFI or graphics dependency.
import "../../../lib/gpu.flex";
import "../../../lib/f64-math.flex";

fn fem_i(n) { return f64_from_i64(n); }
fn fem_ratio(num,den) { return f64_div(fem_i(num),fem_i(den)); }
fn fem_one() { return 0x3ff0000000000000; }
fn fem_half(x) { return f64_mul(0x3fe0000000000000,x); }
fn fem_twice(x) { return f64_add(x,x); }
fn fem_neg(x) { return x^0x8000000000000000; }
fn fem_sq(x) { return f64_mul(x,x); }
fn fem_min(a,b) { if f64_lt(a,b) { return a; } return b; }
fn fem_max(a,b) { if f64_gt(a,b) { return a; } return b; }
// With finite inputs the low word order is monotone for x >= 0.
fn fem_sat(x) {
    if x<=0 { return 0; }
    if x>=fem_one() { return fem_one(); }
    return x;
}
fn fem_positive(x) { return x>0 && f64_is_finite(x); }
fn fem_nonnegative(x) { return f64_is_finite(x) && !f64_lt(x,0); }
fn fem_acc(p,v) { return store64(p,f64_add(load64(p),v)); }
fn fem_zero(p,bytes) {
    let i=0;
    while i<bytes { store64(p+i,0); i=i+8; }
    return p;
}
fn fem_vec(out,x,y,z) {
    store64(out,x); store64(out+8,y); store64(out+16,z); return out;
}
fn fem_copy(out,p) { return fem_vec(out,load64(p),load64(p+8),load64(p+16)); }
fn fem_diff(out,a,b) {
    return fem_vec(out,f64_sub(load64(a),load64(b)),f64_sub(load64(a+8),load64(b+8)),
                   f64_sub(load64(a+16),load64(b+16)));
}
fn fem_scale(out,p,k) {
    return fem_vec(out,f64_mul(load64(p),k),f64_mul(load64(p+8),k),f64_mul(load64(p+16),k));
}
fn fem_axpy(p,a,x) {
    fem_acc(p,f64_mul(a,load64(x)));
    fem_acc(p+8,f64_mul(a,load64(x+8)));
    fem_acc(p+16,f64_mul(a,load64(x+16)));
    return p;
}
fn fem_dot(a,b) {
    return f64_add(f64_add(f64_mul(load64(a),load64(b)),f64_mul(load64(a+8),load64(b+8))),
                   f64_mul(load64(a+16),load64(b+16)));
}
fn fem_cross(out,a,b) {
    return fem_vec(out,
        f64_sub(f64_mul(load64(a+8),load64(b+16)),f64_mul(load64(a+16),load64(b+8))),
        f64_sub(f64_mul(load64(a+16),load64(b)),f64_mul(load64(a),load64(b+16))),
        f64_sub(f64_mul(load64(a),load64(b+8)),f64_mul(load64(a+8),load64(b))));
}
fn fem_length(v) { return f64_sqrt(fem_dot(v,v)); }
fn fem_unit(v) {
    let len=fem_length(v);
    if !fem_positive(len) { return 0; }
    fem_scale(v,v,f64_div(fem_one(),len));
    return len;
}
fn fem_finite3(p) {
    return f64_is_finite(load64(p)) && f64_is_finite(load64(p+8)) && f64_is_finite(load64(p+16));
}

// One contiguous arena. Capacities include a reserved rigid slot per element,
// so fracture, melting, stepping and surface extraction need no allocations.
// World +0,24,48,72: node, element, interface, rigid arrays (ptr,count,cap).
// +96 number of user spheres, +104 scratch, +112 bytes, +120 prepared.
// +128 gravity, +152 restitution, +160 friction, +168 plane n, +192 offset,
// +200 plane enabled, +208 linear drag, +216 elastic dt estimate.
// +224 ticks, +232 fault, +240 breaks, +248 melts, +256 ablated mass,
// +264 ablated enthalpy, +272 ablated momentum, +296 plastic dissipation,
// +304 contact dissipation, +312 contacts, +320 materials, +328 count,
// +336 tree, +344 leaf capacity, +352 body order, +360 plane heat loss,
// +368 thermal step estimate, +376 simulation time, +384 face table,
// +392 face mask, +400 mechanical energy lost to fragment projection,
// +408 convective h, +416 ambient K, +424 net heat to ambient,
// +432 viscous dissipation, +440 area-weighted shell normals,
// +448 borrowed event buffer, +456 used, +464 slots, +472 dropped,
// +480 time offset for end-of-step thermal events.
fn fem_pow2(n) { let a=1; while a<n { a=a*2; } return a; }
fn fem_world_bytes(nodes,elements,spheres) {
    if nodes<0 || nodes>1000000 || elements<0 || elements>1000000 || spheres<0 || spheres>1000000 { return 0; }
    if nodes+elements+spheres==0 { return 0; }
    return 2048+32*192+nodes*(160+24)+elements*(416+2*112)+(elements+spheres)*(288+8)
           +fem_pow2(elements)*2*48+fem_pow2(8*elements)*8;
}
fn fem_world_init(w,bytes,nodes,elements,spheres) {
    let size=fem_world_bytes(nodes,elements,spheres);
    if !size || bytes<size || w<=0 { return 0; }
    fem_zero(w,512);
    store64(w+104,w+512); store64(w+112,size);
    store64(w+320,w+2048);
    let next=w+2048+32*192;
    store64(w,next); store64(w+16,nodes); next=next+nodes*160;
    store64(w+440,next); next=next+nodes*24;
    store64(w+24,next); store64(w+40,elements); next=next+elements*416;
    store64(w+48,next); store64(w+64,2*elements); next=next+2*elements*112;
    store64(w+72,next); store64(w+88,spheres+elements); next=next+(spheres+elements)*288;
    store64(w+352,next); next=next+(spheres+elements)*8;
    let leaves=fem_pow2(elements);
    store64(w+336,next); store64(w+344,leaves); next=next+2*leaves*48;
    store64(w+384,next); store64(w+392,fem_pow2(8*elements)-1);
    store64(w+152,fem_ratio(1,5)); store64(w+160,fem_ratio(2,5));
    store64(w+416,fem_i(293));
    return w;
}
fn fem_world(nodes,elements,spheres) {
    let size=fem_world_bytes(nodes,elements,spheres);
    if !size { return 0; }
    return fem_world_init(alloc(size),size,nodes,elements,spheres);
}
// Only for a native Linux world returned by fem_world.
fn fem_close(w) { if !w { return 0; } return syscall(11,w,load64(w+112),0,0,0,0); }

fn fem_node_count(w) { return load64(w+8); }
fn fem_element_count(w) { return load64(w+32); }
fn fem_body_count(w) { return load64(w+80); }
fn fem_node(w,i) {
    if i<0 || i>=fem_node_count(w) { return 0; }
    return load64(w)+i*160;
}
fn fem_element(w,i) {
    if i<0 || i>=fem_element_count(w) { return 0; }
    return load64(w+24)+i*416;
}
fn fem_body(w,i) {
    if i<0 || i>=fem_body_count(w) { return 0; }
    return load64(w+72)+i*288;
}
fn fem_fault(w) { return load64(w+232); }
fn fem_breaks(w) { return load64(w+240); }
fn fem_melts(w) { return load64(w+248); }
fn fem_vapor_mass(w) { return load64(w+256); }
fn fem_vapor_energy(w) { return load64(w+264); }
fn fem_contacts(w) { return load64(w+312); }
fn fem_step_limit(w) { return load64(w+216); }
fn fem_heat_limit(w) { return load64(w+368); }
fn fem_time(w) { return load64(w+376); }

// Material +0 rho, +8 E, +16 nu, +24 2*mu, +32 lambda. +40 yield,
// +48 hardening, +56 damage onset, +64 failure, +72 edge strain limit.
// +80 k, +88 c, +96 Tref, +104 Tm, +112 Tb, +120 Lm, +128 Lv, +136 alpha.
// +144 heat fraction, +152 strain damping time, +160 bend multiplier,
// +168 thermal softening fraction, +176 used, +184 owning world.
fn fem_material(w,rho,young,nu) {
    let n=load64(w+328);
    if load64(w+120) || n>=32 || !fem_positive(rho) || !fem_positive(young) ||
       !f64_gt(nu,fem_neg(fem_one())) || !f64_lt(nu,0x3fe0000000000000) { return 0; }
    let m=fem_zero(load64(w+320)+n*192,192);
    let twiceMu=f64_div(young,f64_add(fem_one(),nu));
    let lam=f64_div(f64_mul(twiceMu,nu),f64_sub(fem_one(),fem_twice(nu)));
    if !fem_positive(twiceMu) || !f64_is_finite(lam) { return 0; }
    store64(m,rho); store64(m+8,young); store64(m+16,nu);
    store64(m+24,twiceMu); store64(m+32,lam);
    store64(m+88,fem_i(500)); store64(m+96,fem_i(293));
    store64(m+104,fem_i(1800)); store64(m+112,fem_i(3100));
    store64(m+120,fem_i(270000)); store64(m+128,fem_i(6000000));
    store64(m+144,fem_ratio(9,10)); store64(m+160,fem_one());
    store64(m+184,w); store64(w+328,n+1);
    return m;
}
fn fem_plasticity(m,yieldStress,hardening,onset,failure,edgeLimit) {
    if !m || load64(m+176) || !fem_nonnegative(yieldStress) || !fem_nonnegative(hardening) ||
       !fem_nonnegative(onset) || !fem_nonnegative(failure) || !fem_nonnegative(edgeLimit) ||
       (failure && (!yieldStress || !f64_gt(failure,onset))) { return 0; }
    store64(m+40,yieldStress); store64(m+48,hardening);
    store64(m+56,onset); store64(m+64,failure); store64(m+72,edgeLimit);
    return 1;
}
fn fem_thermal(m,k,cp,reference,melt,boil,fusion,vapor,expansion) {
    if !m || load64(m+176) || !fem_nonnegative(k) || !fem_positive(cp) ||
       !fem_nonnegative(reference) || !fem_positive(melt) || !fem_positive(boil) ||
       !f64_lt(reference,melt) || !f64_lt(melt,boil) || !fem_positive(fusion) ||
       !fem_positive(vapor) || !f64_is_finite(expansion) { return 0; }
    store64(m+80,k); store64(m+88,cp); store64(m+96,reference);
    store64(m+104,melt); store64(m+112,boil); store64(m+120,fusion);
    store64(m+128,vapor); store64(m+136,expansion);
    return 1;
}
fn fem_response(m,dampingTime,bendScale,heatFraction,softening) {
    if !m || load64(m+176) || !fem_nonnegative(dampingTime) || !fem_nonnegative(bendScale) ||
       !fem_nonnegative(heatFraction) || heatFraction>fem_one() ||
       !fem_nonnegative(softening) || softening>fem_one() { return 0; }
    store64(m+152,dampingTime); store64(m+160,bendScale);
    store64(m+144,heatFraction); store64(m+168,softening);
    return 1;
}

// Node +0 x, +24 v, +48 internal force, +72 X, +96 lumped mass,
// +104 inverse mass, +112 pinned, +120 external force, +144 incidence.
fn fem_add_node(w,x,y,z) {
    let n=fem_node_count(w);
    if load64(w+120) || n>=load64(w+16) || !f64_is_finite(x) || !f64_is_finite(y) || !f64_is_finite(z) { return 0; }
    let p=fem_zero(load64(w)+n*160,160);
    fem_vec(p,x,y,z); fem_copy(p+72,p);
    store64(w+8,n+1); return p;
}
fn fem_inverse(p) {
    let mass=load64(p+96);
    if !load64(p+144) { mass=0; store64(p+96,0); }
    let inv=0;
    if mass>0 && !load64(p+112) { inv=f64_div(fem_one(),mass); }
    store64(p+104,inv); return inv;
}
fn fem_pin(p,on) {
    store64(p+112,on!=0);
    if on { fem_vec(p+24,0,0,0); }
    fem_inverse(p); return p;
}
fn fem_velocity(p,vx,vy,vz) { fem_vec(p+24,vx,vy,vz); return p; }
fn fem_load(p,fx,fy,fz) { fem_vec(p+120,fx,fy,fz); return p; }
fn fem_mass(p) { return load64(p+96); }
fn fem_gravity(w,x,y,z) { fem_vec(w+128,x,y,z); return w; }
fn fem_contact_settings(w,restitution,friction,drag) {
    if !fem_nonnegative(restitution) || restitution>fem_one() ||
       !fem_nonnegative(friction) || !fem_nonnegative(drag) { return 0; }
    store64(w+152,restitution); store64(w+160,friction); store64(w+208,drag);
    return 1;
}
// Plane normal points into the permitted half space. Offset in metres.
fn fem_plane(w,nx,ny,nz,offset) {
    let q=fem_vec(load64(w+104),nx,ny,nz);
    if !fem_unit(q) || !f64_is_finite(offset) { return 0; }
    fem_copy(w+168,q); store64(w+192,offset); store64(w+200,1); return 1;
}
fn fem_plane_off(w) { store64(w+200,0); return w; }
fn fem_ambient(w,h,temperature) {
    if !fem_nonnegative(h) || !fem_nonnegative(temperature) { return 0; }
    store64(w+408,h); store64(w+416,temperature); return 1;
}

// Solid sphere +0 center, +24 velocity, +48 spin, +72 quaternion xyzw,
// +104 mass, +112 inverse mass, +120 radius, +128 inverse inertia,
// +136 source element, +144 live, +152 heat capacity in J/K, +160 T,
// +168 W/K contact conductance, +176 body-space fragment corners.
fn fem_body_inertia(b,mass,radius,inertia) {
    store64(b+104,mass); store64(b+120,radius);
    if mass>0 {
        store64(b+112,f64_div(fem_one(),mass));
        store64(b+128,f64_div(fem_one(),inertia));
    }
    return b;
}
fn fem_body_new(w) {
    let n=fem_body_count(w);
    if n>=load64(w+88) { return 0; }
    let b=fem_zero(load64(w+72)+n*288,288);
    store64(b+96,fem_one()); store64(b+144,1);
    store64(load64(w+352)+n*8,b); store64(w+80,n+1);
    return b;
}
fn fem_sphere(w,x,y,z,radius,mass) {
    if load64(w+96)>=load64(w+88)-load64(w+40) || !fem_positive(radius) ||
       !fem_nonnegative(mass) || !f64_is_finite(x) || !f64_is_finite(y) || !f64_is_finite(z) { return 0; }
    let b=fem_body_new(w);
    fem_vec(b,x,y,z);
    store64(w+96,load64(w+96)+1);
    return fem_body_inertia(b,mass,radius,f64_mul(0x3fd999999999999a,f64_mul(mass,fem_sq(radius))));
}
fn fem_sphere_heat(b,capacity,temperature,conductance) {
    if !b || load64(b+136) || !fem_positive(capacity) || !fem_nonnegative(temperature) ||
       !fem_nonnegative(conductance) { return 0; }
    store64(b+152,capacity); store64(b+160,temperature); store64(b+168,conductance); return 1;
}
