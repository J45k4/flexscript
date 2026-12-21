import "support.flex";

fn ct_rigid_pair() {
    let w=fem_world(0,0,2);
    let b=fem_sphere(w,fem_one(),0,0,fem_one(),fem_i(3));
    let a=fem_sphere(w,fem_i(-1),0,0,fem_one(),fem_one());
    fem_velocity(a,fem_i(2),0,0); fem_velocity(b,fem_i(-1),0,0);
    fem_contact_settings(w,fem_ratio(1,2),0,0);
    let ke=fem_kinetic(w);
    ft_eq(fem_collide(w,fem_ratio(1,100)),1,"one sorted pair");
    ct_vec(a+24,fem_ratio(-11,8),0,0,"light body rebound");
    ct_vec(b+24,fem_ratio(1,8),0,0,"heavy body recoil");
    ct_vec(fem_momentum(w,alloc(24)),fem_i(-1),0,0,"pair momentum");
    ct_eq(f64_sub(ke,fem_kinetic(w)),fem_ratio(81,32),"analytic inelastic loss");
    ct_eq(load64(w+304),fem_ratio(81,32),"contact dissipation ledger");
    fem_collide(w,fem_ratio(1,100));
    ct_vec(a+24,fem_ratio(-11,8),0,0,"separating pair receives no second impulse");
    fem_close(w);
    w=fem_world(0,0,2);
    a=fem_sphere(w,fem_i(-1),0,0,fem_one(),fem_one());
    b=fem_sphere(w,fem_one(),0,0,fem_one(),fem_one());
    fem_velocity(a,fem_i(2),fem_one(),0); fem_contact_settings(w,0,fem_one(),0);
    ke=fem_kinetic(w);
    let l=ct_angular(w,alloc(48));
    ft_eq(fem_collide(w,fem_ratio(1,100)),1,"friction pair");
    ct_vec(a+24,fem_one(),fem_ratio(6,7),0,"sticking tangent impulse");
    ct_vec(b+24,fem_one(),fem_ratio(1,7),0,"opposite tangent impulse");
    ct_vec(a+48,0,0,fem_ratio(-5,14),"spin response on A");
    ct_vec(b+48,0,0,fem_ratio(-5,14),"spin response on B");
    ct_vec(ct_angular(w,alloc(48)),load64(l),load64(l+8),load64(l+16),"contact angular momentum");
    ct_eq(f64_add(fem_kinetic(w),load64(w+304)),ke,"spin included in impact energy ledger");
    return fem_close(w);
}
fn ct_plane() {
    let w=fem_world(0,0,1);
    let b=fem_sphere(w,0,fem_ratio(9,10),0,fem_one(),fem_one());
    ft_ok(!fem_plane(w,0,0,0,0) && fem_plane(w,0,fem_i(8),0,0),"reject zero plane and normalize");
    fem_velocity(b,fem_i(4),fem_i(-2),0);
    fem_contact_settings(w,fem_ratio(1,2),fem_ratio(1,5),0);
    let before=fem_kinetic(w);
    ft_eq(fem_collide(w,fem_ratio(1,100)),1,"penetrating sphere");
    ct_vec(b,0,fem_one(),0,"plane correction");
    ct_vec(b+24,fem_ratio(17,5),fem_one(),0,"restitution and Coulomb cap");
    ct_vec(b+48,0,0,fem_ratio(-3,2),"sliding produces spin");
    ct_eq(f64_add(fem_kinetic(w),load64(w+304)),before,"separate position repair creates no kinetic energy");
    fem_close(w);
    w=fem_world(3,1,0);
    let e=ct_triangle(w,fem_material(w,fem_i(6),fem_i(1000),0),fem_one());
    let p=fem_corner(e,0); let q=fem_corner(e,1);
    fem_plane(w,0,fem_one(),0,0); fem_pin(q,1);
    store64(p+8,fem_ratio(-1,10)); store64(q+8,fem_ratio(-1,10));
    fem_velocity(p,0,fem_i(-3),0);
    ft_eq(fem_collide(w,fem_ratio(1,100)),1,"node-plane contact excludes constraints");
    ct_eq(load64(p+8),0,"mesh floor repair");
    ct_eq(load64(p+32),fem_ratio(3,5),"node restitution");
    ct_eq(load64(q+8),fem_ratio(-1,10),"pinned node fixed");
    return fem_close(w);
}
fn ct_face() {
    let w=fem_world(3,1,1);
    let e=ct_triangle(w,fem_material(w,fem_i(48),fem_i(1000),0),fem_ratio(1,8));
    let a=fem_corner(e,0); let b=fem_corner(e,1); let c=fem_corner(e,2);
    let q=fem_sphere(w,fem_ratio(1,4),fem_ratio(1,4),fem_ratio(5,16),fem_ratio(1,4),fem_one());
    fem_contact_settings(w,0,0,0); fem_velocity(q,0,0,fem_i(-1));
    ft_eq(fem_collide(w,fem_ratio(1,100)),1,"sphere hits face interior");
    // Contact weights (1/2,1/4,1/4), each nodal mass is 1 kg.
    ct_vec(q+24,0,0,fem_ratio(-3,11),"effective inverse mass 11/8");
    ct_vec(a+24,0,0,fem_ratio(-4,11),"half weight");
    ct_vec(b+24,0,0,fem_ratio(-2,11),"quarter weight B");
    ct_vec(c+24,0,0,fem_ratio(-2,11),"quarter weight C");
    ct_vec(fem_momentum(w,alloc(24)),0,0,fem_i(-1),"rigid-FEM impulse balance");
    ct_eq(f64_add(fem_kinetic(w),load64(w+304)),fem_ratio(1,2),"rigid-FEM energy ledger");
    let s=alloc(400); let p=alloc(24);
    fem_vec(p,fem_ratio(3,4),fem_ratio(3,4),fem_i(2));
    ct_vec(fem_triangle_weights(p,a,b,c,s),0,fem_ratio(1,2),fem_ratio(1,2),"edge region");
    fem_vec(p,fem_i(-2),fem_i(-1),0);
    ct_vec(fem_triangle_weights(p,a,b,c,s),fem_one(),0,0,"vertex region");
    fem_vec(q,fem_i(4),fem_i(4),0);
    ft_eq(fem_collide(w,fem_ratio(1,100)),0,"broad phase rejects distant sphere");
    fem_close(w);
    w=fem_world(3,1,1);
    e=ct_triangle(w,fem_material(w,fem_i(6),fem_i(1000),0),fem_one());
    q=fem_sphere(w,fem_ratio(1,3),fem_ratio(1,3),fem_ratio(3,2),fem_one(),fem_one());
    fem_velocity(q,0,0,fem_i(-1)); fem_contact_settings(w,fem_one(),0,0);
    ft_ok(fem_step(w,fem_ratio(1,10000)),"full coupled impact");
    ct_eq(load64(q+40),fem_ratio(1,2),"centroid rebound");
    ct_eq(fem_kinetic(w),fem_ratio(1,2),"elastic impact preserves kinetic energy");
    fem_close(w);
    w=fem_world(3,1,1);
    e=ct_triangle(w,fem_material(w,fem_i(48),fem_i(1000),0),fem_ratio(1,8));
    q=fem_sphere(w,fem_ratio(1,4),fem_ratio(1,4),fem_ratio(5,16),fem_ratio(1,4),fem_one());
    fem_velocity(q,fem_one(),0,fem_i(-2));
    let angular=ct_angular(w,alloc(48));
    fem_collide(w,fem_ratio(1,100));
    ct_vec(ct_angular(w,alloc(48)),load64(angular),load64(angular+8),load64(angular+16),"finite-thickness surface friction balances angular impulse");
    return fem_close(w);
}
fn ct_fragment_transfer() {
    let w=fem_world(4,1,1);
    let m=fem_material(w,fem_i(6),fem_i(10000),fem_ratio(1,4));
    fem_plasticity(m,fem_i(60),fem_i(1000),fem_ratio(3,100),fem_ratio(9,100),0);
    let e=ct_tet(w,m); let b=fem_corner(e,1);
    store64(b,fem_ratio(11,10));
    ft_ok(fem_assemble(w,fem_ratio(1,1000)),"plastic loading");
    ct_eq(fem_damage(e),fem_ratio(1,2),"progressive damage");
    ct_eq(fem_mises(e),fem_i(60),"damage softens the hardening surface");
    store64(b,fem_ratio(12,10));
    let i=0; let initial=alloc(96);
    while i<4 {
        let p=fem_corner(e,i);
        fem_copy(initial+i*24,p);
        fem_velocity(p,fem_i(i-1),fem_i(2*i+1),fem_i(3-i));
        i=i+1;
    }
    let mass=fem_total_mass(w); let momentum=fem_momentum(w,alloc(24));
    let angular=ct_angular(w,alloc(48)); let ke=fem_kinetic(w);
    ft_ok(fem_assemble(w,fem_ratio(1,1000)) && fem_state(e)==1 && fem_breaks(w)==1,"overload converts a cell into one rigid shard");
    ct_eq(fem_total_mass(w),mass,"exact fragment mass");
    ct_vec(fem_momentum(w,alloc(24)),load64(momentum),load64(momentum+8),load64(momentum+16),"fragment linear momentum");
    ct_vec(ct_angular(w,alloc(48)),load64(angular),load64(angular+8),load64(angular+16),"fragment angular momentum");
    ct_eq(f64_add(fem_kinetic(w),load64(w+400)),ke,"projection dissipates without creating energy");
    ft_ok(f64_le(fem_kinetic(w),ke),"no projection energy gain");
    let v=alloc(24); i=0;
    while i<4 {
        let old=initial+i*24;
        ct_vec(fem_vertex(w,e,i,v),load64(old),load64(old+8),load64(old+16),"no vertex pop at fracture");
        ct_eq(fem_mass(fem_corner(e,i)),0,"no point mass left behind");
        i=i+1;
    }
    let chip=fem_fragment(e); let before=alloc(24); fem_vertex(w,e,1,before);
    let tick=0;
    while tick<100 {
        if !fem_step(w,fem_ratio(1,1000)) { ft_fail("fragment flight"); }
        tick=tick+1;
    }
    ct_eq(f64_add(fem_dot(chip+72,chip+72),fem_sq(load64(chip+96))),fem_one(),"normalized orientation");
    let p0=fem_vertex(w,e,0,alloc(24)); let p1=fem_vertex(w,e,1,alloc(24));
    ct_eq(fem_length(fem_diff(v,p1,p0)),fem_ratio(6,5),"fragment shape stays rigid in flight");
    ft_ok(f64_gt(fem_length(fem_diff(v,p1,before)),fem_ratio(1,10)),"visible debris travel");
    fem_velocity(chip,0,0,0); fem_vec(chip+48,0,0,0);
    let reach=f64_add(fem_one(),load64(chip+120));
    let q=fem_sphere(w,f64_add(load64(chip),f64_mul(reach,fem_ratio(9,10))),load64(chip+8),load64(chip+16),fem_one(),fem_one());
    fem_velocity(q,fem_i(-2),0,0); fem_contact_settings(w,fem_one(),0,0);
    ft_eq(fem_collide(w,fem_ratio(1,100)),1,"projectile hits detached fragment");
    ct_eq(load64(chip+24),fem_i(-2),"equal masses exchange velocities");
    ct_eq(load64(q+24),0,"striker comes to rest");
    return fem_close(w);
}
fn ct_contact_heat() {
    let w=fem_world(3,1,1); let m=fem_material(w,fem_i(2),fem_i(100),0);
    fem_thermal(m,0,fem_one(),fem_i(300),fem_i(500),fem_i(800),fem_i(100),fem_i(400),0);
    let e=ct_triangle(w,m,fem_one());
    let q=fem_sphere(w,fem_ratio(1,4),fem_ratio(1,4),fem_one(),fem_ratio(1,2),fem_one());
    ft_ok(fem_sphere_heat(q,fem_one(),fem_i(400),fem_one()),"configure a thermal striker");
    let q0=fem_total_heat(w);
    ft_eq(fem_collide(w,fem_ratio(1,10)),1,"conduction at stationary contact");
    fem_thermal_step(w,fem_ratio(1,10));
    ct_eq(load64(q+160),fem_i(390),"body cools");
    ct_eq(fem_temperature(e),fem_i(310),"mesh heats");
    ct_eq(fem_total_heat(w),q0,"contact heat balance");
    fem_collide(w,fem_i(10)); fem_thermal_step(w,fem_i(10));
    ct_eq(fem_temperature(e),fem_i(350),"bounded transfer at high conductance");
    ct_eq(load64(q+160),fem_i(350),"no temperature crossing");
    fem_velocity(q,0,0,fem_i(-1)); fem_contact_settings(w,0,0,0);
    let energy=f64_add(fem_total_heat(w),fem_kinetic(w));
    fem_collide(w,fem_ratio(1,10)); fem_thermal_step(w,fem_ratio(1,10));
    ft_ok(f64_gt(fem_temperature(e),fem_i(350)),"inelastic work heats the plate");
    ct_eq(f64_add(fem_total_heat(w),fem_kinetic(w)),energy,"mechanical loss converted once");
    return fem_close(w);
}
fn ct_substeps() {
    let w=fem_world(3,1,1);
    let e=ct_triangle(w,fem_material(w,fem_i(6),fem_i(1000),0),fem_ratio(1,100));
    fem_pin(fem_corner(e,0),1); fem_pin(fem_corner(e,1),1); fem_pin(fem_corner(e,2),1);
    let q=fem_sphere(w,fem_ratio(1,4),fem_ratio(1,4),fem_one(),fem_ratio(1,20),fem_one());
    fem_velocity(q,0,0,fem_i(-100)); fem_contact_settings(w,fem_one(),0,0);
    ft_gt(fem_advance(w,fem_ratio(2,100)),100,"substep a small fast projectile");
    ft_ok(fem_contacts(w)>0 && f64_gt(load64(q+16),0),"thin plane hit from positive Z");
    ct_eq(load64(q+40),fem_i(100),"fixed face reflects sphere");
    ct_eq(fem_time(w),fem_ratio(2,100),"advance covers requested duration");
    fem_close(w);
    w=fem_world(0,0,1);
    q=fem_sphere(w,0,fem_one(),0,fem_ratio(1,10),fem_one());
    fem_gravity(w,0,fem_i(-10),0);
    ct_eq(fem_suggest_dt(w,fem_one()),fem_ratio(1,20),"acceleration limits the first tick from rest");
    ft_gt(fem_advance(w,fem_ratio(1,5)),4,"free-fall substeps");
    ct_eq(load64(q+32),fem_i(-2),"gravity impulse");
    return fem_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("unequal masses, restitution, friction and spin") { ct_rigid_pair(); ft_end(); }
    if ft_case("plane constraints for spheres and FEM nodes") { ct_plane(); ft_end(); }
    if ft_case("barycentric face impulse, edges, vertex and broad phase") { ct_face(); ft_end(); }
    if ft_case("damage, mass and momentum transfer, fragment contact") { ct_fragment_transfer(); ft_end(); }
    if ft_case("thermal contact and inelastic work") { ct_contact_heat(); ft_end(); }
    if ft_case("fast projectile and adaptive substeps") { ct_substeps(); ft_end(); }
    return ft_summary();
}
