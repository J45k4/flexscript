global HUMAN_STAND=0;
global HUMAN_IDLE=1;
global HUMAN_WALK=2;
global HUMAN_JOG=3;
global HUMAN_WAVE=4;

global HUMAN_ROOT=0;
global HUMAN_PELVIS=1;
global HUMAN_CHEST_JOINT=2;
global HUMAN_HEAD=3;
global HUMAN_EYE_MOUNT=4;
global HUMAN_RIGHT_SHOULDER=5;
global HUMAN_RIGHT_ELBOW=6;
global HUMAN_RIGHT_HAND=7;
global HUMAN_RIGHT_HIP=8;
global HUMAN_RIGHT_KNEE=9;
global HUMAN_RIGHT_FOOT=10;
global HUMAN_LEFT_SHOULDER=11;
global HUMAN_LEFT_ELBOW=12;
global HUMAN_LEFT_HAND=13;
global HUMAN_LEFT_HIP=14;
global HUMAN_LEFT_KNEE=15;
global HUMAN_LEFT_FOOT=16;
global HUMAN_JOINTS=17;
global HUMAN_FRAME_BYTES=104;

fn human_bone(p,joint) {
    if !p || joint<0 || joint>=HUMAN_JOINTS {return 0;}
    return load64(p+hu_bones+joint*8);
}
fn human_root(p) {return human_bone(p,HUMAN_ROOT);}
fn human_joint_parent(joint) {
    if joint<=HUMAN_ROOT || joint>=HUMAN_JOINTS {return -1;}
    if joint==HUMAN_RIGHT_SHOULDER || joint==HUMAN_LEFT_SHOULDER {return HUMAN_CHEST_JOINT;}
    if joint==HUMAN_RIGHT_HIP || joint==HUMAN_LEFT_HIP {return HUMAN_PELVIS;}
    return joint-1;
}
// A custom skin can read a child's pose without updating the scene or
// invalidating a settled frame. Write 13 words: translation in mm, three
// rotation columns in millionths and uniform scale in thousandths.
fn human_joint_local(p,joint,out) {
    if !out || !p || !load64(p) {return 0;}
    let n=en_node(load64(p),human_bone(p,joint));
    if !n {return 0;}
    en_copy(out,n+64,24);
    en_rotation(out+24,load64(n+88),load64(n+96),load64(n+104));
    store64(out+96,load64(n+112));return 1;
}
fn hu_joint(p,joint,parent) {
    let n=engine_group(load64(p),human_bone(p,parent));
    if n {store64(p+hu_bones+joint*8,n);}
    return n;
}
fn hu_pos(p,index,x,y,z) {return engine_position(load64(p),human_bone(p,index),x,y,z);}
fn hu_rot(p,index,x,y,z) {return engine_rotation(load64(p),human_bone(p,index),x,y,z);}
fn hu_rig(p) {
    let i=0;
    while i<HUMAN_JOINTS {
        if !hu_joint(p,i,human_joint_parent(i)) {return 0;}
        i=i+1;
    }
    // Keep fractions through the joint chain. Otherwise millimetre rounding
    // opens hairline cracks between a moving band and the neighbouring bone.
    return engine_submm_offset(load64(p),human_root(p),0,0,0);
}
fn hu_fit(p) {
    let hip=hu_hip_y(p);let shoulder=hu_shoulder_y(p);
    if !hu_pos(p,1,0,hip,0) || !hu_pos(p,2,0,shoulder-hip,0) ||
       !hu_pos(p,3,0,hu_chin(p)-shoulder,21) || !engine_scale(load64(p),human_bone(p,3),hu_head_scale(p)) ||
       !hu_pos(p,4,0,107,117) || !hu_rot(p,4,0,180000,0) {return 0;}
    let s= -1;let i=5;
    while s<=1 {
        if !hu_pos(p,i,s*hu_sh(p),-hu_socket_drop(p),0) || !hu_pos(p,i+1,0,-hu_upper(p),0) ||
           !hu_pos(p,i+2,0,-hu_fore(p),0) || !hu_pos(p,i+3,s*hu_leg_x(p),0,0) ||
           !hu_pos(p,i+4,0,-hu_thigh(p),0) || !hu_pos(p,i+5,0,-hu_shin(p),0) {return 0;}
        i=i+6;s=s+2;
    }
    return 1;
}
fn human_place(p,x,y,z,yaw) {
    if !p || !en_coord(x) || !en_coord(y) || !en_coord(z) {return 0;}
    yaw=yaw%360000;
    if load64(p) && (!hu_pos(p,0,x,y,z) || !hu_rot(p,0,0,180000-yaw,0)) {return 0;}
    en_vec(p+40,x,y,z);en_vec(p+472,x,y,z);store64(p+64,yaw);return 1;
}
// Follow a game_character without taking ownership of its movement.
fn human_drive(p,controller,yaw) {
    if !p || !controller {return 0;}
    return human_place(p,game_x(controller),game_y(controller),game_z(controller),yaw);
}
fn human_look(p,yaw,pitch) {
    if !p || yaw< -75000 || yaw>75000 || pitch< -45000 || pitch>45000 {return 0;}
    if load64(p+72)!=yaw || load64(p+80)!=pitch {
        store64(p+72,yaw);store64(p+80,pitch);store64(p+96,1);
    }
    return 1;
}
fn human_detach(p) {
    if !p || !load64(p) {return 0;}
    let root=human_root(p);if root {engine_remove(load64(p),root);}
    store64(p,0);store64(p+8,hu_all);store64(p+32,0);store64(p+120,0);
    // Drop scene handles and bend caches. The clip clock and its
    // crossfade origin must travel together into the next scene.
    render__view_zero(p+528,hu_poses-528);
    render__view_zero(p+hu_bones,hu_swing-hu_bones);return 1;
}
fn human_free(p) {
    if p {human_detach(p);engine_buffer_free(p,hu_bytes);}
    return 0;
}
fn human_period(action) {
    if action==HUMAN_WALK {return 1120;}
    if action==HUMAN_JOG {return 720;}
    if action==HUMAN_WAVE {return 1600;}
    if action==HUMAN_IDLE {return 3600;}
    return 0;
}
fn human_stride_mm(p,action) {
    if !p {return 0;}
    let length=hu_thigh(p)+hu_shin(p);
    if action==HUMAN_WALK {return 4*(length*285/1000);}
    if action==HUMAN_JOG {return 4*(length*375/1000);}
    return 0;
}
// A loaded arm can stay close to its rest pose while the opposite arm
// swings normally. Keep this with playback state across scene changes.
fn human_arm_swing(p,right,left) {
    if !p || right<0 || right>1000 || left<0 || left>1000 {return 0;}
    let a=p+hu_swing;
    if load64(a)!=right || load64(a+8)!=left {
        store64(a,right);store64(a+8,left);store64(p+96,1);
    }
    return 1;
}
// Two-link sagittal solve. While planted, foot Z is linear in time so a
// game advancing the root by one stride each cycle has no skating.
fn hu_leg_pose(p,q,down,z,pitch) {
    let a=hu_thigh(p);let b=hu_shin(p);
    let dot=game_clamp((down*down+z*z-a*a-b*b)*500000/(a*b),-1000000,1000000);
    let cross=fixed3_root(1000000000000-dot*dot);
    let knee=fixed3_atan2_mdeg(cross,dot);
    let thigh= -fixed3_atan2_mdeg(z,down)-fixed3_atan2_mdeg(b*cross,a*1000000+b*dot);
    en_vec(q,thigh,knee,pitch-thigh-knee);
}
// A pose contains a pelvis shift, torso and head Euler angles, then two
// sets of eleven angles for the arm, hand and leg. All angles are millidegrees.
fn hu_clip(p,action,ms,pose) {
    let period=human_period(action);let turn=0;
    if period {turn=(ms%period)*360000/period;}
    let sin=fixed3_sin(turn);let cos=fixed3_cos(turn);
    let stride=human_stride_mm(p,action)/4;let jog=action==HUMAN_JOG;
    let length=hu_thigh(p)+hu_shin(p);
    let lift=0;let sway=0;let pitch=0;let tilt=0;let twist=0;
    if stride {
        sway= -sin*14/1000000;twist= -cos*61/10000;tilt=sin/540;
        pitch=2100+6400*jog;
        lift= -6-length*(44+34*jog)*cos/1000000*cos/1000000000;
        if jog {lift=lift+length*64*sin/1000000*sin/1000000000;}
    }else if period {
        tilt=sin/770;pitch=cos/1000;twist=sin/420;
        lift= -length*4/1000;sway=7;
    }
    en_vec(pose,sway,lift,pitch);
    en_vec(pose+24,twist,tilt,-pitch);store64(pose+48,-twist*3/4);store64(pose+56,-tilt);
    if action==HUMAN_WAVE {en_vec(pose+40,800,-6000+sin/520,-4100);}
    let s= -1;let q=pose+64;
    if action==HUMAN_IDLE {
        store64(pose+40,670+cos/941);
        store64(pose+48,-twist*3/4+(human_get(p,HUMAN_EYES)-496)*48);
    }
    while s<=1 {
        let start=0;if s>0 {start=180000;}
        let phase=(turn+start)%360000;
        let clearance=game_max(0,game_max(hu_hip_r(p),hu_waist(p))+hu_arm_r(p)+hu_loose(p)-hu_sh(p));
        let pants=human_get(p,HUMAN_BOTTOM);
        if pants==HUMAN_CARGO || pants==HUMAN_WORKWEAR {clearance=clearance+19;}
        let spread=game_min(32000,1550+clearance*95);
        let shoulder=7500;let elbow= -17700;
        if stride {
            let swing=fixed3_cos(phase)*(17+jog*20)/1000;
            let gain=load64(p+hu_swing+(s+1)*4);
            shoulder=hu_mix(shoulder,5900-3400*jog+swing,gain);
            elbow=hu_mix(elbow,-22100-55700*jog+swing/7,gain);
        }else if period {
            shoulder=shoulder+s*sin/830+(human_get(p,HUMAN_ARMS)-975)*48;
            spread=spread+s*(human_get(p,HUMAN_JAW)-400)*5;
        }
        en_vec(q,shoulder,-s*6500,s*spread);en_vec(q+24,elbow,2800,-s*26900);
        if s>0 && action==HUMAN_WAVE {
            en_vec(q,-15600,75600,49500+sin/570);
            en_vec(q+24,-119000+sin/194,-6000+sin/63,-12100);
        }
        if stride {
            let t=phase%180000;let z=stride*(90000-t)/90000;let raise=0;let angle=0;
            if phase>=180000 {
                let f=fixed3_sin(t);
                z= -stride*fixed3_cos(t)/1000000;
                raise=length*(125+162*jog)*f/1000000*f/1000000000;
                angle=f*(10+16*jog)/1000;
            }
            if jog {raise=raise+game_max(0,lift+5);}
            let down=length+lift-raise;
            let roll=fixed3_atan2_mdeg(s*11-sway,down);
            hu_leg_pose(p,q+48,down,z,angle);
            store64(q+72,roll);store64(q+80,s*2300);
        }else if period {
            // A relaxed stance, with the feet slightly apart. Reverse
            // the hip roll at the ankles to keep both soles level.
            let roll=s*2880-420;
            let reach=length*fixed3_cos(roll)/1000000;
            hu_leg_pose(p,q+48,game_min(length,(length+lift)*length/reach),s*24,0);
            store64(q+72,roll);store64(q+80,s*8100);
        }else {en_vec(q+48,0,0,0);store64(q+72,0);store64(q+80,0);}
        s=s+2;q=q+88;
    }
}
fn hu_apply(p,b,refresh) {
    let pose=p+hu_poses;let q=pose+64;
    // Rotate the chest about the belt, not the clavicles. This keeps the
    // bottom of a shirt registered to the hips while running or waving.
    let basis=en_rotation(p+584,game_z(pose),load64(pose+24),load64(pose+32));
    let dy=hu_length(p);
    if !hu_pos(p,2,game_x(basis+24)*dy/1000000,game_y(basis+24)*dy/1000000+32,
        game_z(basis+24)*dy/1000000) {return 0;}
    if !hu_pos(p,1,game_x(pose),hu_hip_y(p)+game_y(pose),0) || !hu_rot(p,1,0,0,0) ||
       !hu_rot(p,2,game_z(pose),load64(pose+24),load64(pose+32)) ||
       !hu_rot(p,3,load64(pose+40)-load64(p+80),load64(pose+48)-load64(p+72),load64(pose+56)) {return 0;}
    let index=5;let slot=32;
    while index<17 {
        let elbow=load64(q+24);let knee=load64(q+56);
        if !hu_rot(p,index,game_x(q),game_y(q),game_z(q)) || !hu_rot(p,index+1,elbow,0,0) ||
           !hu_rot(p,index+2,load64(q+32),load64(q+40),0) ||
           !hu_rot(p,index+3,load64(q+48),0,load64(q+72)) || !hu_rot(p,index+4,knee,0,0) ||
           !hu_rot(p,index+5,load64(q+64),load64(q+80),-load64(q+72)) ||
           !hu_hinge(p,b,1,index,slot+6,elbow,refresh) ||
           !hu_hinge(p,b,0,index+3,slot+7,knee,refresh) {return 0;}
        index=index+6;slot=slot+32;q=q+88;
    }
    return hu_yoke(p,b,refresh);
}
fn hu_animation(p,b,refresh) {
    let pose=p+hu_poses;let to=pose+hu_pose_bytes;let from=to+hu_pose_bytes;
    let t=load64(p+24);let duration=load64(p+88);
    hu_clip(p,load64(p+16),t,to);
    if duration && t<duration {
        let u=t*1000/duration;u=u*u*(3000-2*u)/1000000;let i=0;
        while i<hu_pose_bytes {store64(to+i,hu_mix(load64(from+i),load64(to+i),u));i=i+8;}
    }else {store64(p+88,0);}
    en_copy(pose,to,hu_pose_bytes);store64(p+104,0);return hu_apply(p,b,refresh);
}
// All edits can be collected into one sync. Pose-only frames update only
// the four bend strips and trouser yoke, with no shape or material rebuilds.
fn human_sync(p) {
    if !p || !load64(p) || !engine_alive(load64(p),human_root(p)) {return 0;}
    let bits=load64(p+8);if !bits && !load64(p+96) {return 1;}
    if bits&255 {
        human_controller(p);
        if !hu_fit(p) {return 0;}
    }
    if load64(p+120) {
        if !hu_animation(p,0,0) {return 0;}
        store64(p+8,0);store64(p+96,0);return 1;
    }
    let b=hu_stage(p);if !b {return 0;}
    if bits && !hu_refit_head(p,b,bits) {return 0;}
    if bits&((1<<HUMAN_HAIR)|(1<<HUMAN_HAT)) && !hu_hairstyle(p,b) {return 0;}
    if bits&(1<<HUMAN_HAT) && !hu_hat(p,b) {return 0;}
    let fit=bits&(255|(1<<HUMAN_TOP)|(1<<HUMAN_BOTTOM)|(1<<HUMAN_SHOES));
    if fit && !hu_clothe(p,b,bits) {return 0;}
    // Gesture meshes are shared across people. Switch them only on clip
    // changes. The wrist transforms still blend over the whole transition.
    let gesture=hu_gesture(p);
    if !(bits&255) && gesture!=load64(p+112) &&
       (!hu_hand(p,b,5,37,-1) || !hu_hand(p,b,11,69,1)) {return 0;}
    if gesture!=load64(p+112) {bits=bits|(1<<HUMAN_GLOVES);}
    if bits&(255|(1<<HUMAN_TOP)|(1<<HUMAN_PRINT)) && !hu_back_print(p,b) {return 0;}
    if !hu_kit(p,b,bits) {return 0;}
    if (fit || load64(p+96) || (bits&((1<<HUMAN_EYES)|(1<<HUMAN_JAW)))) && !hu_animation(p,b,fit) {return 0;}
    if bits&(0x3c1a000|(15<<34)) && !hu_paint(p) {return 0;}
    store64(p+112,gesture);store64(p+8,0);store64(p+96,0);return 1;
}
fn human_fade(p,action,ms) {
    if !p || action<0 || action>HUMAN_WAVE || ms<0 || ms>60000 {return 0;}
    if !load64(p) {ms=0;}
    if ms {en_copy(p+hu_poses+hu_pose_bytes*2,p+hu_poses,hu_pose_bytes);}
    store64(p+16,action);store64(p+24,0);store64(p+88,ms);store64(p+96,1);
    return !load64(p) || human_sync(p);
}
fn human_play(p,action) {return human_fade(p,action,0);}
fn human_action(p) {if !p {return -1;}return load64(p+16);}
fn human_sample(p,ms) {
    if !p || ms<0 || ms>1000000000000 {return 0;}
    if load64(p+24)!=ms || load64(p+104) {store64(p+24,ms);store64(p+96,1);}
    return human_sync(p);
}
fn human_step(p,dt) {
    if !p || dt<0 || dt>60000 {return 0;}
    return human_sample(p,load64(p+24)+dt);
}
fn hu_attach(p,e,rig_only) {
    if !p || !e || load64(p) {return 0;}
    store64(p,e);store64(p+120,rig_only);
    if !hu_rig(p) || !human_place(p,load64(p+40),load64(p+48),load64(p+56),load64(p+64)) || !human_sync(p) {
        human_detach(p);return 0;
    }
    return human_root(p);
}
fn human_attach(p,e) {return hu_attach(p,e,0);}
fn human_attach_rig(p,e) {return hu_attach(p,e,1);}
