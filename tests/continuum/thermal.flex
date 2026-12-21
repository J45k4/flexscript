import "support.flex";

fn ct_pair_world(k1,k2) {
    let w=fem_world(4,2,0);
    let a=fem_material(w,fem_i(2),fem_i(1000),0); let b=fem_material(w,fem_i(2),fem_i(1000),0);
    fem_thermal(a,k1,fem_one(),fem_i(300),fem_i(500),fem_i(800),fem_i(100),fem_i(400),0);
    fem_thermal(b,k2,fem_one(),fem_i(300),fem_i(500),fem_i(800),fem_i(100),fem_i(400),0);
    let e=ct_triangle(w,a,fem_one()); let d=fem_add_node(w,fem_one(),fem_one(),0);
    fem_add_shell(w,fem_corner(e,1),d,fem_corner(e,2),fem_one(),b);
    fem_prepare(w); return w;
}
fn ct_conduction() {
    // Two equal triangular cells share the hypotenuse of a unit square.
    // C=1 J/K and G = sqrt(2)/(sqrt(2)/3)=3 W/K.
    let w=ct_pair_world(fem_one(),fem_one()); let a=fem_element(w,0); let b=fem_element(w,1);
    ct_eq(fem_exposed_area(b),fem_i(3),"joined area excludes the interior edge");
    ct_eq(fem_heat_limit(w),fem_ratio(1,3),"assembled diffusion stability limit");
    ft_ok(fem_heat(w,a,fem_i(100)) && fem_thermal_step(w,fem_ratio(1,10)),"simultaneous face flux");
    ct_eq(fem_temperature(a),fem_i(370),"heat donor"); ct_eq(fem_temperature(b),fem_i(330),"heat receiver");
    ct_eq(fem_total_heat(w),fem_i(700),"closed pair joules");
    ft_ok(fem_thermal_step(w,fem_i(6)),"long heat steps subcycle");
    ct_eq(fem_temperature(a),fem_i(350),"equilibrium without overshoot");
    ct_eq(fem_temperature(b),fem_i(350),"equilibrium receiver");
    ft_ok(fem_break(w,a) && fem_heat(w,a,fem_i(50)),"detached thermal reservoir");
    ct_eq(fem_exposed_area(b),f64_add(fem_i(3),f64_sqrt(fem_i(2))),"cracking exposes the neighboring edge");
    ft_ok(fem_thermal_step(w,fem_i(1)),"post-fracture thermal step");
    ct_eq(fem_temperature(b),fem_i(350),"no flux across a crack");
    fem_close(w);
    w=ct_pair_world(fem_one(),fem_i(3)); a=fem_element(w,0); b=fem_element(w,1);
    ct_eq(load64(load64(w+48)+32),fem_ratio(9,2),"series resistances between different materials");
    fem_heat(w,a,fem_i(100)); fem_thermal_step(w,fem_ratio(1,10));
    ct_eq(fem_temperature(b),fem_i(345),"heterogeneous conductor");
    fem_close(w);
    w=ct_pair_world(0,fem_i(20)); a=fem_element(w,0); b=fem_element(w,1);
    fem_heat(w,a,fem_i(100)); fem_thermal_step(w,fem_i(1));
    ct_eq(fem_temperature(b),fem_i(300),"insulated side suppresses flux");
    return fem_close(w);
}
fn ct_solid_flux() {
    let w=fem_world(5,2,0); let m=fem_material(w,fem_i(6),fem_i(1000),0);
    fem_thermal(m,fem_i(2),fem_one(),fem_i(300),fem_i(500),fem_i(800),fem_i(100),fem_i(400),0);
    let e=ct_tet(w,m); let d=fem_add_node(w,0,0,fem_i(-1));
    // Opposite orientation is legal. The shared face must still be found.
    let f=fem_add_tet(w,fem_corner(e,0),fem_corner(e,1),fem_corner(e,2),d,m);
    ft_ok(fem_prepare(w) && fem_neighbor(e,3)==f,"two tets share one face");
    ct_eq(load64(load64(w+48)+32),fem_i(2),"tet face 0.5 m2, centroid separation 0.5 m");
    let out=alloc(8*80);
    ft_eq(fem_surface_triangles(w,out,8,1,2,fem_i(600),0),6,"omit shared internal face");
    fem_heat(w,e,fem_i(100)); fem_thermal_step(w,fem_ratio(1,10));
    ct_eq(fem_temperature(f),fem_i(320),"3D conduction");
    fem_break(w,f);
    ft_eq(fem_surface_triangles(w,out,8,1,2,fem_i(600),0),8,"expose both new crack faces");
    return fem_close(w);
}
fn ct_fusion() {
    let w=fem_world(3,1,0); let m=fem_material(w,fem_i(2),fem_i(1000),0);
    fem_thermal(m,0,fem_i(2),fem_i(300),fem_i(500),fem_i(800),fem_i(100),fem_i(400),0);
    let e=ct_triangle(w,m,fem_one()); let i=0;
    while i<3 { fem_velocity(fem_corner(e,i),fem_i(2),fem_i(-1),fem_ratio(1,2)); i=i+1; }
    ct_eq(fem_total_heat(w),fem_i(600),"initial energy above absolute zero");
    ft_ok(!fem_heat(w,e,fem_i(-601)) && !fem_heat(w,e,f64_nan()),"reject impossible heat");
    ft_ok(fem_heat(w,e,fem_i(450)),"partial fusion");
    ct_eq(fem_temperature(e),fem_i(500),"fusion plateau"); ct_eq(fem_liquid(e),fem_ratio(1,2),"half molten");
    ft_eq(fem_state(e),0,"partially molten mesh still connected");
    fem_heat(w,e,fem_i(-25)); ct_eq(fem_liquid(e),fem_ratio(1,4),"latent heat release");
    fem_heat(w,e,fem_i(75));
    ft_ok(fem_state(e)==2 && fem_melts(w)==1 && fem_breaks(w)==0,"full melt frees a bead");
    ct_eq(fem_mass(fem_corner(e,0)),0,"released node mass");
    ct_eq(fem_total_mass(w),fem_one(),"mass survives topological release");
    let b=fem_fragment(e); let radius=load64(b+120);
    ct_eq(f64_mul(0x4010c152382d7366,f64_mul(radius,fem_sq(radius))),fem_ratio(1,2),"volume-equivalent droplet");
    ct_vec(b+24,fem_i(2),fem_i(-1),fem_ratio(1,2),"melt velocity");
    let soup=alloc(640);
    ft_eq(fem_surface_triangles(w,soup,8,1,2,fem_i(400),1),8,"one bead without duplicate rigid geometry");
    fem_heat(w,e,fem_i(-200));
    ct_eq(fem_temperature(e),fem_i(450),"resolidification"); ct_eq(fem_liquid(e),0,"no liquid persists below Tm");
    ft_ok(fem_state(e)==2 && fem_fragment(e)==b,"resolidification keeps detached pellet topology");
    fem_heat(w,e,fem_i(1000));
    // h_b=1700, L_v=400. 1900 J turns 0.5 kg into vapor at 2100 J/kg.
    ct_eq(fem_remaining(e),fem_ratio(1,2),"partial ablation");
    ct_eq(fem_temperature(e),fem_i(800),"boiling plateau");
    ct_eq(fem_vapor_mass(w),fem_ratio(1,2),"ejected mass");
    ct_eq(fem_vapor_energy(w),fem_i(1050),"vapor sensible plus latent heat");
    ct_eq(f64_add(fem_total_heat(w),fem_vapor_energy(w)),fem_i(1900),"thermal ledger");
    ct_eq(f64_add(fem_total_mass(w),fem_vapor_mass(w)),fem_one(),"ablated plus retained mass");
    ct_vec(w+272,fem_one(),fem_ratio(-1,2),fem_ratio(1,4),"vapor momentum ledger");
    ct_eq(f64_div(fem_sq(load64(b+120)),fem_sq(radius)),fem_ratio(629960525,1000000000),"bead radius shrinks with mass");
    fem_heat(w,e,fem_i(250));
    ft_ok(fem_state(e)==3 && !load64(b+144) && !fem_heat(w,e,fem_one()),"complete vaporization leaves no contact body");
    ct_eq(fem_total_mass(w),0,"no ghost mass"); ct_eq(fem_total_heat(w),0,"no ghost enthalpy");
    ct_eq(fem_liquid(e),0,"no retained liquid after complete ablation");
    ct_eq(fem_vapor_mass(w),fem_one(),"complete vapor mass");
    ct_eq(fem_vapor_energy(w),fem_i(2150),"excess energy follows last vapor");
    ct_vec(w+272,fem_i(2),fem_i(-1),fem_ratio(1,2),"complete vapor momentum");
    ft_eq(fem_surface_triangles(w,soup,8,1,2,fem_i(400),1),0,"no vapor triangles");
    return fem_close(w);
}
fn ct_thermal_stress() {
    let w=fem_world(4,1,0); let m=fem_material(w,fem_i(6),fem_i(10000),fem_ratio(1,4));
    fem_thermal(m,0,fem_one(),fem_i(300),fem_i(500),fem_i(800),fem_i(100),fem_i(400),fem_ratio(1,1000));
    fem_response(m,0,0,0,fem_ratio(1,2));
    let e=ct_tet(w,m);
    fem_heat(w,e,fem_i(100)); ft_ok(fem_assemble(w,0),"constrained heating");
    // Uniform elastic strain -0.105, (2mu + 3lambda)=20000,
    // with 25% softening half way to the melt temperature.
    ct_vec(fem_stress(e),fem_i(-1575),fem_i(-1575),fem_i(-1575),"thermal compression and softening");
    ct_eq(fem_mises(e),0,"hydrostatic stress has no J2 drive");
    let stretch=fem_ratio(11,10);
    store64(fem_corner(e,1),stretch); store64(fem_corner(e,2)+8,stretch); store64(fem_corner(e,3)+16,stretch);
    ft_ok(fem_assemble(w,0),"unrestrained expansion");
    ct_vec(fem_stress(e),0,0,0,"free thermal expansion has no stress");
    ft_ok(fem_ambient(w,fem_i(2),fem_i(300)) && fem_thermal_step(w,fem_ratio(1,100)),"ambient exchange");
    ft_ok(f64_lt(fem_temperature(e),fem_i(400)) && f64_gt(fem_temperature(e),fem_i(300)),"convective cooling direction");
    ct_eq(f64_add(fem_total_heat(w),load64(w+424)),fem_i(400),"ambient energy ledger");
    return fem_close(w);
}
fn ct_diffusion_error(steps) {
    let w=ct_pair_world(fem_one(),fem_one());
    let a=fem_element(w,0); let b=fem_element(w,1);
    fem_heat(w,a,fem_i(100));
    let dt=fem_ratio(1,4*steps); let i=0;
    while i<steps { fem_thermal_step(w,dt); i=i+1; }
    let numerical=f64_sub(fem_temperature(a),fem_temperature(b));
    // d(Ta-Tb)/dt=-6(Ta-Tb). At t=0.25, 100 exp(-1.5)=22.31301601484...
    let error=f64_magnitude(f64_sub(numerical,fem_ratio(2231301601484,100000000000)));
    ct_eq(fem_total_heat(w),fem_i(700),"conservative at every resolution");
    fem_close(w); return error;
}
fn ct_diffusion_convergence() {
    let a=ct_diffusion_error(20); let b=ct_diffusion_error(40); let c=ct_diffusion_error(80);
    ft_ok(f64_lt(c,fem_ratio(33,100)),"analytic thermal error below 0.33 K");
    ct_near(f64_div(a,b),fem_i(2),fem_ratio(4,100),"thermal first-order refinement 20 to 40");
    ct_near(f64_div(b,c),fem_i(2),fem_ratio(4,100),"thermal first-order refinement 40 to 80");
    return 0;
}
fn ct_transition_stream() {
    let w=fem_world(3,1,1); let m=fem_material(w,fem_i(2),fem_i(1000),0);
    fem_thermal(m,0,fem_one(),fem_i(300),fem_i(500),fem_i(800),fem_i(100),fem_i(400),0);
    let e=ct_triangle(w,m,fem_one());
    let buffer=alloc(fem_event_bytes(2)+16);
    store64(buffer,881); store64(buffer+8+fem_event_bytes(2),244);
    ft_ok(!fem_events_bind(w,0,1) && !fem_event_bytes(-1),"invalid event buffer");
    ft_ok(fem_events_bind(w,buffer+8,2),"bind borrowed transition buffer");
    // A prescribed hot body boils the panel solely by contact conduction.
    let b=fem_sphere(w,fem_ratio(1,4),fem_ratio(1,4),fem_ratio(3,4),fem_ratio(1,4),0);
    fem_sphere_heat(b,fem_i(100),fem_i(4000),fem_i(10000));
    let initial=fem_total_heat(w);
    ft_ok(fem_step(w,fem_ratio(1,1000)) && fem_state(e)==3,"contact heat alone causes full ablation");
    ft_ok(fem_event_count(w)==2 && !fem_events_dropped(w) && !fem_event(w,2),"two bounded events");
    let melt=fem_event(w,0); let vapor=fem_event(w,1);
    ft_ok(load64(melt)==2 && load64(vapor)==3 && !load64(vapor+24),"ordered transition kinds and element index");
    ct_eq(load64(vapor+16),fem_ratio(1,1000),"end-of-tick timestamp");
    ct_vec(vapor+32,fem_ratio(1,3),fem_ratio(1,3),0,"snapshot at the released cell centroid");
    ct_eq(load64(vapor+80),fem_one(),"packet mass");
    ct_eq(load64(vapor+96),fem_vapor_energy(w),"packet heat");
    ct_eq(f64_add(fem_total_heat(w),fem_vapor_energy(w)),initial,"contact plus ablation conserves joules");
    ft_ok(load64(buffer)==881 && load64(buffer+8+fem_event_bytes(2))==244,"event guards");
    fem_close(w);
    w=ct_pair_world(fem_one(),fem_one());
    ft_ok(fem_events_bind(w,buffer+8,1),"one transition slot");
    fem_break(w,fem_element(w,0)); fem_break(w,fem_element(w,1));
    ft_ok(fem_event_count(w)==1 && fem_events_dropped(w)==1 && load64(fem_event(w,0))==1,"event overflow never drops a physical fragment");
    ft_eq(fem_body_count(w),2,"both fragments survive overflow");
    fem_events_clear(w);
    ft_ok(!fem_event_count(w) && !fem_events_dropped(w),"clear per-frame stream");
    ft_ok(fem_events_bind(w,0,0),"disable event stream");
    return fem_close(w);
}
fn main(argc,argv) {
    ft_init(argc,argv);
    if ft_case("two-cell flux, dissimilar materials, crack and insulation") { ct_conduction(); ft_end(); }
    if ft_case("tetrahedral heat flux and fracture surfaces") { ct_solid_flux(); ft_end(); }
    if ft_case("fusion, resolidification, partial and complete ablation") { ct_fusion(); ft_end(); }
    if ft_case("thermal expansion, softening and convective cooling") { ct_thermal_stress(); ft_end(); }
    if ft_case("diffusion timestep convergence to exponential relaxation") { ct_diffusion_convergence(); ft_end(); }
    if ft_case("hot striker ablation and bounded transition snapshots") { ct_transition_stream(); ft_end(); }
    return ft_summary();
}
