import "support.flex";
import "../../libs/physics/particles/particles.flex";

fn pc_fast() {
    let w=part_world(2,1);
    let p=part_grain(w,part_i(-1),0,0,part_ratio(1,20),part_one());
    let b=part_rigid(w,0,0,0,part_ratio(1,10),0);
    part_surface(p,0,0,0,part_one()); part_surface(b,0,0,0,part_one());
    part_velocity(p,part_i(100),0,0);
    ft_ok(part_settings(w,2,0,part_one()),"long nominal step");
    ft_eq(part_advance(w,0),0,"zero elapsed");
    ft_eq(part_advance(w,part_i(-1)),-1,"negative time rejected");
    ft_eq(part_step(w,f64_nan()),0,"NaN step rejected");
    ft_eq(part_ticks(w),0,"no elapsed ticks");
    ft_gt(part_advance(w,part_ratio(1,50)),90,"velocity bound subdivides crossing");
    pc_eq(part_time(w),part_ratio(1,50),"elapsed time");
    pc_vec(p+24,part_i(-100),0,0,"fast grain rebounds");
    ft_ok(f64_lt(load64(p),part_i(-1)),"no tunnelling");
    pc_vec(b,0,0,0,"external sample fixed");
    pc_vec(part_reaction(b),part_i(200),0,0,"sample receives accumulated impulse");
    part_clear_reaction(b);
    pc_vec(part_reaction(b),0,0,0,"consumed sample reaction");
    return part_close(w);
}
fn pc_stack() {
    let w=part_world(4,6);
    let floor=part_plane(w,0,part_one(),0,0);
    part_gravity(w,0,part_ratio(-981,100),0);
    part_settings(w,16,part_one(),part_ratio(1,240));
    let i=0;
    while i<4 {
        part_grain(w,0,part_ratio(1+2*i,10),0,part_ratio(1,10),part_one()); i=i+1;
    }
    ft_ge(part_advance(w,part_i(2)),480,"two seconds of loading");
    ft_eq(part_fault(w),0,"no numerical fault");
    ft_ok(f64_lt(part_kinetic(w),part_ratio(1,1000)),"settled stack");
    i=0;
    while i<4 {
        pc_near(load64(part_at(w,i)+8),part_ratio(1+2*i,10),part_ratio(1,500),"bounded stack penetration"); i=i+1;
    }
    let s=alloc(24);
    part_momentum(w,s); part_axpy(s,part_one(),part_reaction(floor));
    pc_vec(s,0,part_ratio(-7848,100),0,"wall impulse accounts for gravity");
    syscall(11,s,24,0,0,0,0);
    return part_close(w);
}
fn pc_incline(rough) {
    let w=part_world(1,0);
    let wall=part_plane(w,part_i(3),part_i(4),0,0);
    let p=part_grain(w,part_ratio(3,50),part_ratio(4,50),0,part_ratio(1,10),part_one());
    let mu=part_i(rough);
    part_surface(wall,mu,mu,mu,0); part_surface(p,mu,mu,mu,0);
    part_gravity(w,0,part_ratio(-981,100),0);
    ft_ge(part_advance(w,part_one()),240,"incline integrated");
    let travel=f64_sub(load64(p),part_ratio(3,50));
    part_close(w);
    return travel;
}
fn pc_resolution() {
    let w=part_world(8,28);
    let plane=part_plane(w,0,part_one(),0,0);
    let p=part_grain(w,0,part_one(),0,part_one(),part_i(8));
    part_surface(plane,0,0,0,part_one()); part_surface(p,0,0,0,part_one());
    part_velocity(p,0,part_i(-1),0);
    part_settings(w,1,0,part_one());
    part_focus(w,0,0,0,part_i(2),part_i(3),1);
    ft_ok(part_step(w,part_ratio(1,100)),"automatic refinement and contact");
    ft_eq(part_count(w),8,"simulated children");
    pc_eq(load64(part_child(p,0)+32),part_one(),"lower half rebounds independently");
    pc_eq(load64(part_child(p,2)+32),part_i(-1),"upper half continues down");
    pc_eq(load64(part_reaction(plane)+8),part_i(-8),"only lower half contacts");
    pc_eq(part_kinetic(w),part_i(4),"elastic impact over octet");
    part_close(w);
    w=part_world(8,28); p=part_grain(w,part_i(-3),0,0,part_ratio(1,10),part_one());
    part_velocity(p,part_i(2),0,0);
    part_focus(w,0,0,0,part_one(),part_i(2),1);
    ft_gt(part_advance(w,part_ratio(3,2)),0,"enter focus");
    ft_eq(part_count(w),8,"moving parcel refined");
    ft_gt(part_advance(w,part_ratio(3,2)),0,"leave focus");
    ft_eq(part_count(w),1,"moving parcel coarsened");
    ft_eq(part_splits(w),1,"no split chatter");
    ft_eq(part_merges(w),1,"no merge chatter");
    pc_vec(p,part_i(3),0,0,"translation invariant through moving resolution");
    return part_close(w);
}
fn pc_release() {
    let w=part_world(60,1770);
    let floor=part_plane(w,0,part_one(),0,0);
    part_plane(w,part_one(),0,0,0);
    part_plane(w,0,0,part_one(),0);
    part_plane(w,0,0,part_i(-1),part_ratio(-3,10));
    part_fluid(w,part_i(1000),part_i(10),part_ratio(1,1000),part_ratio(7,100));
    part_gravity(w,0,part_ratio(-981,100),0);
    let i=0;
    while i<60 {
        part_liquid(w,part_ratio(1+2*(i%4),20),part_ratio(1+2*((i/4)%5),20),part_ratio(1+2*(i/20),20),part_ratio(1,20));
        i=i+1;
    }
    let s=alloc(24); part_center(w,s);
    pc_vec(s,part_ratio(1,5),part_ratio(1,4),part_ratio(3,20),"initial column");
    ft_gt(part_advance(w,part_ratio(2,5)),200,"acoustic substeps");
    part_center(w,s);
    ft_gt(load64(s),part_ratio(1,4),"unconfined front spreads horizontally");
    ft_lt(load64(s+8),part_ratio(1,5),"free surface falls");
    pc_near(load64(s+16),part_ratio(3,20),part_ratio(1,100),"channel symmetry");
    pc_eq(part_total_mass(w),part_i(60),"no mass loss at open front");
    ft_ok(f64_lt(load64(part_reaction(floor)+8),0),"floor supports liquid");
    let minY=part_one(); let maxX=0; i=0;
    while i<60 {
        let p=part_at(w,i);
        minY=part_min(minY,load64(p+8)); maxX=part_max(maxX,load64(p)); i=i+1;
    }
    ft_ok(f64_ge(minY,part_ratio(49,1000)),"no floor leakage");
    ft_gt(maxX,part_ratio(3,5),"front advances beyond the old column");
    ft_ok(part_check(w),"release remains finite");
    syscall(11,s,24,0,0,0,0);
    return part_close(w);
}
fn pc_mixed() {
    let w=part_world(2,1);
    let p=part_liquid(w,0,part_ratio(11,100),0,part_ratio(1,20));
    let b=part_grain(w,0,0,0,part_ratio(1,20),part_one());
    part_velocity(p,0,part_i(-2),0);
    ft_gt(part_advance(w,part_ratio(1,100)),0,"mixed step");
    pc_eq(load64(p+32),part_i(-1),"water transfers impulse to solid");
    pc_eq(load64(b+32),part_i(-1),"grain recoils");
    pc_eq(load64(part_reaction(b)+8),part_i(-1),"grain records liquid reaction");
    return part_close(w);
}
fn pc_follow() {
    let w=part_world(10,45);
    let far=part_world(1,0); let foreign=part_rigid(far,0,0,0,part_one(),0);
    let a=part_grain(w,part_i(-2),0,0,part_ratio(1,10),part_one());
    let b=part_grain(w,part_i(2),0,0,part_ratio(1,10),part_one());
    let body=part_rigid(w,part_i(-2),part_ratio(1,2),0,part_ratio(1,10),0);
    ft_eq(part_follow(w,foreign,part_one(),part_i(2),1),0,"foreign anchor refused");
    ft_eq(part_follow(w,a,part_one(),part_i(2),1),0,"refinable anchor refused");
    ft_ok(part_follow(w,body,part_one(),part_ratio(3,2),1),"track non-refining obstacle");
    part_velocity(body,part_i(4),0,0);
    ft_eq(part_adapt(w),1,"refine around first position");
    ft_ok(!part_live(a) && part_live(b),"initial active zone");
    ft_gt(part_advance(w,part_one()),0,"move the refinement zone");
    ft_ok(part_live(a) && !part_live(b),"detail follows rigid sphere");
    ft_eq(part_deferred(w),0,"merged slots available for second region");
    ft_eq(part_count(w),10,"constant budget");
    pc_eq(part_total_mass(w),part_i(2),"mass as focus moves");
    part_close(far); return part_close(w);
}
// End-to-end invariant across simultaneous contacts with unequal masses,
// spin, changing resolution and no external impulse or energy source.
fn pc_cloud() {
    let w=part_world(960,7200);
    part_focus(w,0,0,0,part_ratio(12,100),part_ratio(18,100),1);
    let i=0;
    while i<120 {
        let x=part_ratio((i%6)*2-5,20);
        let y=part_ratio(((i/6)%5)*2-4,20);
        let z=part_ratio((i/30)*2-3,20);
        let p=part_grain(w,x,y,z,part_ratio(42+(i*17)%7,1000),part_ratio(2+(i*13)%6,3));
        part_scale(p+24,p,part_i(-4));
        part_spin(p,part_i((i%5)-2),part_i((i%3)-1),part_i((i%7)-3));
        i=i+1;
    }
    let s=alloc(72); let mass=part_total_mass(w);
    part_momentum(w,s); part_center(w,s+24);
    let initial=part_kinetic(w); let previous=initial;
    let monotone=1; let dt=part_ratio(1,1000); i=0;
    while i<100 && part_step(w,dt) {
        let energy=f64_add(part_kinetic(w),part_unresolved(w));
        if f64_gt(f64_sub(energy,previous),part_ratio(1,100000000)) { monotone=0; }
        previous=energy; i=i+1;
    }
    ft_eq(i,100,"dense cloud step count");
    ft_gt(part_splits(w),0,"impact refinement");
    ft_eq(part_deferred(w),0,"no exhaustion");
    ft_gt(part_contacts(w),100,"many simultaneous contacts");
    ft_ok(monotone,"no kinetic plus reserve energy creation");
    ft_lt(previous,initial,"dissipative grain impacts");
    pc_eq(part_total_mass(w),mass,"cloud mass");
    pc_vec(part_momentum(w,s+48),load64(s),load64(s+8),load64(s+16),"closed cloud momentum");
    part_axpy(s+24,f64_div(part_time(w),mass),s);
    pc_vec(part_center(w,s+48),load64(s+24),load64(s+32),load64(s+40),"centre of mass follows free flight");
    syscall(11,s,72,0,0,0,0);
    return part_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("adaptive flight limit and sample reaction") { pc_fast(); }
    if ft_case("four-grain bearing load and rest") { pc_stack(); }
    if ft_case("friction resists sliding down an incline") {
        pc_near(pc_incline(0),part_ratio(23544,10000),part_ratio(1,50),"frictionless projected acceleration");
        ft_ok(f64_lt(pc_incline(2),part_ratio(1,10)),"high friction and rolling resistance arrest flow");
    }
    if ft_case("local child impact and moving refinement band") { pc_resolution(); }
    if ft_case("free-surface column release in a channel") { pc_release(); }
    if ft_case("liquid-grain momentum exchange") { pc_mixed(); }
    if ft_case("moving rigid focus reuses a fixed capacity") { pc_follow(); }
    if ft_case("dissipation and centre of mass during dense adaptive impact") { pc_cloud(); }
    return ft_summary();
}
