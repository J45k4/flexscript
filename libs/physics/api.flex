// Platform-independent rigid-body physics arena construction & joint API.
// Imports only solver.flex (no syscalls, JSON, graphics, or host.flex), so
// it compiles identically on native, wasm32, and device targets.
import "solver.flex";

global PH_LOCK_WELD=63;
global PH_LOCK_HINGE=31;
global PH_LOCK_SLIDER=59;
global PH_LOCK_CYLINDRICAL=27;
global PH_LOCK_PLANAR=28;
global PH_LOCK_BALL=7;

fn ph_zero_bytes(ptr,bytes) {
    let i=0;
    while i<bytes {
        store64(ptr+i,0);
        i=i+8;
    }
    return ptr;
}
fn ph_world_bytes_raw(bodies,shapes,contacts,joints) {
    return 256+bodies*448+shapes*256+contacts*384+joints*128+16384;
}
fn ph_world_init_raw(w,bodies,shapes,contacts,joints) {
    let bytes=ph_world_bytes_raw(bodies,shapes,contacts,joints);
    ph_zero_bytes(w,bytes);
    store64(w,1);
    store64(w+40,bodies);
    store64(w+48,shapes);
    store64(w+56,contacts);
    store64(w+64,joints);
    store64(w+72,256);
    store64(w+80,256+bodies*448);
    store64(w+88,256+bodies*448+shapes*256);
    store64(w+96,256+bodies*448+shapes*256+contacts*256);
    store64(w+104,bytes-16384);
    store64(w+248,256+bodies*448+shapes*256+contacts*256+joints*128);
    store64(w+112,bytes);
    store64(w+120,0x3b03126f);
    store64(w+144,0xc11cf5c3);
    store64(w+152,0x3f4ccccd);
    store64(w+168,12);
    store64(w+200,0x3851b717);
    store64(w+208,0x3e4ccccd);
    return w;
}
fn ph_settings_raw(w,dt,iterations,friction,restitution) {
    store64(w+120,dt);
    store64(w+168,iterations);
    store64(w+152,friction);
    store64(w+160,restitution);
    store64(w+24,0);
    store64(w+240,0);
    return w;
}
fn ph_body_add_raw(w,kind,x,y,z,mass,ix,iy,iz) {
    let n=load64(w+8);
    if n>=load64(w+40) {
        return -1;
    }
    let b=ph_body(w,n);
    store64(b,kind);
    ph_vset(b+8,x,y,z);
    store64(b+56,1065353216);
    if kind==1 {
        store64(b+112,ph_rcp(mass));
        ph_vset(b+120,ph_rcp(ix),ph_rcp(iy),ph_rcp(iz));
    }
    store64(w+8,n+1);
    ph_cache_body(b);
    return n;
}
fn ph_body_set_quat_raw(w,id,x,y,z,qw) {
    let b=ph_body(w,id);
    ph_vset(b+32,x,y,z);
    store64(b+56,qw);
    ph_qnorm(b+32);
    ph_cache_body(b);
    return id;
}
fn ph_body_set_filter_raw(w,id,group,mask) {
    let b=ph_body(w,id);
    store64(b+408,group);
    store64(b+416,mask);
    return id;
}
fn ph_shape_add_raw(w,body,kind,x,y,z,hx,hy,hz) {
    let n=load64(w+16);
    if n>=load64(w+48) {
        return -1;
    }
    let s=ph_shape(w,n);
    store64(s,body);
    store64(s+8,kind);
    ph_vset(s+16,x,y,z);
    store64(s+64,1065353216);
    ph_vset(s+72,hx,hy,hz);
    store64(w+16,n+1);
    return n;
}
fn ph_shape_set_quat_raw(w,id,x,y,z,qw) {
    let s=ph_shape(w,id);
    ph_vset(s+40,x,y,z);
    store64(s+64,qw);
    ph_qnorm(s+40);
    return id;
}
fn ph_box_inertia_raw(mass,hx,hy,hz,axis) {
    let a=hy;
    let b=hz;
    if axis==1 {
        a=hx;
    }
    else if axis==2 {
        a=hx;
        b=hy;
    }
    return ph_mul(ph_mul(mass,0x3eaaaaab),ph_add(ph_mul(a,a),ph_mul(b,b)));
}
fn ph_box_body_raw(w,kind,x,y,z,mass,hx,hy,hz) {
    if load64(w+16)>=load64(w+48) {return -1;}
    let body=ph_body_add_raw(w,kind,x,y,z,mass,ph_box_inertia_raw(mass,hx,hy,hz,0),
        ph_box_inertia_raw(mass,hx,hy,hz,1),ph_box_inertia_raw(mass,hx,hy,hz,2));
    if body<0 {return -1;}
    ph_shape_add_raw(w,body,1,0,0,0,hx,hy,hz);
    return body;
}
fn ph_sphere_inertia_raw(mass,radius) {
    return ph_mul(ph_mul(mass,0x3ecccccd),ph_mul(radius,radius));
}
fn ph_cylinder_inertia_raw(mass,radius,halfheight,is_axial) {
    let r2=ph_mul(radius,radius);
    if is_axial {
        return ph_mul(ph_mul(mass,r2),1056964608);
    }
    let h2=ph_mul(halfheight,halfheight);
    return ph_mul(mass,ph_add(ph_mul(r2,0x3e800000),ph_mul(h2,0x3eaaaaab)));
}
fn ph_joint_6dof_add_raw(w,a,b,lock_mask,no_collide,ax,ay,az,bx,by,bz,qax,qay,qaz,qaw,qbx,qby,qbz,qbw) {
    let n=load64(w+32);
    if n>=load64(w+64) {
        return -1;
    }
    let joint=ph_joint(w,n);
    ph_zero_bytes(joint,128);
    store64(joint,a);
    store64(joint+8,b);
    let nc=0;
    if no_collide {
        nc=1;
    }
    store64(joint+16,2|((lock_mask&63)<<8)|(nc<<21));
    store64(joint+24,ph_pack2(ax,ay));
    store64(joint+32,ph_pack2(az,bx));
    store64(joint+40,ph_pack2(by,bz));
    store64(joint+48,ph_pack2(qax,qay));
    store64(joint+56,ph_pack2(qaz,qaw));
    store64(joint+64,ph_pack2(qbx,qby));
    store64(joint+72,ph_pack2(qbz,qbw));
    store64(w+32,n+1);
    return n;
}
fn ph_joint_set_motor_raw(w,id,mode,target_pos,target_vel,max_force,kp,damping) {
    let joint=ph_joint(w,id);
    let jf=load64(joint+16);
    jf=(jf&(~(7<<16)))|((mode&7)<<16);
    store64(joint+16,jf);
    store64(joint+80,ph_pack2(target_pos,target_vel));
    store64(joint+88,ph_pack2(max_force,kp));
    let acc_m=ph_hi32(load64(joint+104));
    store64(joint+104,ph_pack2(damping,acc_m));
    return id;
}
fn ph_joint_set_limits_raw(w,id,enabled,lo,hi) {
    let joint=ph_joint(w,id);
    let jf=load64(joint+16);
    if enabled {
        jf=jf|(1<<20);
    }
    else {
        jf=jf&(~(1<<20));
    }
    store64(joint+16,jf);
    store64(joint+96,ph_pack2(lo,hi));
    return id;
}
fn ph_joint_coord_raw(w,id) {
    return ph_hi32(load64(ph_joint(w,id)+112));
}
fn ph_gear_add_raw(w,a,pa,b,pb,nax,nay,naz,nbx,nby,nbz,ratio,max_torque) {
    let n=load64(w+32);
    if n>=load64(w+64) {
        return -1;
    }
    let joint=ph_joint(w,n);
    ph_zero_bytes(joint,128);
    store64(joint,a);
    store64(joint+8,b);
    store64(joint+16,3);
    store64(joint+24,pa);
    store64(joint+32,pb);
    store64(joint+40,ph_pack2(nax,nay));
    store64(joint+48,ph_pack2(naz,nbx));
    store64(joint+56,ph_pack2(nby,nbz));
    store64(joint+64,ph_pack2(ratio,max_torque));
    store64(w+32,n+1);
    return n;
}
