import "support.flex";
import "../../libs/physics/particles/contact.flex";
import "../../libs/physics/particles/measure.flex";

fn pc_two_body() {
    let w=part_world(2,1);
    let a=part_grain(w,part_i(-1),0,0,part_one(),part_i(2));
    let b=part_rigid(w,part_one(),0,0,part_one(),part_one());
    part_velocity(a,part_i(3),0,0); part_velocity(b,part_i(-1),0,0);
    part_surface(a,0,0,0,part_ratio(1,2)); part_surface(b,0,0,0,part_ratio(1,2));
    let s=alloc(72);
    pc_vec(part_momentum(w,s),part_i(5),0,0,"incident momentum");
    ft_gt(part_collide(w),0,"spheres touch");
    pc_vec(a+24,part_one(),0,0,"analytic unequal mass collision");
    pc_vec(b+24,part_i(3),0,0,"finite rigid mass recoils");
    pc_vec(part_momentum(w,s),part_i(5),0,0,"collision momentum");
    pc_eq(part_kinetic(w),part_ratio(11,2),"coefficient of restitution energy");
    pc_vec(part_reaction(a),part_i(-4),0,0,"first impulse");
    pc_vec(part_reaction(b),part_i(4),0,0,"reaction");
    ft_gt(part_collide(w),0,"still tangent");
    pc_vec(a+24,part_one(),0,0,"separating pair receives no pull");
    part_vec(a,0,0,0); part_vec(b,0,0,0);
    part_velocity(a,0,0,0); part_velocity(b,0,0,0);
    part_collide(w);
    pc_eq(part_dist2(a,b),part_i(4),"coincident spheres separate");
    pc_vec(part_center(w,s),0,0,0,"repair preserves centre of mass");
    pc_eq(part_kinetic(w),0,"repair creates no kinetic energy");
    syscall(11,s,72,0,0,0,0);
    return part_close(w);
}
fn pc_friction() {
    let w=part_world(1,0);
    let a=part_grain(w,part_i(2),part_one(),0,part_one(),part_i(2));
    let plane=part_plane(w,0,part_i(7),0,0);
    ft_eq(part_surface(a,0,part_one(),0,0),0,"invalid dynamic coefficient");
    ft_eq(part_surface(a,0,0,0,part_i(2)),0,"superelastic restitution rejected");
    part_surface(a,part_i(3),part_one(),0,0); part_surface(plane,part_i(3),part_one(),0,0);
    part_velocity(a,part_i(7),part_i(-1),0);
    part_collide(w);
    pc_vec(a+24,part_i(5),0,0,"sticking impulse");
    pc_vec(a+48,0,0,part_i(-5),"spin produces no slip at the point");
    pc_vec(part_reaction(plane),part_i(4),part_i(-2),0,"wall impulse");
    pc_vec(part_torque(plane),0,0,part_i(-4),"wall torque about its origin");
    part_clear_reaction(plane);
    part_surface(a,part_ratio(1,2),part_ratio(1,4),0,0);
    part_surface(plane,part_ratio(1,2),part_ratio(1,4),0,0);
    part_velocity(a,part_i(7),part_i(-1),0); part_spin(a,0,0,0);
    part_collide(w);
    pc_vec(part_reaction(plane),part_ratio(1,2),part_i(-2),0,"kinetic friction cone");
    pc_vec(a+24,part_ratio(27,4),0,0,"sliding");
    pc_vec(a+48,0,0,part_ratio(-5,8),"sliding torque");
    part_clear_reaction(plane);
    part_velocity(a,0,part_i(-1),0); part_spin(a,0,0,0);
    part_velocity(plane,part_i(7),0,0);
    part_collide(w);
    pc_eq(load64(a+24),part_ratio(1,4),"moving belt accelerates the grain");
    pc_eq(load64(part_reaction(plane)),part_ratio(-1,2),"equal and opposite belt impulse");
    ft_eq(part_spin(plane,0,part_one(),0),0,"rotating infinite plane unsupported");
    return part_close(w);
}
fn pc_angular() {
    let w=part_world(2,2);
    let a=part_grain(w,part_i(-2),0,0,part_i(2),part_i(3));
    let b=part_grain(w,part_one(),0,0,part_one(),part_one());
    part_velocity(a,part_i(3),part_i(2),part_i(-1)); part_velocity(b,part_i(-2),part_i(3),part_i(4));
    part_spin(a,part_one(),part_i(-1),part_i(5)); part_spin(b,part_i(2),part_one(),0);
    let s=alloc(72);
    part_momentum(w,s); part_angular(w,s+24); let kinetic=part_kinetic(w);
    part_collide(w);
    pc_vec(part_momentum(w,s+48),load64(s),load64(s+8),load64(s+16),"oblique linear momentum");
    pc_vec(part_angular(w,s+48),load64(s+24),load64(s+32),load64(s+40),"orbital plus spin momentum");
    ft_lt(part_kinetic(w),kinetic,"friction dissipates kinetic energy");
    syscall(11,s,72,0,0,0,0);
    part_close(w);
    w=part_world(1,0); a=part_grain(w,0,part_one(),0,part_one(),part_one());
    b=part_plane(w,0,part_one(),0,0);
    part_surface(a,0,0,part_ratio(1,5),0); part_surface(b,0,0,part_ratio(1,5),0);
    part_velocity(a,0,part_i(-1),0); part_spin(a,part_i(3),part_i(2),0);
    part_collide(w);
    pc_vec(a+48,part_ratio(5,2),part_i(2),0,"rolling resistance leaves normal twist unchanged");
    pc_vec(part_torque(b),part_ratio(1,5),0,0,"reaction couple at plane");
    return part_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("finite rigid coupling, restitution and split projection") { pc_two_body(); }
    if ft_case("static friction, sliding limit, belt and wall moment") { pc_friction(); }
    if ft_case("spin, rolling resistance and angular impulse balance") { pc_angular(); }
    return ft_summary();
}
