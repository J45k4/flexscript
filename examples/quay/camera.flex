// A presentation-only camera. Never load another seat into the simulation
// to watch it: that would also replace the player's aim and ammunition.
import "network.flex";
import "weapons.flex";

global q_fall_ms=0;
global q_fall_round= -1;
global q_view_slot= -1;
global q_view_x=0;
global q_view_y=0;
global q_view_z=0;
global q_view_yaw=0;
global q_view_pitch=0;

fn q_dead() {
    if q_duel {return qn_phase==4 && qn_respawn(qn_me)!=0;}
    return q_mode==3 && !q_hp;
}
fn q_camera_reset() {
    q_fall_ms=0;q_fall_round= -1;q_view_slot= -1;q_watch= -1;return 1;
}
fn q_can_watch(i) {
    return qn_present(i) && i!=qn_me && qn_team(i)==qn_team(qn_me) &&
           !qn_respawn(i) && load64(qn_slot(i)+80)>0;
}
fn q_watch_next() {
    if !q_duel || !qn_game || !qn_teams() || !q_dead() || q_fall_ms<1000 {return 0;}
    let i=q_watch;let n=0;
    while n<6 {
        i=(i+1)%6;
        if q_can_watch(i) {q_watch=i;return 1;}
        n=n+1;
    }
    q_watch= -1;return 0;
}
fn q_camera_tick(dt) {
    if !q_dead() {return q_camera_reset();}
    if q_fall_round!=qn_generation {q_camera_reset();q_fall_round=qn_generation;}
    if q_mode!=2 || !qn_offline {q_fall_ms=en_min(1000,q_fall_ms+dt);}
    if q_fall_ms>=1000 && !q_can_watch(q_watch) {q_watch_next();}
    return 1;
}

// Do not interpolate a switch across the map, or take the camera through
// cover on a sharp turn. Blend small sample steps and the short arc in yaw.
fn q_follow_view(p,dt) {
    let x=load64(p+40);let y=load64(p+48);let z=load64(p+56);
    let yaw=load64(p+64);let pitch=load64(p+72);
    if q_view_slot==q_watch && q_dist(x-q_view_x,z-q_view_z)<650 {
        let remain=1000-en_min(1000,dt*36);
        let turn=(yaw-q_view_yaw)%360000;
        if turn>180000 {turn=turn-360000;}if turn< -180000 {turn=turn+360000;}
        yaw=yaw-turn*remain/1000;pitch=pitch-(pitch-q_view_pitch)*remain/1000;
        let sx=x-(x-q_view_x)*remain/1000;let sz=z-(z-q_view_z)*remain/1000;
        if q_clear(sx,sz,320) {x=sx;z=sz;}
        y=y-(y-q_view_y)*remain/1000;
    }
    q_view_slot=q_watch;
    q_view_x=x;q_view_y=y;q_view_z=z;q_view_yaw=yaw;q_view_pitch=pitch;
    return 1;
}

fn q_camera_view(e,eye,dt) {
    let aim=q_aim;let gun=q_weapon;let kick=q_kick;let reload=q_load;
    let bob=q_bob;let flash=q_flash;
    if q_watch>=0 {
        let p=qn_slot(q_watch);
        if q_mode==2 && qn_offline {dt=0;}
        q_follow_view(p,dt);
        gun=load64(p+88);aim=load64(p+96);reload=load64(p+104);
        flash=load64(p+120);kick=load64(p+128);bob=load64(p+200);
    }else {
        q_view_slot= -1;
        q_view_x=q_px;q_view_y=q_py;q_view_z=q_pz;q_view_yaw=q_yaw;q_view_pitch=q_pitch;
        if q_dead() {
            // Sink in place so a player against a wall cannot see through it.
            // One short settling bounce leaves the lens 190 mm above the floor.
            let t=en_min(1000,q_fall_ms*1000/580);
            let f=t*t*(3000-2*t)/1000000;
            q_view_y=q_py+(190-q_py)*f/1000;
            if q_fall_ms>580 && q_fall_ms<760 {
                q_view_y=q_view_y+36*fixed3_sin((q_fall_ms-580)*1000)/1000000;
            }
            q_view_yaw=q_yaw+f*7;q_view_pitch=q_pitch-(q_pitch+11500)*f/1000;
            aim=aim*(1000-f)/1000;
        }
    }
    let dx=fixed3_sin(q_view_yaw)*fixed3_cos(q_view_pitch)/1000000;
    let dz= -fixed3_cos(q_view_yaw)*fixed3_cos(q_view_pitch)/1000000;
    let dy=fixed3_sin(q_view_pitch);
    if !engine_camera(e,q_view_x,q_view_y,q_view_z,q_view_x+dx,q_view_y+dy,q_view_z+dz,
                      1750000+aim*540,20,110000) {return 0;}
    let visible=q_watch>=0 || !q_dead();
    if !quay_weapon_visible(e,visible) {return 0;}
    if !visible {return 1;}
    engine_position(e,eye,q_view_x,q_view_y,q_view_z);
    engine_rotation(e,eye,q_view_pitch,-q_view_yaw,0);
    return quay_weapon_pose(e,gun,kick,reload*1000/(2050-250*gun),bob,aim,flash>0);
}
