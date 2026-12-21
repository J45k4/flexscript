import "support.flex";

fn pc_arena() {
    ft_eq(part_world(0,1),0,"empty capacity");
    ft_eq(part_world(1,-1),0,"negative pair limit");
    ft_eq(part_world(1000001,1),0,"excessive capacity");
    let size=part_world_bytes(3,3);
    let mem=alloc(size+16);
    let i=0; while i<size+16 { store64(mem+i,0x55555555); i=i+8; }
    ft_eq(part_world_init(mem+8,size-1,3,3),0,"short arena");
    let w=part_world_init(mem+8,size,3,3);
    ft_eq(part_count(w),0,"reused arena starts empty");
    ft_eq(part_neighbors(w,0),0,"empty grid");
    ft_eq(part_grain(w,0,0,0,0,part_one()),0,"zero radius");
    ft_eq(part_grain(w,0,0,0,part_one(),part_neg(part_one())),0,"negative mass");
    ft_eq(part_grain(w,f64_nan(),0,0,part_one(),part_one()),0,"invalid coordinate");
    ft_eq(part_plane(w,0,0,0,0),0,"zero normal");
    ft_eq(part_fluid(w,part_one(),part_one(),f64_nan(),0),0,"invalid viscosity");
    i=0;
    while i<3 { ft_ok(part_grain(w,0,0,0,part_one(),part_one()),"valid grain"); i=i+1; }
    ft_eq(part_liquid(w,0,0,0,part_one()),0,"capacity preserved");
    ft_eq(part_at(w,3),0,"particle read limit");
    ft_eq(part_at(w,-1),0,"negative index");
    ft_eq(part_neighbors(w,0),3,"dirty table cleared");
    ft_eq(part_pair(w,3),0,"pair read limit");
    ft_eq(load64(mem),0x55555555,"leading canary");
    ft_eq(load64(mem+size+8),0x55555555,"trailing canary");
    syscall(11,mem,size+16,0,0,0,0);
    return 0;
}
fn pc_rand(i) {
    let a=(i*1103515245+12345)&0x7fffffff;
    return ((a^(a>>13))*2246822519)&0x7fffffff;
}
fn pc_compare_grid(w,fluid) {
    let n=part_count(w);
    let seen=alloc(n*n);
    let count=part_neighbors(w,fluid);
    ft_gt(count,0,"some nearby particles");
    let k=0;
    while k<count {
        let pair=part_pair(w,k);
        let a=part_id(load64(pair))-1; let b=part_id(load64(pair+8))-1;
        ft_eq(load8(seen+n*a+b),0,"unique unordered pair");
        ft_ne(a,b,"no self pair");
        store8(seen+n*a+b,1); store8(seen+n*b+a,1);
        k=k+1;
    }
    let errors=0; let i=0;
    while i<n {
        let a=part_at(w,i); let j=i+1;
        while j<n {
            let b=part_at(w,j); let r=f64_add(part_radius(a),part_radius(b));
            let both=part_kind(a)==2 && part_kind(b)==2;
            if fluid { r=part_twice(r); }
            let wanted=both==fluid && part_dist2(a,b)<=part_sq(r);
            if wanted!=load8(seen+i*n+j) { errors=errors+1; }
            j=j+1;
        }
        i=i+1;
    }
    ft_eq(errors,0,"all pairs agree with exhaustive reference");
    syscall(11,seen,n*n,0,0,0,0);
    return 0;
}
fn pc_grid() {
    ft_eq(part_floor(part_ratio(-3,4)),-1,"negative floor");
    ft_eq(part_floor(part_i(-2)),-2,"exact negative cell");
    let w=part_world(300,6000);
    let i=0;
    while i<300 {
        let x=part_ratio(pc_rand(i*4)%41-20,32);
        let y=part_ratio(pc_rand(i*4+1)%41-20,32);
        let z=part_ratio(pc_rand(i*4+2)%41-20,32);
        let r=part_ratio(1+pc_rand(i*4+3)%3,32);
        if i%2 { part_grain(w,x,y,z,r,part_one()); }
        else { part_liquid(w,x,y,z,r); }
        i=i+1;
    }
    pc_compare_grid(w,0); pc_compare_grid(w,1);
    part_close(w);
    w=part_world(4,4);
    let x=1; while (part_hash(x,0,0)&7)!=(part_hash(0,0,0)&7) { x=x+1; }
    part_grain(w,0,0,0,part_one(),part_one());
    part_grain(w,part_i(-2),0,0,part_one(),part_one());
    part_grain(w,part_i(x*2+1),0,0,part_one(),part_one());
    part_grain(w,part_i(x*2+1),0,0,part_one(),part_one());
    ft_eq(part_neighbors(w,0),2,"hash collision retains exact cells");
    ft_eq(part_neighbors(w,0),2,"same list after rebuild");
    ft_eq(load64(w+104),3,"distinct cells with equal hashes");
    part_close(w);
    return 0;
}
fn pc_bounds() {
    let w=part_world(4096,0);
    let i=0;
    while i<4096 { part_grain(w,part_i(i*4),0,0,part_one(),part_one()); i=i+1; }
    ft_eq(part_neighbors(w,0),0,"sparse cloud");
    ft_lt(part_candidates(w),4096,"sparse cloud visits local cells");
    part_close(w);
    w=part_world(3,2);
    i=0; while i<3 { part_grain(w,0,0,0,part_one(),part_one()); i=i+1; }
    ft_eq(part_neighbors(w,0),-1,"pair overflow reported");
    ft_eq(part_fault(w),1,"pair limit fault");
    ft_eq(part_pairs(w),2,"no out-of-bounds pair");
    part_close(w);
    w=part_world(3,3); part_search_budget(w,1);
    i=0; while i<3 { part_grain(w,0,0,0,part_one(),part_one()); i=i+1; }
    ft_eq(part_neighbors(w,0),-1,"candidate overflow reported");
    ft_eq(part_fault(w),2,"candidate limit fault");
    ft_eq(part_candidates(w),1,"hard candidate limit");
    part_close(w);
    w=part_world(1,1); part_grain(w,part_i(1<<55),0,0,part_one(),part_one());
    ft_eq(part_neighbors(w,0),-1,"unsafe integer conversion rejected");
    ft_eq(part_fault(w),4,"range fault");
    return part_close(w);
}
fn pc_bands() {
    let w=part_world(2049,0);
    part_rigid(w,part_i(128),0,0,part_i(128),0);
    let i=0;
    while i<2048 {
        part_grain(w,part_ratio(-10-i,10),0,0,part_ratio(1,100),part_one()); i=i+1;
    }
    part_search_budget(w,4096);
    ft_eq(part_neighbors(w,0),0,"large collider does not collapse the small-particle search");
    ft_lt(part_candidates(w),2049,"linear sparse search at 12800 to 1 radius ratio");
    ft_gt(load64(w+392),1,"multiple active size bands");
    part_close(w);
    w=part_world(130,10000);
    i=0;
    while i<130 {
        let r=part_ratio(1,1<<(i%36));
        let offset=f64_mul(r,part_ratio(pc_rand(i+600)%241-120,64));
        let x=f64_add(part_i(-2),offset); let y=f64_add(part_i(-1),r);
        if (i/36)%2 { part_liquid(w,x,y,0,r); }
        else { part_grain(w,x,y,0,r,part_one()); }
        i=i+1;
    }
    pc_compare_grid(w,0); pc_compare_grid(w,1);
    part_close(w);
    w=part_world(257,0);
    let x=0;
    while part_count(w)<257 && x<1000000 {
        if !(part_hash(x,0,0)&1023) { part_grain(w,part_i(2*x+1),0,0,part_one(),part_one()); }
        x=x+1;
    }
    ft_eq(part_count(w),257,"constructed colliding keys");
    ft_eq(part_neighbors(w,0),-1,"hard probe length bound");
    ft_eq(part_fault(w),3,"probe failure is visible");
    return part_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("arena validation and guard words") { pc_arena(); }
    if ft_case("contact and liquid neighbours vs all pairs") { pc_grid(); }
    if ft_case("bounded sparse search and explicit overload") { pc_bounds(); }
    if ft_case("multiscale search and adversarial aliases") { pc_bands(); }
    return ft_summary();
}
