// One short-lived world-space tracer per shooter. Even the faster rifle
// has a longer firing interval than the lifetime of a streak.
import "arena.flex";

global qt_data=0;
global qt_meshes=0;
global qt_shooter=0;
global qt_serial=0;
global QT_LIFE=80;
fn qt_record(i) {return qt_data+96*i;}
fn qt_reset() {
    qt_shooter=0;
    if !qt_data {
        qt_data=alloc(576);if qt_data<=0 {return 0;}
        gui__zero(qt_data,576);
    }
    let i=0;while i<6 {gui__zero(qt_record(i),64);i=i+1;}
    return 1;
}
fn qt_tick(dt) {
    if !qt_data {return 0;}
    let i=0;
    while i<6 {
        let p=qt_record(i);store64(p+8,en_max(0,load64(p+8)-dt));i=i+1;
    }
    return 1;
}
fn qt_shot(i,x,y,z,dx,dy,dz,d) {
    if !qt_data {return 0;}
    // Clip a miss at the perimeter, even if the skyline continues beyond it.
    let w=16000;let h=21000;if q_small_map {w=9000;h=11500;}
    if dx>0 {d=en_min(d,(w-x)*1000000/dx);}else if dx<0 {d=en_min(d,(-w-x)*1000000/dx);}
    if dz>0 {d=en_min(d,(h-z)*1000000/dz);}else if dz<0 {d=en_min(d,(-h-z)*1000000/dz);}
    if d<30 {return 0;}
    let p=qt_record(i);qt_serial=qt_serial+1;
    store64(p,qt_serial);store64(p+8,QT_LIFE);
    en_vec(p+16,x,y,z);en_vec(p+40,x+dx*d/1000000,y+dy*d/1000000,z+dz*d/1000000);
    return 1;
}
fn qt_guard(i,x,z,hit) {
    let dx=q_px-x;let dz=q_pz-z;let dy=q_py-1520;
    let d=en_max(1,q_dist(dx,dz));
    if !hit {
        // Keep the guard's established hit roll. Misses pass to one side.
        let miss=(1-2*((i+q_time/80)%2))*850;
        dx=dx+dz*miss/d;dz=dz-(q_px-x)*miss/d;
    }
    let len=en_max(1,fixed3_root(dx*dx+dy*dy+dz*dz));
    dx=dx*1000000/len;dy=dy*1000000/len;dz=dz*1000000/len;
    if !hit {len=65000;}
    if dy<0 {len=en_min(len,1520*1000000/(-dy));}
    return qt_shot(i+1,x,1520,z,dx,dy,dz,q_cover(x,1520,z,dx,dy,dz,len));
}
fn qt_build(e) {
    if !qt_reset() {return 0;}
    // Share a small set of aspect ratios. Scaling a single box uniformly
    // would make short shots invisible and long shots very wide at the muzzle.
    if !qt_meshes {qt_meshes=alloc(88);if qt_meshes<=0 {return 0;}}
    let i=0;
    while i<11 {
        let mesh=engine_box(e,1,1,4<<i);if !mesh {return 0;}
        store64(qt_meshes+i*8,mesh);i=i+1;
    }
    let white=engine_pbr(e,0xffeea2,0,800,0,5800,0);
    let amber=engine_pbr(e,0xff8325,0,800,0,2400,0);
    i=0;
    while i<6 {
        let p=qt_record(i);
        let a=engine_add(e,0,load64(qt_meshes),amber);
        let b=engine_add(e,0,load64(qt_meshes),white);
        if !a || !b {return 0;}
        store64(p+64,a);store64(p+72,b);
        engine_flags(e,a,ENGINE_HIDDEN|ENGINE_NO_SHADOW);
        engine_flags(e,b,ENGINE_HIDDEN|ENGINE_NO_SHADOW);i=i+1;
    }
    return 1;
}
fn qt_segment(e,id,x,y,z,dx,dy,dz,yaw,pitch,len,a,b,width) {
    if b-a<2 {return engine_flags(e,id,ENGINE_HIDDEN|ENGINE_NO_SHADOW);}
    let index=0;
    while index<10 && (b-a)*1000>(6<<index)*width {index=index+1;}
    let scale=(b-a)*1000/(4<<index);
    let mid=(a+b)/2;
    return engine_set_mesh(e,id,load64(qt_meshes+8*index)) && engine_flags(e,id,ENGINE_NO_SHADOW) &&
           engine_position(e,id,x+dx*mid/len,y+dy*mid/len,z+dz*mid/len) &&
           engine_rotation(e,id,pitch,-yaw,0) && engine_scale(e,id,scale);
}
fn qt_pose(e,i,eye,muzzle,vx,vy,vz) {
    let p=qt_record(i);let a=load64(p+64);let b=load64(p+72);
    let left=load64(p+8);
    if !left {
        return engine_flags(e,a,ENGINE_HIDDEN|ENGINE_NO_SHADOW) &&
               engine_flags(e,b,ENGINE_HIDDEN|ENGINE_NO_SHADOW);
    }
    let x=load64(muzzle);let y=load64(muzzle+8);let z=load64(muzzle+16);
    let dx=load64(p+40)-x;let dy=load64(p+48)-y;let dz=load64(p+56)-z;
    let flat=q_dist(dx,dz);let len=en_max(1,q_dist(flat,dy));
    let yaw=fixed3_atan2_mdeg(dx,-dz);let pitch=fixed3_atan2_mdeg(dy,flat);
    let head=len*en_min(1000,460+(QT_LIFE-left)*15)/1000;
    let tail=len*en_max(0,1000-left*17)/1000;
    let width=1400;let split=0;
    if eye {
        // Keep the near part visible through the flash. Perspective makes
        // even a small gap at the barrel eat most of the apparent length.
        tail=len*en_max(0,32-left)/32;
        split=tail+en_min(1400,(head-tail)*4/5);
    }else {
        // A hit can end at the viewer's eye. Keep the luminous tip away
        // from the near plane and narrow close passes without changing hits.
        let t=render__limit(((vx-x)*dx+(vy-y)*dy+(vz-z)*dz)/len,0,len);
        let near=q_dist(q_dist(x-vx+dx*t/len,z-vz+dz*t/len),y-vy+dy*t/len);
        if near<400 {head=en_min(head,t-600);}
        width=render__limit(near*2,1800,32000);
        split=tail+(head-tail)*4/5;
    }
    // At point blank range a wall can be closer than the gun barrel.
    if (load64(p+40)-load64(p+16))*dx+(load64(p+48)-load64(p+24))*dy+
       (load64(p+56)-load64(p+32))*dz<=0 {split=tail;head=tail;}
    return qt_segment(e,a,x,y,z,dx,dy,dz,yaw,pitch,len,tail,split,width) &&
           qt_segment(e,b,x,y,z,dx,dy,dz,yaw,pitch,len,split,head,width*2);
}
