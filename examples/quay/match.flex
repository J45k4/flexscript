import "arena.flex";
import "sound.flex";
import "traces.flex";

// 0 briefing, 1 live round, 2 pause, 3 result.
global q_mode=0;
global q_wins=0;
global q_losses=0;
global q_won=0;
global q_alive=5;
global q_hp=100;
global q_time=0;
global q_weapon=0;
global q_ammo=0;
global q_trigger=0;
global q_tap=0;
global q_aiming=0;
global q_aim=0;
global q_load=0;
global q_delay=0;
global q_flash=0;
global q_kick=0;
global q_recovery=0;
global q_bloom=0;
global q_hurt=0;
global q_marker=0;
global q_frag=0;
global q_headshot=0;
global q_crouch=0;
global q_jump=0;
global q_bob=0;
global q_move=0;
global q_spark=0;
global q_sx=0;
global q_sy=0;
global q_sz=0;
global q_attacker=0;
global q_shots=0;
global q_hits=0;
// In a network match the host supplies five other player records in
// q_foes. It owns damage, scoring and respawn timers for all six slots.
global q_duel=0;
global q_victim=0;

fn q_mag() {return q_ammo+q_weapon*16;}
fn q_round() {
    qt_reset();
    if q_wins==3 || q_losses==3 {q_wins=0;q_losses=0;}
    q_hp=100;q_alive=5;q_time=0;q_trigger=0;q_tap=0;q_aiming=0;q_aim=0;
    q_load=0;q_delay=0;q_flash=0;q_kick=0;q_recovery=0;q_bloom=0;q_hurt=0;q_marker=0;
    q_frag=0;q_headshot=0;q_crouch=0;q_jump=0;q_bob=0;q_move=0;q_spark=0;
    q_shots=0;q_hits=0;
    q_px=0;q_py=1620;q_pz=17500;q_yaw=0;q_pitch= -2400;
    if q_small_map {q_alive=1;q_pz=9000;}
    store64(q_ammo,30);store64(q_ammo+8,90);store64(q_ammo+16,30);store64(q_ammo+24,90);
    q_guards();q_mode=1;return 1;
}
fn q_end(won) {
    q_won=won;q_mode=3;q_trigger=0;q_tap=0;q_aiming=0;
    if won {q_wins=q_wins+1;}else {q_losses=q_losses+1;}
    return 1;
}
fn q_reload() {
    let a=q_mag();
    if q_mode!=1 || q_load || load64(a)>=30 || !load64(a+8) {return 0;}
    q_load=1;q_aiming=0;qs_play(3,0);return 1;
}
fn q_select(weapon) {
    if weapon==q_weapon {return 0;}
    q_weapon=weapon;q_load=0;q_delay=265;q_flash=0;q_kick=0;q_bloom=0;q_aim=0;
    qs_play(3,0);return 1;
}
fn q_look(dx,dy) {
    let sensitivity=105-43*q_aim/1000;
    q_yaw=(q_yaw+dx*sensitivity)%360000;
    q_pitch=render__limit(q_pitch-dy*sensitivity,-83000,83000);return 1;
}
fn q_walk(dt,side,forward,low) {
    q_crouch=render__limit(q_crouch+(2*low-1)*dt*6,0,1000);
    q_move=side!=0 || forward!=0;
    let speed=5000-q_crouch*2-q_aim*3/2;
    if side && forward {speed=speed*707/1000;}
    let c=fixed3_cos(q_yaw);let s=fixed3_sin(q_yaw);
    let dx=(c*side+s*forward)*dt*speed/1000000000;
    let dz=(s*side-c*forward)*dt*speed/1000000000;
    if dx && q_free(q_px+dx,q_pz,0) {q_px=q_px+dx;}
    if dz && q_free(q_px,q_pz+dz,0) {q_pz=q_pz+dz;}
    if q_move {
        let phase=q_bob;q_bob=(q_bob+dt*(620-low*280))%360000;
        if !q_jump && phase/180000!=q_bob/180000 {qs_play(4,0);}
    }else {q_bob=0;}
    q_py=1620-q_crouch*55/100+fixed3_sin(2*q_bob)*16/1000000;
    if q_jump {
        q_jump=q_jump+dt;
        if q_jump>=670 {q_jump=0;}else {q_py=q_py+q_jump*(670-q_jump)/205;}
    }
    return 1;
}
fn q_shoot() {
    if q_delay || q_load || q_mode!=1 {return 0;}
    let a=q_mag();if !load64(a) {q_reload();return 0;}
    store64(a,load64(a)-1);q_shots=q_shots+1;
    q_delay=107-21*q_weapon;q_flash=48;q_kick=1000;qs_play(q_weapon,0);
    let spread=(q_bloom+q_move*660+(q_jump!=0)*1250)*(1000-q_aim/2-q_crouch/5)/1000;
    let yaw=q_yaw+q_rand(spread*2+1)-spread;
    let pitch=q_pitch+q_rand(spread*2+1)-spread;
    let dx=fixed3_sin(yaw)*fixed3_cos(pitch)/1000000;
    let dy=fixed3_sin(pitch);let dz= -fixed3_cos(yaw)*fixed3_cos(pitch)/1000000;
    let limit=65000;if dy<0 {limit=en_min(limit,q_py*1000000/(-dy));}
    let best=q_cover(q_px,q_py,q_pz,dx,dy,dz,limit);let target=0;let head=0;
    let i=0;
    while i<5 {
        let b=q_foes+i*96;
        if load64(b+16)>0 {
            let x=load64(b);let z=load64(b+8);
            let top=1510;let feet=50;
            if q_duel {top=load64(b+64)-110;feet=feet+load64(b+72);}
            let d=q_box(q_px,q_py,q_pz,dx,dy,dz,x-320,x+320,feet,top,z-255,z+255,best);
            if d<best {best=d;target=b;head=0;}
            d=q_box(q_px,q_py,q_pz,dx,dy,dz,x-186,x+186,top,top+340,z-180,z+180,best);
            if d<best {best=d;target=b;head=1;}
        }
        i=i+1;
    }
    qt_shot(qt_shooter,q_px,q_py,q_pz,dx,dy,dz,best);
    if target {
        q_victim=target;
        q_hits=q_hits+1;q_marker=135;
        let hp=load64(target+16)-38+q_weapon*10;if head {hp=0;}
        store64(target+16,en_max(0,hp));store64(target+40,1000);
        if hp<=0 {
            q_alive=q_alive-1;q_headshot=head;q_frag=950;store64(target+56,1);
            store64(target+48,0);qs_play(5,0);
        }
    }else if best<65000 {
        q_spark=110;let t=best-38;
        q_sx=q_px+dx*t/1000000;q_sy=q_py+dy*t/1000000;q_sz=q_pz+dz*t/1000000;
    }
    q_bloom=en_min(2150-700*q_weapon,q_bloom+480-125*q_weapon);
    let rise=en_min(83000-q_pitch,(720-245*q_weapon)*(1400-q_aim/2-q_crouch/4)/1000);
    q_recovery=en_min(3500,q_recovery+rise);q_pitch=q_pitch+rise;
    q_yaw=q_yaw+q_rand(401)-200;
    if !q_duel && !q_alive {q_end(1);}
    return 1;
}
fn q_bot_tick(b,i,dt) {
    let skill=q_difficulty-1;let hard=q_difficulty==2;
    let x=load64(b);let z=load64(b+8);let dx=q_px-x;let dz=q_pz-z;
    let d=en_max(1,q_dist(dx,dz));let ux=dx*1000000/d;let uz=dz*1000000/d;
    let visible=q_cover(x,1520,z,ux,(q_py-1520)*1000000/d,uz,d)>=d;
    let nx=0;let nz=0;let clock=load64(b+72)-dt;
    if visible {
        store64(b+24,fixed3_atan2_mdeg(-dx,-dz));
        store64(b+64,load64(b+64)+dt);
        let acquire=540-skill*220;if hard {acquire=180;}
        if clock<=0 && load64(b+64)>acquire {
            store64(b+48,85);
            let pan=(ux*fixed3_cos(q_yaw)+uz*fixed3_sin(q_yaw))/(-12500);
            qs_play(2,pan);
            let burst=load64(b+88);
            let chance=0;let damage=8;
            if hard {
                // Accurate first shot, then growing spread. A lone opponent in
                // the hall can deliver a stronger burst than a full patrol.
                chance=render__limit(88-d/750-q_move*10-q_crouch/125-4*burst,25,83);
                damage=10+5*q_small_map;
            }else {
                chance=render__limit(61+skill*16-d/500-q_move*11-q_crouch/110,12+skill*6,65+skill*15);
            }
            let hit=q_rand(100)<chance;qt_guard(i,x,z,hit);
            if hit {
                q_hp=en_max(0,q_hp-damage-q_rand(6));q_hurt=380;q_attacker=pan;
                if !q_hp {q_end(0);}
            }
            burst=(burst+1)%(3+hard);store64(b+88,burst);
            if hard {
                clock=96+q_rand(30);if !burst {clock=630+q_rand(270);}
            }else {
                clock=185+q_rand(65)-skill*40;if !burst {clock=1180+q_rand(550)-skill*365;}
            }
        }
        let dir=load64(b+80);
        let interval=2450;if hard {interval=890+(i%3)*140;}
        if ((q_time+i*310)%interval)<dt {dir= -dir;store64(b+80,dir);}
        nx= -uz*dir;nz=ux*dir;
        if hard && d>12500 {nx=nx*4/5+ux*3/5;nz=nz*4/5+uz*3/5;}
        else if d>14500 {nx=nx/2+ux;nz=nz/2+uz;}
        if d<3000 {nx=nx/2-ux;nz=nz/2-uz;}
    }else {
        store64(b+64,0);store64(b+88,0);clock=en_max(clock,430-hard*220);
        let cell=q_next(x,z);nx=q_cx(cell)-x;nz=q_cz(cell)-z;
        let len=en_max(1,q_dist(nx,nz));nx=nx*1000000/len;nz=nz*1000000/len;
        store64(b+24,fixed3_atan2_mdeg(-nx,-nz));
    }
    store64(b+72,clock);
    let speed=2350+skill*440;if visible {speed=1060+skill*320;}
    if hard {speed=3960;if visible {speed=2250;}}
    let tx=x+nx*speed*dt/1000000000;let tz=z+nz*speed*dt/1000000000;
    if q_free(tx,z,b) {x=tx;}else if visible {store64(b+80,-load64(b+80));}
    if q_free(x,tz,b) {z=tz;}
    // Break queues behind another guard at a narrow exit. Neighbours
    // try opposite sides first and swap direction if still blocked.
    if !visible && render__abs(x-load64(b))+render__abs(z-load64(b+8))<dt {
        let step=dt*2*(1-2*((q_time/1100+i)%2));
        if render__abs(nx)>render__abs(nz) {
            if q_free(x,z+step,b) {z=z+step;}else if q_free(x,z-step,b) {z=z-step;}
        }else {
            if q_free(x+step,z,b) {x=x+step;}else if q_free(x-step,z,b) {x=x-step;}
        }
    }
    if x!=load64(b) || z!=load64(b+8) {store64(b+32,(load64(b+32)+dt*speed/4)%360000);}
    store64(b,x);store64(b+8,z);return 1;
}
fn q_effect_tick(dt) {
    q_flash=en_max(0,q_flash-dt);q_kick=en_max(0,q_kick-dt*7);
    q_bloom=en_max(0,q_bloom-dt*2);q_hurt=en_max(0,q_hurt-dt);
    q_marker=en_max(0,q_marker-dt);q_frag=en_max(0,q_frag-dt);
    return 1;
}
fn q_player_tick(dt,side,forward,low) {
    q_victim=0;q_effect_tick(dt);q_spark=en_max(0,q_spark-dt);
    if q_mode==1 {
        q_delay=en_max(0,q_delay-dt);
        // A short burst settles back onto the target. Sustained fire
        // still needs vertical compensation from the player.
        if q_recovery && !q_delay {
            let drop=en_min(q_recovery,dt*7);q_recovery=q_recovery-drop;
            q_pitch=en_max(-83000,q_pitch-drop);
        }
        if q_load {
            q_load=q_load+dt;
            if q_load>=2050-250*q_weapon {
                let a=q_mag();let n=en_min(load64(a+8),30-load64(a));
                store64(a,load64(a)+n);store64(a+8,load64(a+8)-n);
                q_load=0;qs_play(3,0);
            }
        }
        q_aim=render__limit(q_aim+(2*(q_aiming && !q_load)-1)*dt*7,0,1000);
        q_walk(dt,side,forward,low);
        if q_trigger || q_tap {q_shoot();q_tap=0;}
    }
    return 1;
}
fn q_tick(dt,side,forward,low) {
    qt_tick(dt);
    q_player_tick(dt,side,forward,low);
    if q_mode==1 {
        q_time=q_time+dt;q_routes();
        if q_time>=100000 {q_end(0);}
    }
    let i=0;
    while i<5 {
        let b=q_foes+i*96;
        store64(b+40,en_max(0,load64(b+40)-dt*7));store64(b+48,en_max(0,load64(b+48)-dt));
        if load64(b+56) {store64(b+56,en_min(1000,load64(b+56)+dt*3));}
        else if q_mode==1 && load64(b+16)>0 {q_bot_tick(b,i,dt);}
        i=i+1;
    }
    return 1;
}
