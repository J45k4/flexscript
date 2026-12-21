import "support.flex";
import "../../libs/physics/particles/particles.flex";

fn pc_lattice() {
    let w=part_world(125,3000);
    part_fluid(w,part_i(1000),part_i(10),0,0);
    let i=0;
    while i<125 {
        part_liquid(w,part_ratio(i%5-2,10),part_ratio((i/5)%5-2,10),part_ratio(i/25-2,10),part_ratio(1,20));
        i=i+1;
    }
    ft_eq(part_fluid(w,part_i(800),part_i(10),0,0),0,"cannot invalidate rest masses");
    pc_eq(part_total_mass(w),part_i(125),"rest density times volume");
    pc_eq(part_volume(w),part_ratio(1,8),"liquid parcel volume");
    ft_ok(part_sample_density(w),"SPH density");
    let centre=part_density(part_at(w,62)); let corner=part_density(part_at(w,0));
    pc_near(centre,part_i(1000),part_one(),"cubic lattice reproduces target density");
    ft_lt(corner,centre,"free surface has missing neighbours");
    pc_eq(part_pressure(part_at(w,0)),0,"no negative surface pressure");
    let before=part_total_mass(w);
    ft_ok(part_step(w,part_ratio(1,1000)),"step uniform lattice");
    pc_eq(part_total_mass(w),before,"mass invariant");
    pc_eq(part_kinetic(w),0,"uncompressed lattice at rest");
    return part_close(w);
}
fn pc_liquid_pairs() {
    let w=part_world(2,1);
    part_fluid(w,part_one(),part_i(5),part_ratio(1,50),0);
    let a=part_liquid(w,0,0,0,part_ratio(1,2));
    let b=part_liquid(w,part_ratio(3,2),0,0,part_one());
    part_velocity(a,part_i(3),part_i(2),0); part_velocity(b,part_i(-1),part_i(-4),0);
    let s=alloc(72); part_momentum(w,s); part_angular(w,s+24);
    let before=part_kinetic(w);
    ft_ok(part_step(w,part_ratio(1,100)),"viscous exchange");
    ft_lt(part_kinetic(w),before,"viscous energy decay");
    pc_vec(part_momentum(w,s+48),load64(s),load64(s+8),load64(s+16),"viscous momentum");
    pc_vec(part_angular(w,s+48),load64(s+24),load64(s+32),load64(s+40),"viscous angular momentum");
    part_fluid(w,part_one(),part_i(5),0,part_one());
    part_velocity(a,0,0,0); part_velocity(b,0,0,0);
    part_vec(a,0,0,0); part_vec(b,part_ratio(9,4),0,0);
    part_step(w,part_ratio(1,100));
    ft_ok(f64_gt(load64(a+24),0) && f64_lt(load64(b+24),0),"outer cohesion attracts liquid");
    pc_vec(part_momentum(w,s),0,0,0,"cohesion balances at mixed resolution");
    part_vec(a,0,0,0); part_vec(b,0,0,0);
    part_velocity(a,0,0,0); part_velocity(b,0,0,0);
    part_step(w,part_ratio(1,100));
    ft_gt(part_dist2(a,b),0,"coincident samples separate");
    pc_vec(part_momentum(w,s),0,0,0,"coincidence momentum");
    syscall(11,s,72,0,0,0,0);
    return part_close(w);
}
fn pc_compression() {
    let w=part_world(27,400);
    let i=0;
    while i<27 {
        part_liquid(w,part_ratio(i%3-1,16),part_ratio((i/3)%3-1,16),part_ratio(i/9-1,16),part_ratio(1,20));
        i=i+1;
    }
    let s=alloc(24);
    part_fluid(w,part_i(1000),part_i(10),0,0);
    ft_ok(part_step(w,part_ratio(1,1000)),"compressed volume");
    ft_gt(part_pressure(part_at(w,13)),0,"positive excess pressure");
    ft_ok(f64_lt(load64(part_at(w,0)+24),0),"left expands");
    ft_ok(f64_gt(load64(part_at(w,26)+24),0),"right expands");
    pc_vec(part_momentum(w,s),0,0,0,"central pressure impulses cancel");
    pc_vec(part_angular(w,s),0,0,0,"pressure angular momentum");
    pc_vec(part_at(w,13)+24,0,0,0,"symmetric central particle");
    syscall(11,s,24,0,0,0,0);
    return part_close(w);
}
fn pc_refined_rest() {
    let w=part_world(188,18000);
    let i=0;
    while i<125 {
        part_liquid(w,part_ratio(i%5-2,10),part_ratio((i/5)%5-2,10),part_ratio(i/25-2,10),part_ratio(1,20));
        i=i+1;
    }
    part_focus(w,0,0,0,part_ratio(45,1000),part_ratio(1,10),2);
    ft_eq(part_adapt(w),9,"refine one lattice parcel by four in each axis");
    ft_eq(part_count(w),188,"mixed 4 to 1 interface");
    ft_ok(part_sample_density(w),"mixed kernel density");
    let peak=0; i=0;
    while i<part_count(w) {
        peak=part_max(peak,part_density(part_at(w,i))); i=i+1;
    }
    pc_near(peak,part_i(1000),part_one(),"no false overpressure at fine samples");
    ft_gt(part_advance(w,part_ratio(1,250)),10,"refined acoustic time scale");
    pc_eq(part_kinetic(w),0,"change of resolution creates no spray at rest");
    pc_eq(part_total_mass(w),part_i(125),"mixed liquid mass");
    part_focus(w,0,0,0,0,0,0);
    ft_ok(part_step(w,part_ratio(1,1000)),"step after coarsening");
    ft_eq(part_count(w),125,"original liquid resolution");
    pc_eq(part_kinetic(w),0,"coarsening returns to rest");
    return part_close(w);
}
fn pc_slope() {
    let w=part_world(2,1);
    let a=part_liquid(w,part_ratio(3,2),0,0,part_ratio(1,2));
    let b=part_liquid(w,0,0,0,part_one());
    let h=part_ratio(3,2); let n=part_vec(alloc(24),part_one(),0,0);
    let slope=part_kernel_pair(a,b,n,h,h);
    let eps=part_ratio(1,100000);
    store64(a,f64_sub(h,eps)); let lo=part_kernel_pair(a,b,0,load64(a),h);
    store64(a,f64_add(h,eps)); let hi=part_kernel_pair(a,b,0,load64(a),h);
    ft_gt(slope,0,"mixed kernel has repulsive pressure gradient");
    pc_near(slope,f64_div(f64_sub(lo,hi),part_twice(eps)),part_ratio(1,100000000),"kernel gradient agrees with finite differences");
    syscall(11,n,24,0,0,0,0); return part_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("liquid lattice and free boundary") { pc_lattice(); }
    if ft_case("viscosity, cohesion and coincidence") { pc_liquid_pairs(); }
    if ft_case("symmetric SPH expansion") { pc_compression(); }
    if ft_case("rest across a four-to-one liquid interface") { pc_refined_rest(); }
    if ft_case("virtual octant kernel derivative") { pc_slope(); }
    return ft_summary();
}
