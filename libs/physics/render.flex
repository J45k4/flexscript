// CPU simulation snapshots for the shared scene. The caller owns every
// returned asset and can upload it to RDNA, process it or export it to disk.
import "particles/field.flex";
import "continuum/surface.flex";
import "../assets/surface.flex";
import "../assets/generate.flex";
import "../scene/world.flex";

// FEM and particle fields share 80-byte Q16 triangle records. Keep the
// emitter's winding and material numbers. Smooth only across the requested
// crease cosine and generate a UV set for ordinary textured materials.
fn sim_triangles_asset(triangles,count,materials,crease) {
    if triangles<=0 || count<1 || count>1048576 || materials<1 || materials>65535 ||
        crease< -65536 || crease>65536 {return 0;}
    let a=asset_create(count,materials);if !a {return 0;}
    let corners=alloc(192);if corners<=0 {return asset_free(a);}
    let i=0;
    while i<count {
        let t=triangles+i*80;
        sc_words(corners,t,24);sc_words(corners+64,t+24,24);sc_words(corners+128,t+48,24);
        if !asset_append(a,corners,load64(t+72),0) {
            syscall(11,corners,192,0,0,0,0);return asset_free(a);
        }
        i=i+1;
    }
    syscall(11,corners,192,0,0,0,0);
    if !asset_smooth_normals(a,crease) || !asset_box_uv(a) {return asset_free(a);}
    return a;
}
// A density isosurface faces towards decreasing density. Interpolating
// centred grid differences gives a continuous normal across cell faces,
// independent of the internal tetrahedron diagonals. At grid boundaries or
// stationary points fall back to the area-weighted geometric normal.
fn sim_field_normal(f,p,n,scratch) {
    let a=0;
    while a<24 {
        let t=f64_div(f64_sub(part_ratio(load64(p+a),65536),load64(f+a)),load64(f+24));
        if f64_lt(t,part_one()) || !f64_lt(t,part_i(load64(f+32+a)-2)) {return 0;}
        let k=part_floor(t);let frac=f64_sub(t,part_i(k));
        store64(scratch+a,k);store64(scratch+24+a,frac);store64(scratch+48+a,f64_sub(part_one(),frac));
        a=a+8;
    }
    let sy=load64(f+32)*8;let sz=sy*load64(f+40);
    let s=part_field_at(f,load64(scratch),load64(scratch+8),load64(scratch+16));
    let x=0;let y=0;let z=0;let i=0;
    while i<8 {
        let u=i&1;let v=(i>>1)&1;let w=i>>2;
        let p0=s+u*8+v*sy+w*sz;
        let weight=f64_mul(f64_mul(load64(scratch+48-u*24),load64(scratch+56-v*24)),load64(scratch+64-w*24));
        x=f64_add(x,f64_mul(weight,f64_sub(load64(p0-8),load64(p0+8))));
        y=f64_add(y,f64_mul(weight,f64_sub(load64(p0-sy),load64(p0+sy))));
        z=f64_add(z,f64_mul(weight,f64_sub(load64(p0-sz),load64(p0+sz))));
        i=i+1;
    }
    if !ax_unit64(scratch,x,y,z) || aw_dot(n,scratch)<=0 {return 0;}
    ax_copy(n,scratch,24);return 1;
}
fn sim_liquid_asset(particles,field,iso) {
    if !particles || !field || !part_splat_field(particles,field,2) {return 0;}
    let n=part_field_triangles(field,0,0,iso,1);if n<1 || n>1048576 {return 0;}
    let data=alloc(n*80);if data<=0 {return 0;}
    let result=0;
    if part_field_triangles(field,data,n,iso,1)==n {result=sim_triangles_asset(data,n,1,-65536);}
    if result {
        let i=0;
        while i<n {
            let k=0;
            while k<3 {
                sim_field_normal(field,asset_triangle(result,i)+k*24,asset_normal(result,i,k),data);
                k=k+1;
            }
            i=i+1;
        }
    }
    syscall(11,data,n*80,0,0,0,0);return result;
}
// Material 1 is cold and material 2 is hot. Threshold is binary64 kelvin.
fn sim_fem_asset(solver,threshold,bodies,crease) {
    if !solver || !fem_nonnegative(threshold) || (bodies!=0 && bodies!=1) {return 0;}
    let cap=fem_surface_capacity(solver,bodies);
    if cap<1 || cap>10485760 {return 0;}
    let data=alloc(cap*80);if data<=0 {return 0;}
    let n=fem_surface_triangles(solver,data,cap,1,2,threshold,bodies);
    let result=sim_triangles_asset(data,n,2,crease);
    syscall(11,data,cap*80,0,0,0,0);return result;
}
// Emit analytic spheres. Use each particle's material tag, with a palette
// starting at first. Identity follows the particle serial through reordering.
// The previous centre is a linear velocity estimate for motion guides.
// Return the emitted count, or -1 without changing live counts on failure.
fn sim_spheres(w,particles,mask,first,base,frame_us) {
    if !w || !particles || part_fault(particles) || mask<1 || mask>7 || first<1 ||
       first>load64(w+520) || base<1 || base>4294967295 || frame_us<0 || frame_us>1000000 {return -1;}
    let n=part_point_count(particles,mask);let before=load64(w+512);
    if n>load64(w+528)-before {return -1;}
    if !n {return 0;}
    let data=alloc(n*80);if data<=0 {return -1;}
    let ok=part_points(particles,data,n,mask)==n;let i=0;
    while ok && i<n {
        let p=data+i*80;let mat=first+load64(p+72)-1;let serial=load64(p+64);
        ok=mat>=first && mat<=load64(w+520) && serial>=0 && serial<=4294967295-base &&
            load64(p+24)>0 && load64(p+24)<268435456;
        let j=0;
        while ok && j<24 {
            ok=load64(p+j)>= -268435456 && load64(p+j)<268435456 &&
                load64(p+32+j)>= -2147483647 && load64(p+32+j)<=2147483647;
            j=j+8;
        }
        i=i+1;
    }
    if ok {
        i=0;
        while i<n {
            let p=data+i*80;
            let o=scene_sphere(w,first+load64(p+72)-1,load64(p),load64(p+8),load64(p+16),load64(p+24));
            scene_id(o,base+load64(p+64));let k=0;
            while k<24 {
                store64(o+208+k,load64(p+k)-ax_round(load64(p+32+k)*frame_us,1000000));k=k+8;
            }
            i=i+1;
        }
    }
    syscall(11,data,n*80,0,0,0,0);if !ok {return -1;}return n;
}
// Portable triangle equivalent of the analytic spheres. Use the same
// tessellation at every time sample to retain corner correspondence when
// the particle count and order stay fixed. Materials follow particle tags.
fn sim_sphere_asset(particles,mask,segments,rings) {
    if !particles || part_fault(particles) || mask<1 || mask>7 || segments<3 ||
        rings<2 || segments>65536 || rings>65536 {return 0;}
    let n=part_point_count(particles,mask);
    if !n || n*segments*(rings-1)>1048576 {return 0;}
    let sphere=asset_sphere(65536,segments,rings);if !sphere {return 0;}
    let points=alloc(n*80+192);if points<=0 {return asset_free(sphere);}
    let corners=points+n*80;let materials=1;let i=0;
    let ok=part_points(particles,points,n,mask)==n;
    while ok && i<n {
        let p=points+80*i;
        let r=load64(p+24);
        ok=r>0 && r<268435456 && load64(p+72)>=1 && load64(p+72)<=65535;
        let j=0;
        while ok && j<24 {
            ok=load64(p+j)>= -268435456+r && load64(p+j)<268435456-r;j=j+8;
        }
        materials=ax_max(materials,load64(p+72));i=i+1;
    }
    let a=0;
    if ok {a=asset_create(n*asset_count(sphere),materials);ok=a!=0;}
    i=0;
    while ok && i<n {
        let p=points+80*i;let t=0;
        while ok && t<asset_count(sphere) {
            let j=0;
            while j<3 {
                let c=ax_get(corners+64*j,sphere,t,j);let k=0;
                while k<24 {
                    store64(c+k,load64(p+k)+ax_round(load64(c+k)*load64(p+24),65536));k=k+8;
                }
                j=j+1;
            }
            // Reject triangles collapsed by rounding to the Q16 lattice.
            // Skipping them would change the point-to-face correspondence.
            let x=load64(corners+64)-load64(corners);let y=load64(corners+72)-load64(corners+8);
            let z=load64(corners+80)-load64(corners+16);let u=load64(corners+128)-load64(corners);
            let v=load64(corners+136)-load64(corners+8);let w=load64(corners+144)-load64(corners+16);
            ok=(y*w!=z*v || z*u!=x*w || x*v!=y*u) && asset_append(a,corners,load64(p+72),3);t=t+1;
        }
        i=i+1;
    }
    ax_drop(points,n*80+192);asset_free(sphere);
    if !ok {return asset_free(a);}return a;
}
