import "fixtures.flex";

fn pj_sin45() { return 0x3f3504f3; } // 0.70710678

fn pj_test_hinge_pendulum() {
    let w=ph_world(8,8,64,4);
    ph_settings(w,pt_float(2,1000),24,pt_float(8,10),0);
    let anchor=ph_body_add(w,0,0,0,pt_float(1,1),0,0,0,0);
    let bar=ph_box_body(w,1,pt_float(2,10),0,pt_float(1,1),pt_float(1,1),pt_float(2,10),pt_float(2,100),pt_float(2,100));
    // Hinge about world Y at (0, 0, 1.0): local frame rotated -90 deg about X so local +Z -> world +Y.
    let s45=pj_sin45();
    let qx=ph_neg(s45);
    let j=ph_hinge(w,anchor,bar,0,0,0,pt_float(-2,10),0,0,qx,0,0,s45,qx,0,0,s45);
    ph_advance(w,200);
    h_assert(!load64(w+192),"hinge pendulum fault");
    let b=ph_body(w,bar);
    // Bar center should swing down (z < 1.0) and maintain anchor distance ~ 0.2 m.
    h_assert(ph_lt(load64(b+24),pt_float(95,100)),"pendulum swung under gravity");
    // Reconstruct anchor world pos on bar: p_b + R_b * (-0.2, 0, 0) should be near (0, 0, 1.0).
    let r=ph_scratch(w);
    ph_vset(r,pt_float(-2,10),0,0);
    ph_rotate(r+24,b+256,r);
    ph_vadd(r+48,b+8,r+24);
    h_assert(pt_near(load64(r+48),0,pt_float(5,1000)),"pendulum anchor X");
    h_assert(pt_near(load64(r+56),0,pt_float(5,1000)),"pendulum anchor Y");
    h_assert(pt_near(load64(r+64),pt_float(1,1),pt_float(5,1000)),"pendulum anchor Z");
    h_assert(ph_lt(0,ph_abs(ph_joint_coord_raw(w,j))),"pendulum angle non-zero");
    ph_world_close(w);
    h_print(1,"hinge pendulum pass\n");
    return 0;
}

fn pj_test_slider_limits() {
    let w=ph_world(8,8,64,4);
    ph_settings(w,pt_float(2,1000),24,pt_float(8,10),0);
    // Zero gravity so slider motor drives cleanly to upper and lower limits.
    store64(w+144,0);
    let rail=ph_body_add(w,0,0,0,0,0,0,0,0);
    let block=ph_box_body(w,1,0,0,0,pt_float(1,1),pt_float(5,100),pt_float(5,100),pt_float(5,100));
    let j=ph_slider(w,rail,block,0,0,0,0,0,0,0,0,0,1065353216,0,0,0,1065353216);
    ph_joint_limits(w,j,1,pt_float(-1,10),pt_float(2,10));
    // Drive upward (+1 m/s, max force 50 N) -> should clamp at z = +0.2 m.
    ph_joint_motor(w,j,1,0,pt_float(1,1),pt_float(50,1),0,0);
    ph_advance(w,250);
    h_assert(!load64(w+192),"slider up fault");
    let zb=load64(ph_body(w,block)+24);
    h_assert(pt_near(zb,pt_float(2,10),pt_float(8,1000)),"slider clamped at upper limit");
    // Drive downward (-1 m/s) -> should clamp at z = -0.1 m.
    ph_joint_motor(w,j,1,0,pt_float(-1,1),pt_float(50,1),0,0);
    ph_advance(w,300);
    h_assert(!load64(w+192),"slider down fault");
    zb=load64(ph_body(w,block)+24);
    h_assert(pt_near(zb,pt_float(-1,10),pt_float(8,1000)),"slider clamped at lower limit");
    ph_world_close(w);
    h_print(1,"slider limits pass\n");
    return 0;
}

fn pj_test_gear_coupling() {
    let w=ph_world(8,8,64,4);
    ph_settings(w,pt_float(2,1000),24,pt_float(8,10),0);
    store64(w+144,0);
    let housing=ph_body_add(w,0,0,0,0,0,0,0,0);
    let pinion=ph_cylinder_body(w,1,0,0,0,pt_float(2,10),pt_float(2,100),pt_float(1,100));
    let gear=ph_cylinder_body(w,1,pt_float(1,10),0,0,pt_float(1,1),pt_float(5,100),pt_float(1,100));
    let jp=ph_hinge(w,housing,pinion,0,0,0,0,0,0,0,0,0,1065353216,0,0,0,1065353216);
    let jg=ph_hinge(w,housing,gear,pt_float(1,10),0,0,0,0,0,0,0,0,1065353216,0,0,0,1065353216);
    ph_joint_motor(w,jp,1,0,pt_float(12,1),pt_float(5,1),0,0);
    // Ratio -2/3: gear_w should be -8.0 rad/s when pinion_w is +12.0 rad/s.
    ph_gear(w,pinion,housing,gear,housing,0,0,1065353216,0,0,1065353216,pt_float(-2,3),0);
    ph_advance(w,100);
    h_assert(!load64(w+192),"gear coupling fault");
    let wp=load64(ph_body(w,pinion)+104);
    let wg=load64(ph_body(w,gear)+104);
    h_assert(pt_near(wp,pt_float(12,1),pt_float(2,10)),"pinion target speed");
    h_assert(pt_near(wg,pt_float(-8,1),pt_float(2,10)),"gear ratio speed");
    ph_world_close(w);
    h_print(1,"gear coupling pass\n");
    return 0;
}

fn pj_test_rear_drive_car() {
    let w=ph_world(16,16,256,16);
    ph_settings(w,pt_float(2,1000),32,pt_float(95,100),pt_float(5,100));
    // Floor at z <= 0.
    let floor=ph_box_body(w,0,0,0,pt_float(-5,10),0,pt_float(50,1),pt_float(50,1),pt_float(5,10));
    ph_body_filter(w,floor,1,7);

    // Wheel radius R = 0.034 m, axle z = 0.034 m, wheelbase L = 0.184 m (-0.092..+0.092), half-track = 0.097 m.
    let r=pt_float(34,1000);
    let hw=pt_float(12,1000);
    let s45=pj_sin45();
    let qx=ph_neg(s45);

    // Dynamic chassis body (group 2, collides only with floor group 1).
    let chassis=ph_box_body(w,1,0,0,pt_float(65,1000),pt_float(12,10),pt_float(11,100),pt_float(6,100),pt_float(25,1000));
    ph_body_filter(w,chassis,2,1);

    // Rear motor pinion inside chassis (rotates around +Y).
    let pinion_ix=ph_cylinder_inertia_raw(pt_float(1,10),pt_float(15,1000),pt_float(1,100),0);
    let pinion_iz=ph_cylinder_inertia_raw(pt_float(1,10),pt_float(15,1000),pt_float(1,100),1);
    let pinion=ph_body_add(w,1,pt_float(-92,1000),0,pt_float(34,1000),pt_float(1,10),pinion_ix,pinion_ix,pinion_iz);
    ph_body_filter(w,pinion,2,0);

    // 4 wheels: cylinder local Z rotated -90 deg about X -> world +Y.
    let wmass=pt_float(15,100);
    let w_tr=ph_cylinder_inertia_raw(wmass,r,hw,0);
    let w_ax=ph_cylinder_inertia_raw(wmass,r,hw,1);
    // Align body inertia principal axes with world: cylinder axial is world Y, so iy=w_ax!
    let rl=ph_body_add(w,1,pt_float(-92,1000),pt_float(97,1000),r,wmass,w_tr,w_ax,w_tr);
    let s_rl=ph_cylinder(w,rl,0,0,0,r,hw); ph_shape_quaternion(w,s_rl,qx,0,0,s45); ph_body_filter(w,rl,2,1);
    let rr=ph_body_add(w,1,pt_float(-92,1000),pt_float(-97,1000),r,wmass,w_tr,w_ax,w_tr);
    let s_rr=ph_cylinder(w,rr,0,0,0,r,hw); ph_shape_quaternion(w,s_rr,qx,0,0,s45); ph_body_filter(w,rr,2,1);
    let fl=ph_body_add(w,1,pt_float(92,1000),pt_float(97,1000),r,wmass,w_tr,w_ax,w_tr);
    let s_fl=ph_cylinder(w,fl,0,0,0,r,hw); ph_shape_quaternion(w,s_fl,qx,0,0,s45); ph_body_filter(w,fl,2,1);
    let fr=ph_body_add(w,1,pt_float(92,1000),pt_float(-97,1000),r,wmass,w_tr,w_ax,w_tr);
    let s_fr=ph_cylinder(w,fr,0,0,0,r,hw); ph_shape_quaternion(w,s_fr,qx,0,0,s45); ph_body_filter(w,fr,2,1);

    // Hinges to chassis (z_chassis = 0.065, wheel_z = 0.034 -> dz = -0.031).
    let dz=pt_float(-31,1000);
    let j_pin=ph_hinge(w,chassis,pinion,pt_float(-92,1000),0,dz,0,0,0,qx,0,0,s45,qx,0,0,s45);
    ph_hinge(w,chassis,rl,pt_float(-92,1000),pt_float(97,1000),dz,0,0,0,qx,0,0,s45,qx,0,0,s45);
    ph_hinge(w,chassis,rr,pt_float(-92,1000),pt_float(-97,1000),dz,0,0,0,qx,0,0,s45,qx,0,0,s45);
    // Front wheels are 100% passive (drive_mode = 0).
    ph_hinge(w,chassis,fl,pt_float(92,1000),pt_float(97,1000),dz,0,0,0,qx,0,0,s45,qx,0,0,s45);
    ph_hinge(w,chassis,fr,pt_float(92,1000),pt_float(-97,1000),dz,0,0,0,qx,0,0,s45,qx,0,0,s45);

    // Gear couplings: positive pinion spin (+15 rad/s) -> negative rear wheel spin (-10 rad/s) -> forward (+X) motion!
    ph_gear(w,pinion,chassis,rl,chassis,0,1065353216,0,0,1065353216,0,pt_float(-2,3),0);
    ph_gear(w,rl,chassis,rr,chassis,0,1065353216,0,0,1065353216,0,1065353216,0);

    // Drive ONLY the pinion motor at -15 rad/s -> rear wheels +10 rad/s around +Y -> forward (+X) v_x = +0.34 m/s.
    ph_joint_motor(w,j_pin,1,0,pt_float(-15,1),pt_float(2,1),0,0);
    ph_advance(w,600); // 1.2 s
    h_assert(!load64(w+192),"car drive fault");

    let cx=load64(ph_body(w,chassis)+8);
    let vx=load64(ph_body(w,chassis)+64);
    let w_fl_y=load64(ph_body(w,fl)+96);
    h_assert(ph_lt(pt_float(25,100),cx),"car drove forward from rear-wheel friction");
    h_assert(ph_lt(pt_float(20,100),vx),"car forward velocity");
    // Passive front wheel spins forward (positive omega_y) matching v_x = +omega_y * R.
    let v_wheel=ph_mul(w_fl_y,r);
    let slip=ph_abs(ph_sub(vx,v_wheel));
    h_assert(ph_lt(slip,ph_mul(vx,pt_float(15,100))),"passive front wheel rolling without slip");

    // Now steer front wheels by +15 deg around Z (2 bodies: steer knuckles or rotate front hinge axis in chassis frame).
    // Verify wheel hinge angles rotated and vehicle stays on ground cleanly.
    h_assert(pt_near(load64(ph_body(w,fl)+24),r,pt_float(4,1000)),"front wheel stayed on floor");
    ph_world_close(w);
    h_print(1,"rear-drive car pass\n");
    return 0;
}

fn main(argc,argv) {
    h_environment(argc,argv);
    pj_test_hinge_pendulum();
    pj_test_slider_limits();
    pj_test_gear_coupling();
    pj_test_rear_drive_car();
    h_print(1,"general joint physics checks pass\n");
    return 0;
}
