// Portable articulated links. All arguments use the solver's world coordinates,
// metres, seconds, kilograms and binary32 words. No host or game dependencies.
import "api.flex";

// Point local +Z along a nonzero direction. Near -Z, form the half angle
// from the transverse length to avoid cancellation in 1 + cos(theta).
fn ph_link_frame_z(q,dir) {
    let x=load64(dir);let y=load64(dir+8);let z=load64(dir+16);
    let len=ph_sqrt(ph_vdot(dir,dir));
    let qw=ph_add(len,z);
    if ph_lt(z,0) {
        let r2=ph_add(ph_mul(x,x),ph_mul(y,y));
        if !r2 {ph_vset(q,0x3f800000,0,0);store64(q+24,0);return 1;}
        qw=ph_div(r2,ph_sub(len,z));
    }
    ph_vset(q,ph_neg(y),x,0);store64(q+24,qw);return ph_qnorm(q);
}
// Join a cylindrical mass to any parent at 'start' with a ball joint.
// The distal sphere is its contact pad. Additional colliders can be attached
// in the link frame (origin at the centre, +Z toward 'end').
fn ph_link_add_raw(w,parent,start,end,radius,mass) {
    if parent<0 || parent>=load64(w+8) || load64(w+8)>=load64(w+40) ||
       load64(w+16)>=load64(w+48) || load64(w+32)>=load64(w+64) ||
       !ph_finite(radius) || !ph_lt(0,radius) || !ph_finite(mass) || !ph_lt(0,mass) {return -1;}
    let t=ph_scratch(w);
    ph_vsub(t,end,start);
    let len2=ph_vdot(t,t);
    if !ph_finite(len2) || !ph_lt(0x2b8cbccc,len2) {return -1;}
    let half=ph_mul(ph_sqrt(len2),0x3f000000);
    let transverse=ph_cylinder_inertia_raw(mass,radius,half,0);
    let axial=ph_cylinder_inertia_raw(mass,radius,half,1);
    ph_mad(t+24,start,t,0x3f000000);
    let id=ph_body_add_raw(w,1,load64(t+24),load64(t+32),load64(t+40),mass,transverse,transverse,axial);
    let body=ph_body(w,id);
    ph_link_frame_z(body+32,t);ph_cache_body(body);
    ph_shape_add_raw(w,id,2,0,0,half,radius,0,0);
    let a=ph_body(w,parent);
    ph_cache_body(a);
    ph_vsub(t+24,start,a+8);
    ph_unrotate(t+48,a+256,t+24);
    ph_joint_6dof_add_raw(w,parent,id,PH_LOCK_BALL,1,load64(t+48),load64(t+56),load64(t+64),
        0,0,ph_neg(half),0,0,0,0x3f800000,0,0,0,0x3f800000);
    return id;
}
// Initial centre velocity and minimum-spin angular velocity for two moving
// endpoints. Stretch along the link cannot be represented by a rotation.
fn ph_link_velocity_raw(w,id,start,end,vstart,vend) {
    let t=ph_scratch(w);let b=ph_body(w,id);
    ph_vsub(t,end,start);ph_vsub(t+24,vend,vstart);
    ph_mad(b+64,vstart,t+24,0x3f000000);
    ph_cross(b+88,t,t+24);
    ph_scale(b+88,b+88,ph_rcp(ph_vdot(t,t)));
    return id;
}

// In link-local coordinates, align the hinge Z with the pivot axis and
// its X with the projected long axis. This makes the hinge coordinate
// the signed bend between links, including when built in a nonzero pose.
fn ph_link_hinge_frame(q,b,axis,t) {
    ph_cache_body(b);
    ph_unrotate(t,b+256,axis);
    ph_link_frame_z(t+24,t);
    let x=ph_neg(load64(t));let y=ph_neg(load64(t+8));
    let r2=ph_add(ph_mul(x,x),ph_mul(y,y));
    let z=y;let w=ph_add(ph_sqrt(r2),x);
    if ph_lt(r2,0x2b8cbccc) {z=0;w=0x3f800000;}
    else if ph_lt(x,0) {z=ph_sub(ph_sqrt(r2),x);w=y;}
    ph_vset(t+56,0,0,z);store64(t+80,w);ph_qnorm(t+56);
    ph_qmul(q,t+24,t+56);
    return ph_qnorm(q);
}
// Configure the ball joint made by ph_link_add_raw as a limited hinge.
// The axis is a world vector. Limits are signed radians about this axis.
fn ph_link_hinge_raw(w,id,axis,lo,hi) {
    if id<0 || id>=load64(w+32) || !ph_finite(lo) || !ph_finite(hi) || ph_lt(hi,lo) {return 0;}
    let j=ph_joint(w,id);let flags=load64(j+16);
    if (flags&255)!=2 || ((flags>>8)&63)!=PH_LOCK_BALL {return 0;}
    let len2=ph_vdot(axis,axis);
    if !ph_finite(len2) || !ph_lt(0x2b8cbccc,len2) {return 0;}
    let t=ph_scratch(w);
    ph_normalize(t,axis);
    if !ph_link_hinge_frame(t+24,ph_body(w,load64(j)),t,t+88) ||
       !ph_link_hinge_frame(t+56,ph_body(w,load64(j+8)),t,t+88) {return 0;}
    let i=0;
    while i<4 {store64(j+48+i*8,ph_pack2(load64(t+24+i*16),load64(t+32+i*16)));i=i+1;}
    store64(j+16,(flags&(~(63<<8)))|(PH_LOCK_HINGE<<8));
    ph_joint_set_limits_raw(w,id,1,lo,hi);
    return 1;
}
