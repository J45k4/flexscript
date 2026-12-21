import "support.flex";
import "../../libs/physics/continuum/demo.flex";

fn ct_valid_soup(data,count,cold,hot) {
    let i=0;
    while i<count {
        let p=data+i*80; let id=load64(p+72);
        if id!=cold && id!=hot { return 0; }
        let j=0;
        while j<72 {
            if load64(p+j)< -64*65536 || load64(p+j)>64*65536 { return 0; }
            j=j+8;
        }
        let x=load64(p+24)-load64(p); let y=load64(p+32)-load64(p+8); let z=load64(p+40)-load64(p+16);
        let u=load64(p+48)-load64(p); let v=load64(p+56)-load64(p+8); let t=load64(p+64)-load64(p+16);
        if x*v==y*u && y*t==z*v && z*u==x*t { return 0; }
        i=i+1;
    }
    return 1;
}
fn ct_hot_count(data,count,id) {
    let i=0; let n=0;
    while i<count {
        if load64(data+i*80+72)==id { n=n+1; }
        i=i+1;
    }
    return n;
}
fn ct_same_point(a,b) {
    return load64(a)==load64(b) && load64(a+8)==load64(b+8) && load64(a+16)==load64(b+16);
}
fn ct_point_hash(p) {
    return (load64(p)*73856093)^(load64(p+8)*19349663)^(load64(p+16)*83492791);
}
// Test closure using the exported Q16 coordinates. Every oriented edge
// must have a reverse mate after a crack opens or a chip starts rotating.
fn ct_closed_surface(w,dst,cap) {
    let n=fem_surface_triangles(w,dst,cap,7,11,fem_i(650),1);
    if !n { return 0; }
    let slots=fem_pow2(6*n); let table=alloc(slots*24); let i=0;
    while i<n {
        let tri=dst+80*i; let j=0;
        while j<3 {
            let a=tri+j*24; let b=tri+((j+1)%3)*24;
            let hash=ct_point_hash(a)+ct_point_hash(b);
            let slot=(hash^(hash>>19))&(slots-1); let search=1;
            while search {
                let p=table+slot*24; search=0;
                if !load64(p) {
                    store64(p,a); store64(p+8,b); store64(p+16,1);
                } else if ct_same_point(a,load64(p)) && ct_same_point(b,load64(p+8)) {
                    store64(p+16,load64(p+16)+1);
                } else if ct_same_point(b,load64(p)) && ct_same_point(a,load64(p+8)) {
                    store64(p+16,load64(p+16)-1);
                } else { slot=(slot+1)&(slots-1); search=1; }
            }
            j=j+1;
        }
        i=i+1;
    }
    i=0;
    while i<slots { if load64(table+i*24+16) { return 0; } i=i+1; }
    return 1;
}
fn ct_prefix(state,data,check,capacity,total) {
    let expected=capacity;
    if total<capacity { expected=total; }
    store64(check-8,0x12345678abcdefff);
    store64(check+80*capacity,0x7643210101234567);
    ft_eq(fem_demo_triangles(state,check,capacity,7,11),expected,"capacity is measured in complete triangles");
    ft_eq(load64(check-8),0x12345678abcdefff,"untouched prefix guard");
    ft_eq(load64(check+80*capacity),0x7643210101234567,"untouched suffix guard");
    ft_bytes_eq(data,check,80*expected,"stable prefix");
    return 0;
}
fn ct_export_bounds() {
    let state=fem_demo_new(); ft_require(state,"demo initialized");
    let cap=fem_demo_capacity();
    let data=alloc(80*cap); let check=alloc(80*cap+16)+8;
    ft_ok(ct_closed_surface(fem_demo_world(state),data,cap),"initial panel and sphere are closed");
    let n=fem_demo_triangles(state,data,cap,7,11);
    ft_ok(n>2000 && n<=cap,"detailed panel surface");
    ft_ok(ct_valid_soup(data,n,7,11),"finite, nondegenerate Q16 triangles and valid material IDs");
    ft_eq(ct_hot_count(data,n,11),128,"only the geodesic projectile starts hot");
    ft_eq(fem_demo_triangles(0,check,cap,7,11),0,"null state");
    ft_eq(fem_demo_triangles(state,0,cap,7,11),0,"null destination");
    ft_eq(fem_demo_triangles(state,check,-1,7,11),0,"negative capacity");
    ft_eq(fem_demo_triangles(state,check,0x7fffffffffffffff,7,11),0,"byte overflow rejected");
    ct_prefix(state,data,check,0,n); ct_prefix(state,data,check,1,n);
    ct_prefix(state,data,check,599,n); ct_prefix(state,data,check,601,n);
    ct_prefix(state,data,check,727,n); ct_prefix(state,data,check,731,n);
    ct_prefix(state,data,check,1535,n); ct_prefix(state,data,check,n-1,n);
    ct_prefix(state,data,check,n,n); ct_prefix(state,data,check,cap,n);
    ft_eq(fem_demo_triangles(state,check,cap,0,-1),n,"invalid IDs have a valid fallback");
    ft_eq(ct_hot_count(check,n,1),n,"all fallback IDs are one-based");
    fem_demo_show_projectile(state,0);
    ft_eq(fem_demo_triangles(state,check,cap,7,11),n-128,"optional projectile exclusion");
    ft_eq(ct_hot_count(check,n-128,11),0,"initial wall is cold");
    // A clamped boundary stays near +/- 2 m by +/- 1.5 m.
    let x=0; let y=0; let z=0; let k=0;
    while k<n-128 {
        let p=check+k*80; let j=0;
        while j<72 {
            let ax=load64(p+j); let ay=load64(p+j+8); let az=load64(p+j+16);
            if ax<0 { ax=-ax; } if ay<0 { ay=-ay; } if az<0 { az=-az; }
            if ax>x { x=ax; } if ay>y { y=ay; } if az>z { z=az; }
            j=j+24;
        }
        k=k+1;
    }
    ft_ok(x>=2*65536 && x<137626 && y>=98304 && y<104858 && z<6554,"local-space dimensions and Q16 scale");
    ft_ok(!fem_demo_step(state,-1) && fem_demo_step(state,0),"delta validation");
    return fem_demo_close(state);
}
fn ct_replay() {
    let state=fem_demo_new(); let w=fem_demo_world(state); let ball=fem_demo_projectile(state);
    let cap=fem_demo_capacity(); let data=alloc(cap*80); let check=alloc(cap*80+16)+8;
    let mass=fem_total_mass(w);
    ft_ok(fem_node_count(w)==336 && fem_element_count(w)==600,"simulation resolution");
    ft_ok(f64_gt(load64(ball+16),0) && f64_lt(load64(ball+40),0),"approach from positive Z");
    ft_ok(fem_demo_step(state,700) && !fem_breaks(w) && !fem_contacts(w),"no scripted pre-impact breaks");
    ft_ok(fem_demo_step(state,200) && fem_contacts(w)>0,"contact drives the event");
    ft_ok(fem_breaks(w)>15 && fem_breaks(w)<100,"localized structural failure");
    ft_ok(fem_melts(w)>0 && fem_melts(w)<fem_breaks(w),"mixed solid fragments and molten beads");
    ft_ok(f64_lt(load64(ball+16),0) && f64_gt(load64(ball+40),fem_i(-4)),"body passes through and loses speed");
    ft_ok(fem_demo_step(state,273),"post-impact flight");
    ft_ok(ct_closed_surface(w,data,cap),"closed exterior, fracture walls, spinning shards and beads");
    let n=fem_demo_triangles(state,data,cap,7,11);
    ft_ok(n>2268 && n<cap && ct_valid_soup(data,n,7,11),"exposed edges, intact rim and nondegenerate debris");
    ft_ok(ct_hot_count(data,n,11)>128,"heated metal visible separately from the projectile");
    let minZ=0; let flying=0; let i=0;
    while i<fem_element_count(w) {
        let e=fem_element(w,i);
        if fem_fragment(e) {
            let z=load64(fem_fragment(e)+16);
            minZ=fem_min(minZ,z);
            if f64_lt(z,fem_ratio(-1,2)) { flying=flying+1; }
        }
        i=i+1;
    }
    ft_ok(flying>=10 && f64_lt(minZ,fem_i(-1)),"debris travels behind panel");
    ct_eq(f64_add(fem_total_mass(w),fem_vapor_mass(w)),mass,"mass balance after impact");
    ct_prefix(state,data,check,128,n); ct_prefix(state,data,check,n-1,n); ct_prefix(state,data,check,cap,n);
    let other=fem_demo_new(); i=0;
    while i<1173 {
        let chunk=1+(i*29+17)%71;
        if i+chunk>1173 { chunk=1173-i; }
        if !fem_demo_step(other,chunk) { ft_fail("partitioned step"); }
        if i%3==0 { fem_demo_triangles(other,check,217,7,11); }
        i=i+chunk;
    }
    ft_eq(fem_demo_triangles(other,check,cap,7,11),n,"same count with uneven render cadence");
    ft_bytes_eq(data,check,n*80,"replay is byte-identical across tick partition and intervening exports");
    ft_eq(fem_breaks(fem_demo_world(other)),fem_breaks(w),"repeatable fracture count");
    ft_eq(fem_total_heat(fem_demo_world(other)),fem_total_heat(w),"repeatable thermal state");
    fem_demo_close(other);
    ft_ok(fem_demo_step(state,1827) && fem_check(w) && !fem_fault(w),"three seconds remain finite");
    ct_eq(fem_time(w),fem_i(3),"delta milliseconds accumulated once");
    ct_eq(f64_add(fem_total_mass(w),fem_vapor_mass(w)),mass,"mass balance after settling");
    n=fem_demo_triangles(state,check,cap,7,11);
    ft_ok(n<=cap && ct_valid_soup(check,n,7,11),"settled geometry is bounded");
    return fem_demo_close(state);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("bounded triangle soup, units and material IDs") { ct_export_bounds(); ft_end(); }
    if ft_case("impact, debris, melting, settling and deterministic replay") { ct_replay(); ft_end(); }
    return ft_summary();
}
