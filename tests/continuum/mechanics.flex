import "support.flex";

fn ct_capacity() {
    ft_ok(!fem_world_bytes(-1,1,1) && !fem_world_bytes(0,0,0),"reject invalid counts");
    ft_ok(!fem_world_bytes(0x7fffffffffffffff,0,0),"reject size overflow");
    let bytes=fem_world_bytes(4,2,1); let buf=alloc(bytes+16); let i=0;
    while i<bytes+16 { store64(buf+i,0x6464646464646464); i=i+8; }
    ft_ok(!fem_world_init(buf+8,bytes-1,4,2,1),"undersize rejected");
    let w=fem_world_init(buf+8,bytes,4,2,1);
    ft_ok(w && !fem_node_count(w) && !fem_fault(w),"reuse a dirty arena");
    ft_ok(!fem_material(w,0,fem_one(),0) && !fem_material(w,fem_one(),fem_one(),fem_ratio(1,2)),"physical material bounds");
    let m=fem_material(w,fem_i(2),fem_i(300),0);
    ft_ok(!fem_thermal(m,0,0,0,0,0,0,0,0) && !fem_plasticity(m,fem_i(1),0,fem_i(2),fem_i(1),0),"reject invalid laws");
    let a=fem_add_node(w,0,0,0);
    let b=fem_add_node(w,fem_one(),0,0);
    let c=fem_add_node(w,0,fem_one(),0);
    let d=fem_add_node(w,fem_one(),fem_one(),0);
    ft_ok(!fem_add_node(w,0,0,0) && !fem_node(w,-1) && !fem_node(w,4),"node bounds");
    ft_ok(!fem_add_tet(w,a,b,c,d,m) && !fem_add_shell(w,a,a,b,fem_one(),m),"singular rest shapes");
    ft_ok(!fem_add_shell(w,a+8,b,c,fem_one(),m) && !fem_add_shell(w,a,b,c,fem_one(),m+8),"bad handles");
    ft_eq(fem_element_count(w),0,"invalid elements leave no slots");
    ft_eq(fem_mass(a),0,"invalid elements leave no mass");
    let e=fem_add_shell(w,a,b,c,fem_one(),m); let f=fem_add_shell(w,b,d,c,fem_one(),m);
    ft_ok(e && f && !fem_add_shell(w,a,b,c,fem_one(),m),"exact element capacity");
    ft_ok(!fem_response(m,0,0,0,0),"materials frozen at first use");
    ft_ok(fem_prepare(w) && fem_prepare(w) && load64(w+56)==1,"idempotent interface preparation");
    ft_ok(fem_neighbor(e,0)==f && fem_neighbor(f,1)==e && !fem_neighbor(e,3),"shared edge");
    ft_ok(fem_sphere(w,0,fem_i(10),0,fem_one(),fem_one()) && !fem_sphere(w,0,0,0,fem_one(),fem_one()),"rigid reservation");
    ft_ok(fem_break(w,e) && fem_break(w,f) && fem_body_count(w)==3,"reserved fragment slots survive full user capacity");
    ft_ok(!fem_break(w,e) && !fem_step(w,0) && !fem_step(w,f64_nan()),"reject duplicate break and invalid timesteps");
    ft_ok(fem_step(w,fem_ratio(1,10000)),"full storage remains usable");
    ft_eq(load64(buf),0x6464646464646464,"arena prefix");
    ft_eq(load64(buf+bytes+8),0x6464646464646464,"arena suffix");
    let bad=fem_world(5,3,0);
    m=fem_material(bad,fem_one(),fem_i(300),0);
    e=ct_triangle(bad,m,fem_one());
    a=fem_corner(e,0); b=fem_corner(e,1);
    c=fem_add_node(bad,0,0,fem_one()); d=fem_add_node(bad,0,fem_i(-1),0);
    fem_add_shell(bad,b,a,c,fem_one(),m); fem_add_shell(bad,a,b,d,fem_one(),m);
    ft_ok(!fem_prepare(bad),"reject nonmanifold edges");
    fem_close(bad);
    bad=fem_world(3,2,0);
    m=fem_material(bad,fem_one(),fem_i(300),0);
    e=ct_triangle(bad,m,fem_one());
    fem_add_shell(bad,fem_corner(e,2),fem_corner(e,1),fem_corner(e,0),fem_one(),m);
    ft_ok(!fem_prepare(bad),"reject duplicate reversed shell");
    return fem_close(bad);
}
fn ct_tet_patch() {
    let w=fem_world(4,1,0); let m=fem_material(w,fem_i(12),fem_i(10000),fem_ratio(1,4));
    let e=ct_tet(w,m); let a=fem_corner(e,0); let b=fem_corner(e,1); let c=fem_corner(e,2); let d=fem_corner(e,3);
    ct_eq(fem_volume(e),fem_ratio(1,6),"tet volume");
    ct_eq(fem_mass(b),fem_ratio(1,2),"one-quarter nodal mass");
    ct_eq(fem_total_mass(w),fem_i(2),"assembled mass");
    ft_ok(fem_assemble(w,0),"rest state");
    ct_vec(a+48,0,0,0,"zero rest force");
    store64(b,fem_ratio(11,10));
    ft_ok(fem_assemble(w,0),"uniaxial strain");
    // Green Exx=0.105, lambda=mu=4000. Constrained lateral stretches.
    let s=fem_stress(e);
    ct_vec(s,fem_i(1260),fem_i(420),fem_i(420),"3D Hooke stress");
    ct_vec(b+48,fem_i(-231),0,0,"first Piola uniaxial traction");
    ct_vec(c+48,0,fem_i(-70),0,"Poisson reaction");
    ct_eq(fem_mises(e),fem_i(840),"von Mises invariant");
    ct_force_balance(w);
    store64(b,fem_one()); store64(c,fem_ratio(1,10));
    ft_ok(fem_assemble(w,0),"simple shear");
    ct_vec(s,fem_i(20),fem_i(60),fem_i(20),"normal stress in shear");
    ct_vec(s+24,fem_i(400),0,0,"physical shear components");
    ct_force_balance(w);
    // Rotate and translate the whole simplex. The full velocity field is
    // omega cross x + v, with omega=(0,0,1).
    fem_vec(a,fem_i(2),fem_i(4),fem_i(6)); fem_vec(b,fem_i(2),fem_i(5),fem_i(6));
    fem_vec(c,fem_i(1),fem_i(4),fem_i(6)); fem_vec(d,fem_i(2),fem_i(4),fem_i(7));
    let i=0;
    while i<4 {
        let p=fem_corner(e,i);
        fem_velocity(p,fem_neg(load64(p+8)),load64(p),fem_i(8)); i=i+1;
    }
    ft_ok(fem_assemble(w,0),"large rigid transform");
    ct_eq(fem_mises(e),0,"rigid motion carries no stress");
    ct_vec(a+48,0,0,0,"rigid motion carries no force");
    store64(d+16,fem_i(5));
    ft_ok(!fem_assemble(w,0) && fem_fault(w)==3,"inverted nonfracturing tet signals a fault");
    return fem_close(w);
}
// Independent elastic energy for the reference unit tetrahedron with
// lambda=mu=4000. Differentiate all 12 degrees of freedom numerically.
fn ct_tet_energy(e,s) {
    let a=fem_corner(e,0);
    let b=fem_diff(s,fem_corner(e,1),a);
    let c=fem_diff(s+24,fem_corner(e,2),a);
    let d=fem_diff(s+48,fem_corner(e,3),a);
    let xx=f64_sub(fem_dot(b,b),fem_one()); let yy=f64_sub(fem_dot(c,c),fem_one());
    let zz=f64_sub(fem_dot(d,d),fem_one());
    let trace=f64_add(xx,f64_add(yy,zz));
    let shear=f64_add(fem_sq(fem_dot(b,c)),f64_add(fem_sq(fem_dot(b,d)),fem_sq(fem_dot(c,d))));
    let norm=f64_add(fem_twice(shear),f64_add(fem_sq(xx),f64_add(fem_sq(yy),fem_sq(zz))));
    return f64_mul(fem_ratio(1000,6),f64_add(fem_half(fem_sq(trace)),norm));
}
fn ct_energy_gradient() {
    let w=fem_world(4,1,0); let e=ct_tet(w,fem_material(w,fem_i(6),fem_i(10000),fem_ratio(1,4)));
    fem_vec(fem_corner(e,0),fem_ratio(4,100),fem_ratio(-2,100),fem_ratio(7,100));
    fem_vec(fem_corner(e,1),fem_ratio(11,10),fem_ratio(3,100),fem_ratio(9,100));
    fem_vec(fem_corner(e,2),fem_ratio(16,100),fem_ratio(97,100),fem_ratio(-7,100));
    fem_vec(fem_corner(e,3),fem_ratio(-3,100),fem_ratio(-1,10),fem_ratio(13,10));
    ft_ok(fem_assemble(w,0),"general 3D deformation");
    let s=alloc(72); let h=fem_ratio(1,1000000); let i=0;
    while i<12 {
        let p=fem_corner(e,i/3)+(i%3)*8;
        let x=load64(p);
        store64(p,f64_add(x,h)); let plus=ct_tet_energy(e,s);
        store64(p,f64_sub(x,h)); let minus=ct_tet_energy(e,s);
        store64(p,x);
        let force=f64_div(f64_sub(minus,plus),fem_twice(h));
        ct_near(load64(p+48),force,fem_ratio(1,1000000),"force is negative elastic energy gradient");
        i=i+1;
    }
    ct_force_balance(w);
    return fem_close(w);
}
fn ct_shell_patch() {
    let w=fem_world(3,1,0); let m=fem_material(w,fem_i(6),fem_i(10000),fem_ratio(1,4));
    fem_response(m,fem_ratio(1,100),0,fem_one(),0);
    let e=ct_triangle(w,m,fem_one()); let b=fem_corner(e,1); let c=fem_corner(e,2);
    store64(b,fem_ratio(11,10)); ft_ok(fem_assemble(w,0),"membrane patch");
    let s=fem_stress(e);
    ct_vec(s,fem_i(1120),fem_i(280),0,"plane-stress reduction");
    ct_vec(b+48,fem_i(-616),0,0,"membrane force with current length");
    ct_force_balance(w);
    // Stand the patch on edge, rigidly rotating about the world Y axis.
    fem_vec(b,0,0,fem_one()); fem_velocity(b,fem_one(),0,0);
    ft_ok(fem_assemble(w,fem_ratio(1,1000)),"rigid spin");
    ct_vec(b+48,0,0,0,"objective viscosity"); ct_eq(load64(w+432),0,"no rigid spin heat");
    fem_velocity(b,0,0,fem_one());
    ft_ok(fem_assemble(w,fem_ratio(1,1000)),"stretch viscosity");
    ft_ok(f64_lt(load64(b+64),0) && f64_gt(load64(w+432),0),"positive dissipation opposes extension");
    ct_eq(load64(e+104),load64(w+432),"viscous work becomes heat");
    ct_vec(c+24,0,0,0,"force query has no velocity side effect");
    return fem_close(w);
}
fn ct_hinge_patch() {
    let w=fem_world(4,2,0); let m=fem_material(w,fem_i(1),fem_i(12000),0);
    let e=ct_triangle(w,m,fem_ratio(1,10));
    let a=fem_corner(e,0); let b=fem_corner(e,1); let c=fem_corner(e,2);
    let d=fem_add_node(w,0,fem_i(-1),0); let f=fem_add_shell(w,b,a,d,fem_ratio(1,10),m);
    // Deform before preparation. Reference geometry must still come from X.
    fem_vec(d,0,fem_ratio(-4,5),fem_ratio(3,5));
    ft_ok(fem_prepare(w) && load64(w+56)==1,"one bending hinge");
    let hinge=load64(w+48);
    ct_eq(load64(hinge+48),fem_ratio(3,2),"plate D times length over dual distance");
    // Fold without stretching either triangle, sin(theta)=3/5.
    ft_ok(fem_assemble(w,0),"isometric fold");
    ct_eq(fem_mises(e),0,"first membrane strain free");
    ct_eq(fem_mises(f),0,"second membrane strain free");
    ct_eq(load64(c+64),fem_ratio(-965251663,1000000000),"analytic hinge moment");
    ct_force_balance(w);
    ft_ok(fem_break(w,f) && fem_assemble(w,0),"sever hinge");
    ct_vec(c+48,0,0,0,"no moment across crack");
    fem_close(w);
    w=fem_world(4,2,0); m=fem_material(w,fem_one(),fem_i(12000),0);
    fem_response(m,0,0,0,0);
    e=ct_triangle(w,m,fem_ratio(1,10)); d=fem_add_node(w,0,fem_i(-1),0);
    fem_add_shell(w,fem_corner(e,1),fem_corner(e,0),d,fem_ratio(1,10),m);
    fem_prepare(w); fem_vec(d,0,fem_ratio(-4,5),fem_ratio(3,5));
    ft_ok(fem_assemble(w,0),"cloth fold");
    ct_vec(d+48,0,0,0,"zero bend scale accepts a strain-free fold");
    return fem_close(w);
}
fn ct_plastic_patch() {
    let w=fem_world(4,1,0); let m=fem_material(w,fem_i(6),fem_i(10000),fem_ratio(1,4));
    fem_plasticity(m,fem_i(60),fem_i(1000),0,0,0); fem_response(m,0,0,fem_one(),0);
    let e=ct_tet(w,m); let b=fem_corner(e,1);
    store64(b,fem_ratio(11,10));
    ft_ok(fem_assemble(w,0),"yield predictor query");
    ct_eq(fem_plastic_strain(e),0,"query cannot commit flow");
    ft_ok(fem_assemble(w,fem_ratio(1,1000)),"J2 projection");
    // q_trial=840. dp=(840-60)/(3*4000+1000)=0.06.
    ct_eq(fem_plastic_strain(e),fem_ratio(6,100),"closed form plastic increment");
    ct_vec(e+128,fem_ratio(6,100),fem_ratio(-3,100),fem_ratio(-3,100),"deviatoric plastic tensor");
    ct_eq(fem_mises(e),fem_i(120),"linear hardening consistency");
    ct_eq(load64(w+296),fem_ratio(9,10),"integrated plastic work");
    let before=fem_total_heat(w);
    fem_thermal_apply(w); ct_eq(fem_total_heat(w),before,"queued heat is deposited once");
    ct_eq(fem_temperature(e),f64_add(fem_i(293),fem_ratio(18,10000)),"plastic heating");
    ft_ok(fem_assemble(w,fem_ratio(1,1000)),"hold loaded");
    ct_eq(fem_plastic_strain(e),fem_ratio(6,100),"no plastic creep on hold");
    store64(b,fem_one()); fem_assemble(w,0);
    ft_ok(f64_lt(load64(fem_stress(e)),0),"residual compressive stress on unload");
    fem_close(w);
    w=fem_world(3,1,0); m=fem_material(w,fem_i(6),fem_i(10000),fem_ratio(3,10));
    fem_plasticity(m,fem_i(70),fem_i(400),0,0,0);
    e=ct_triangle(w,m,fem_one()); b=fem_corner(e,1);
    store64(b,fem_ratio(11,10)); store64(fem_corner(e,2),fem_ratio(3,100));
    ft_ok(fem_assemble(w,fem_ratio(1,1000)) && fem_plastic_strain(e)>0,"plane stress plastic return");
    let s=fem_stress(e);
    let q2=f64_sub(f64_add(fem_sq(load64(s)),fem_sq(load64(s+8))),f64_mul(load64(s),load64(s+8)));
    q2=f64_add(q2,f64_mul(fem_i(3),fem_sq(load64(s+24))));
    ct_eq(f64_sqrt(q2),f64_add(fem_i(70),f64_mul(fem_i(400),fem_plastic_strain(e))),"2D yield ellipse");
    ct_eq(load64(s+16),0,"Szz=0 after plastic projection");
    ct_force_balance(w);
    return fem_close(w);
}
fn ct_quarter_period(steps) {
    let w=fem_world(3,1,0);
    let m=fem_material(w,fem_i(3),fem_i(100),0);
    let e=ct_triangle(w,m,fem_ratio(1,10)); let b=fem_corner(e,1);
    fem_pin(fem_corner(e,0),1); fem_pin(fem_corner(e,2),1);
    let amplitude=fem_ratio(1,1000000);
    fem_acc(b,amplitude);
    // A one-DOF membrane has omega=sqrt(3 E / rho)=10 rad/s.
    let dt=f64_div(0x400921fb54442d18,fem_i(20*steps));
    let i=0;
    while i<steps { if !fem_step(w,dt) { ft_fail("oscillator step"); } i=i+1; }
    let error=f64_div(f64_magnitude(f64_sub(load64(b),fem_one())),amplitude);
    fem_close(w); return error;
}
fn ct_convergence() {
    let e20=ct_quarter_period(20); let e40=ct_quarter_period(40); let e80=ct_quarter_period(80);
    ft_ok(f64_lt(e80,fem_ratio(1,100)),"quarter-period error below 1% of amplitude");
    ct_near(f64_div(e20,e40),fem_i(2),fem_ratio(3,100),"first order at 20 to 40 steps");
    ct_near(f64_div(e40,e80),fem_i(2),fem_ratio(3,100),"first order at 40 to 80 steps");
    return 0;
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("arena, topology, invalid construction and reservation") { ct_capacity(); ft_end(); }
    if ft_case("tetrahedral patch, force balance, frame invariance") { ct_tet_patch(); ft_end(); }
    if ft_case("all tetrahedral forces against independent energy differences") { ct_energy_gradient(); ft_end(); }
    if ft_case("shell plane stress and objective damping") { ct_shell_patch(); ft_end(); }
    if ft_case("dihedral bending, tearing and cloth") { ct_hinge_patch(); ft_end(); }
    if ft_case("J2 plasticity, plane stress, residual stress and heating") { ct_plastic_patch(); ft_end(); }
    if ft_case("mechanical timestep convergence against natural frequency") { ct_convergence(); ft_end(); }
    return ft_summary();
}
