// Host construction API. The solver itself imports no allocation, syscalls,
// JSON, graphics, MuJoCo, HIP or platform runtime.
import "articulation.flex";
import "../../scripts/lib/host.flex";
fn ph_positive(x) {
    return ph_finite(x) && ph_lt(0,x) && ph_lt(0x2b8cbccc,x) && ph_lt(x,0x501502f9);
}
fn ph_world_bytes(bodies,shapes,contacts,joints) {
    h_assert(bodies>0 && bodies<=1024 && shapes>=0 && shapes<=4096 && contacts>0 && contacts<=65536 && joints>=0 && joints<=1024,"physics arena capacity out of bounds");
    return ph_world_bytes_raw(bodies,shapes,contacts,joints);
}
fn ph_world_init(w,bodies,shapes,contacts,joints) {
    ph_world_bytes(bodies,shapes,contacts,joints);
    return ph_world_init_raw(w,bodies,shapes,contacts,joints);
}
fn ph_world(bodies,shapes,contacts,joints) {
    let size=ph_world_bytes(bodies,shapes,contacts,joints);
    let w=alloc(size);
    h_assert(w>0,"cannot allocate physics world");
    return ph_world_init(w,bodies,shapes,contacts,joints);
}
fn ph_world_close(w) {
    return syscall(11,w,load64(w+112),0,0,0,0);
}
fn ph_settings(w,dt,iterations,friction,restitution) {
    h_assert(ph_positive(dt) && !ph_lt(0x3c23d70a,dt) && iterations>=1 && iterations<=128 && ph_finite(friction) && !ph_lt(friction,0) && !ph_lt(0x40a00000,friction) && ph_finite(restitution) && !ph_lt(restitution,0) && !ph_lt(1065353216,restitution),"invalid physics settings");
    return ph_settings_raw(w,dt,iterations,friction,restitution);
}
// Optional support-patch angular tolerance: squared sine of the maximum
// angle (up to about 5.7 degrees). Zero retains conservative query defaults.
fn ph_contact_patch_tolerance(w,value) {
    h_assert(ph_finite(value) && !ph_lt(value,0) && !ph_lt(0x3c23d70a,value),"invalid contact patch tolerance");
    store64(ph_scratch(w)+16352,value);store64(w+24,0);store64(w+240,0);return 0;
}
fn ph_body_add(w,kind,x,y,z,mass,ix,iy,iz) {
    let n=load64(w+8);
    h_assert(kind>=0 && kind<=2 && n<load64(w+40),"invalid physics body or capacity");
    h_assert(ph_finite(x) && ph_finite(y) && ph_finite(z),"nonfinite body position");
    if kind==1 {
        h_assert(ph_positive(mass) && ph_positive(ix) && ph_positive(iy) && ph_positive(iz),"dynamic mass and inertia must be positive finite");
    }
    return ph_body_add_raw(w,kind,x,y,z,mass,ix,iy,iz);
}
fn ph_body_quaternion(w,id,x,y,z,qw) {
    h_assert(id>=0 && id<load64(w+8) && ph_finite(x) && ph_finite(y) && ph_finite(z) && ph_finite(qw),"invalid body quaternion");
    let b=ph_body(w,id);
    ph_vset(b+32,x,y,z);
    store64(b+56,qw);
    h_assert(ph_qnorm(b+32),"zero body quaternion");
    ph_cache_body(b);
    return id;
}
fn ph_shape_add(w,body,kind,x,y,z,hx,hy,hz) {
    let n=load64(w+16);
    h_assert(body>=0 && body<load64(w+8) && (kind==1 || kind==2 || kind==3) && n<load64(w+48),"invalid collider or capacity");
    h_assert(ph_finite(x) && ph_finite(y) && ph_finite(z) && ph_positive(hx) && (kind==2 || (ph_positive(hy) && (kind==3 || ph_positive(hz)))),"invalid collider dimensions");
    return ph_shape_add_raw(w,body,kind,x,y,z,hx,hy,hz);
}
fn ph_box(w,body,x,y,z,hx,hy,hz) {
    return ph_shape_add(w,body,1,x,y,z,hx,hy,hz);
}
fn ph_sphere(w,body,x,y,z,radius) {
    return ph_shape_add(w,body,2,x,y,z,radius,0,0);
}
fn ph_box_inertia(mass,hx,hy,hz,axis) {
    return ph_box_inertia_raw(mass,hx,hy,hz,axis);
}
fn ph_box_body(w,kind,x,y,z,mass,hx,hy,hz) {
    let body=ph_body_add(w,kind,x,y,z,mass,ph_box_inertia(mass,hx,hy,hz,0),ph_box_inertia(mass,hx,hy,hz,1),ph_box_inertia(mass,hx,hy,hz,2));
    ph_box(w,body,0,0,0,hx,hy,hz);
    return body;
}
fn ph_sphere_body(w,kind,x,y,z,mass,radius) {
    let inertia=ph_sphere_inertia_raw(mass,radius);
    let body=ph_body_add(w,kind,x,y,z,mass,inertia,inertia,inertia);
    ph_sphere(w,body,0,0,0,radius);
    return body;
}
// Lock the current complete relative pose. Disable +16 to release; the body
// then retains the physically solved linear/angular velocity and falls freely.
fn ph_weld(w,a,b) {
    h_assert(a>=0 && b>=0 && a<load64(w+8) && b<load64(w+8) && a!=b,"invalid weld body IDs");
    let n=load64(w+32);
    h_assert(n<load64(w+64),"weld capacity exceeded");
    let ba=ph_body(w,a);
    let bb=ph_body(w,b);
    h_assert(load64(ba+112) || load64(bb+112),"weld requires a dynamic body");
    ph_weld_capture_at(w,n,a,b,ph_scratch(w));
    store64(w+32,n+1);
    return n;
}
fn ph_cylinder(w,body,x,y,z,radius,halfheight) {
    return ph_shape_add(w,body,3,x,y,z,radius,halfheight,0);
}
fn ph_cylinder_body(w,kind,x,y,z,mass,radius,halfheight) {
    let transverse=ph_cylinder_inertia_raw(mass,radius,halfheight,0);
    let axial=ph_cylinder_inertia_raw(mass,radius,halfheight,1);
    let body=ph_body_add(w,kind,x,y,z,mass,transverse,transverse,axial);
    ph_cylinder(w,body,0,0,0,radius,halfheight);
    return body;
}
fn ph_body_filter(w,id,group,mask) {
    h_assert(id>=0 && id<load64(w+8),"invalid physics body ID");
    return ph_body_set_filter_raw(w,id,group,mask);
}
fn ph_shape_quaternion(w,id,x,y,z,qw) {
    h_assert(id>=0 && id<load64(w+16) && ph_finite(x) && ph_finite(y) && ph_finite(z) && ph_finite(qw),"invalid shape quaternion");
    return ph_shape_set_quat_raw(w,id,x,y,z,qw);
}
fn ph_joint_6dof(w,a,b,lock_mask,no_collide,ax,ay,az,bx,by,bz,qax,qay,qaz,qaw,qbx,qby,qbz,qbw) {
    h_assert(a>=0 && b>=0 && a<load64(w+8) && b<load64(w+8) && a!=b,"invalid 6-DOF joint body IDs");
    h_assert(load64(w+32)<load64(w+64),"joint capacity exceeded");
    return ph_joint_6dof_add_raw(w,a,b,lock_mask,no_collide,ax,ay,az,bx,by,bz,qax,qay,qaz,qaw,qbx,qby,qbz,qbw);
}
fn ph_hinge(w,a,b,ax,ay,az,bx,by,bz,qax,qay,qaz,qaw,qbx,qby,qbz,qbw) {
    return ph_joint_6dof(w,a,b,31,1,ax,ay,az,bx,by,bz,qax,qay,qaz,qaw,qbx,qby,qbz,qbw);
}
fn ph_slider(w,a,b,ax,ay,az,bx,by,bz,qax,qay,qaz,qaw,qbx,qby,qbz,qbw) {
    return ph_joint_6dof(w,a,b,59,1,ax,ay,az,bx,by,bz,qax,qay,qaz,qaw,qbx,qby,qbz,qbw);
}
fn ph_ball(w,a,b,ax,ay,az,bx,by,bz) {
    return ph_joint_6dof(w,a,b,7,1,ax,ay,az,bx,by,bz,0,0,0,1065353216,0,0,0,1065353216);
}
fn ph_joint_motor(w,id,mode,target_pos,target_vel,max_force,kp,damping) {
    h_assert(id>=0 && id<load64(w+32),"invalid physics joint ID");
    return ph_joint_set_motor_raw(w,id,mode,target_pos,target_vel,max_force,kp,damping);
}
fn ph_joint_limits(w,id,enabled,lo,hi) {
    h_assert(id>=0 && id<load64(w+32),"invalid physics joint ID");
    return ph_joint_set_limits_raw(w,id,enabled,lo,hi);
}
fn ph_gear(w,a,pa,b,pb,nax,nay,naz,nbx,nby,nbz,ratio,max_torque) {
    h_assert(a>=0 && b>=0 && pa>=0 && pb>=0 && a<load64(w+8) && b<load64(w+8) && pa<load64(w+8) && pb<load64(w+8),"invalid gear body IDs");
    h_assert(load64(w+32)<load64(w+64),"joint capacity exceeded");
    return ph_gear_add_raw(w,a,pa,b,pb,nax,nay,naz,nbx,nby,nbz,ratio,max_torque);
}
