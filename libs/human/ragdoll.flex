// Optional bridge to the fixed-tick game solver. A game owns the ragdoll
// world and decides when to launch, step, interpolate and resume a clip.
import "../human.flex";
import "../game/ragdoll.flex";

fn hu_spine(p) {return hu_shoulder_y(p)-hu_socket_drop(p)-hu_hip_y(p);}
fn hu_rag_scale(p) {return hu_h(p)*1000/1750;}
fn hu_rag_units(value,scale) {return (value*1000+scale/2)/scale;}
fn hu_rag_joint(p,index) {return engine_world_position(load64(p),human_bone(p,index));}
fn hu_rag_center(out,a,b) {
    return en_vec(out,(game_x(a)+game_x(b))/2,(game_y(a)+game_y(b))/2,(game_z(a)+game_z(b))/2);
}
// The ragdoll uses -Z forward and side +1 on the right. The sculpt is
// authored facing +Z, then turned by the retained root.
fn human_ragdoll_launch(p,r,vx,vy,vz) {
    if !r || !human_root(p) || engine_parent(load64(p),human_root(p))!=0 ||
       vx< -10000 || vx>10000 || vy< -10000 || vy>10000 || vz< -10000 || vz>10000 {return 0;}
    let e=load64(p);
    let bone=1;
    while bone<HUMAN_JOINTS {
        if !engine_alive(e,human_bone(p,bone)) {return 0;}
        bone=bone+1;
    }
    if !human_sync(p) || !en_world(e) || load64(en_node(e,human_root(p))+224)!=1000 {return 0;}
    let scale=hu_rag_scale(p);
    if !game_ragdoll_spawn(r,load64(p+40),load64(p+48),load64(p+56),load64(p+64),scale) {return 0;}
    let c=game_ragdoll_character(r);store64(c+24,human_radius(p));store64(c+32,hu_h(p));
    if !game_ragdoll_limbs(r,hu_rag_units(hu_sh(p),scale),hu_rag_units(hu_upper(p),scale),
       hu_rag_units(hu_fore(p),scale),hu_rag_units(hu_leg_x(p),scale),
       hu_rag_units(hu_thigh(p),scale),hu_rag_units(hu_shin(p),scale)) {return 0;}
    let rest=game_ragdoll_rest(r);let hip=hu_hip_y(p);let shoulder=hip+hu_spine(p);
    en_vec(rest,0,hu_rag_units(hip,scale),0);
    en_vec(rest+24,0,hu_rag_units(shoulder,scale),0);
    en_vec(rest+48,0,hu_rag_units(human_eye_height(p),scale),-hu_rag_units(21,scale));
    let s= -1;
    while s<=1 {
        let x=hu_rag_units(hu_sh(p),scale)*s;let z=hu_rag_units(hu_leg_x(p),scale)*s;
        en_vec(game_ragdoll_elbow(rest,s),x,hu_rag_units(shoulder-hu_upper(p),scale),0);
        en_vec(game_ragdoll_hand(rest,s),x,hu_rag_units(shoulder-hu_upper(p)-hu_fore(p),scale),0);
        en_vec(game_ragdoll_knee(rest,s),z,hu_rag_units(hip-hu_thigh(p),scale),0);
        en_vec(game_ragdoll_foot(rest,s),z,hu_rag_units(hu_ankle(p),scale),0);
        s=s+2;
    }
    game_ragdoll_pose(r);
    // Launch from this tick's evaluated animation, including a bent knee.
    en_copy(r,hu_rag_joint(p,HUMAN_PELVIS),24);
    hu_rag_center(r+24,hu_rag_joint(p,HUMAN_RIGHT_SHOULDER),hu_rag_joint(p,HUMAN_LEFT_SHOULDER));
    let up=engine_world_basis(e,human_bone(p,HUMAN_HEAD))+24;
    game_ragdoll_offset(r+48,hu_rag_joint(p,HUMAN_HEAD),up,107*hu_head_scale(p)/1000);
    s= -1;
    while s<=1 {
        let joint=HUMAN_LEFT_SHOULDER;if s>0 {joint=HUMAN_RIGHT_SHOULDER;}
        en_copy(game_ragdoll_elbow(r,s),hu_rag_joint(p,joint+1),24);
        en_copy(game_ragdoll_hand(r,s),hu_rag_joint(p,joint+2),24);
        en_copy(game_ragdoll_knee(r,s),hu_rag_joint(p,joint+4),24);
        en_copy(game_ragdoll_foot(r,s),hu_rag_joint(p,joint+5),24);
        s=s+2;
    }
    return game_ragdoll_launch(r,vx,vy,vz);
}
// The ten fractions sum to 1000. Their masses, like the broad-phase box,
// are gameplay approximations. The segment lengths come from the rig.
fn hu_rag_links(p,links) {
    let mass=human_mass_kg(p);let radius=hu_rag_scale(p)/9;
    let neck=human_eye_height(p)-hu_hip_y(p)-hu_spine(p);
    en_vec(links,hu_spine(p),hu_depth(p)+20,mass*460);
    en_vec(links+24,fixed3_root(neck*neck+441),hu_head(p)*45/100,mass*80);
    let i=0;
    while i<2 {
        let arm=links+48+i*96;
        en_vec(arm,hu_upper(p),game_min(radius,hu_arm_r(p)),mass*38);
        en_vec(arm+24,hu_fore(p),game_min(radius,hu_arm_r(p)*77/100),mass*27);
        en_vec(arm+48,hu_thigh(p),game_min(radius,hu_leg_x(p)),mass*106);
        en_vec(arm+72,hu_shin(p),game_min(radius,hu_knee_r(p)),mass*59);
        i=i+1;
    }
    return links;
}
fn human_ragdoll_step(p,w,id,recover,visual) {
    let r=game_ragdoll(w,id);
    if !p || !load64(p) || !game_ragdoll_character(r) || game_ragdoll_scale(r)!=hu_rag_scale(p) {return 0;}
    let b=hu_stage(p);if !b {return 0;}
    return game_ragdoll_step_fitted(w,id,recover,visual,hu_rag_links(p,b+512));
}
fn hu_rag_local(out,frame,v) {
    let x=game_x(v);let y=game_y(v);let z=game_z(v);
    return en_vec(out,en_dot(frame,x,y,z),en_dot(frame+24,x,y,z),en_dot(frame+48,x,y,z));
}
fn hu_rag_rot(p,joint,m) {
    let c=fixed3_root(game_x(m)*game_x(m)+game_y(m)*game_y(m));
    let rx=0;let rz=0;
    if c<40 {rz=fixed3_atan2_mdeg(-game_x(m+24),game_y(m+24));}
    else {
        rx=fixed3_atan2_mdeg(game_z(m+24),game_z(m+48));
        rz=fixed3_atan2_mdeg(game_y(m),game_x(m));
    }
    return hu_rot(p,joint,rx,fixed3_atan2_mdeg(-game_z(m),c),rz);
}
fn hu_rag_dir(out,frame,a,b) {
    en_vec(out,(game_x(b)-game_x(a))*1000,(game_y(b)-game_y(a))*1000,(game_z(b)-game_z(a))*1000);
    hu_rag_local(out,frame,out);return fixed3_normalize(out);
}
// The primary axis follows the whole upper link. The joint-plane normal
// fixes twist, so one local X rotation fits the lower link and its band.
fn hu_rag_limb(p,b,frame,socket,mid,end,joint,slot,arm) {
    let m=frame+144;let up=m+24;let lower=m+72;
    if !hu_rag_dir(up,frame,mid,socket) {en_vec(up,0,1000000,0);}
    if !hu_rag_dir(lower,frame,end,mid) {en_copy(lower,up,24);}
    if arm {fixed3_cross(m,lower,up);}else {fixed3_cross(m,up,lower);}
    let sine=fixed3_root(game_x(m)*game_x(m)+game_y(m)*game_y(m)+game_z(m)*game_z(m));
    let dot=en_dot(up,game_x(lower),game_y(lower),game_z(lower));
    let angle=game_min(120000,fixed3_atan2_mdeg(sine,dot));
    if arm {angle= -angle;}
    if sine<5000 {
        en_vec(m,game_y(up),-game_x(up),0);
        if game_y(up)<0 {en_vec(m,-game_x(m),-game_y(m),0);}
    }
    if !fixed3_normalize(m) {en_vec(m,1000000,0,0);}
    fixed3_cross(m+48,m,up);
    return hu_rag_rot(p,joint,m) && hu_rot(p,joint+1,angle,0,0) && hu_rot(p,joint+2,0,0,0) &&
        hu_hinge(p,b,arm,joint,slot,angle,0);
}
fn human_ragdoll_sample(p,r,fraction) {
    if !human_root(p) || !game_ragdoll_character(r) || fraction<0 || fraction>1000 ||
       game_ragdoll_scale(r)!=hu_rag_scale(p) || !human_sync(p) {return 0;}
    let b=hu_stage(p);if !b {return 0;}
    // The sample and frames sit well beyond the bend and trouser vertices.
    let pose=b+hu_staging_bytes-1024;let frame=pose+264;let yaw=game_ragdoll_yaw(r);
    if !game_ragdoll_sample(pose,r,fraction) {return 0;}
    let floor=game_y(game_ragdoll_character(r));
    if !human_place(p,game_x(pose),floor,game_z(pose),yaw) {return 0;}
    game_ragdoll_frame(frame,yaw,pose,pose+24);
    let root=en_rotation(frame+72,0,180000-yaw,0);let local=frame+144;
    let i=0;
    while i<72 {
        let a=frame+i;
        if i!=24 {en_vec(a,-game_x(a),-game_y(a),-game_z(a));}
        hu_rag_local(local+i,root,a);i=i+24;
    }
    store64(p+104,1);
    if !hu_pos(p,1,0,game_y(pose)-floor,0) || !hu_rag_rot(p,1,local) ||
       !hu_pos(p,2,0,hu_spine(p)+hu_socket_drop(p),0) || !hu_rot(p,2,0,0,0) {return 0;}
    let head=frame+144;
    if !hu_rag_dir(head,frame,pose+24,pose+48) {en_vec(head,0,1000000,0);}
    let rx=fixed3_atan2_mdeg(game_z(head),fixed3_root(game_x(head)*game_x(head)+game_y(head)*game_y(head)));
    rx=rx-fixed3_atan2_mdeg(21,human_eye_height(p)-hu_hip_y(p)-hu_spine(p));
    if !hu_rot(p,HUMAN_HEAD,rx,0,fixed3_atan2_mdeg(-game_x(head),game_y(head))) {return 0;}
    let s= -1;
    while s<=1 {
        let joint=HUMAN_LEFT_SHOULDER;let slot=70;
        if s>0 {joint=HUMAN_RIGHT_SHOULDER;slot=38;}
        let socket=game_ragdoll_offset(frame+72,pose+24,frame,-s*hu_sh(p));
        if !hu_rag_limb(p,b,frame,socket,game_ragdoll_elbow(pose,s),game_ragdoll_hand(pose,s),joint,slot,1) {return 0;}
        game_ragdoll_offset(socket,pose,frame,-s*hu_leg_x(p));
        if !hu_rag_limb(p,b,frame,socket,game_ragdoll_knee(pose,s),game_ragdoll_foot(pose,s),joint+3,slot+1,0) {return 0;}
        s=s+2;
    }
    return hu_yoke(p,b,0);
}
