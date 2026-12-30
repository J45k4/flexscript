// Match authority. A player's first 272 bytes are integer fields carried
// in snapshots, then a 16-byte name and host-only input and timing state.
import "match.flex";
import "objectives.flex";
import "bots.flex";

global qn_phase=0;
global qn_host=0;
global qn_offline=0;
global qn_coop=0;
global qn_side=0;
global qn_level=1;
global qn_field=0;
global qn_allies=2;
global qn_opponents=3;
global qn_botmask=0;
global q_watch= -1;
global qn_me=0;
global qn_error=0;
global qn_code=0;
global qn_tab=0;
global qn_winner= -1;
global qn_game=0;
global qn_red=0;
global qn_blue=0;
global qn_roundwin= -1;
global qn_countdown=0;
global qn_between=0;
global qn_planted=0;
global qn_bomb_site=0;
global qn_fuse=0;
global qn_rescued=0;
global qn_progress=0;
global qn_generation=0;
global qn_people=0;
global qn_hostages=0;
global qn_pred=0;
global qn_weapon=0;
global qn_actions=0;

fn qn_slot(i) {return qn_people+512*i;}
fn qn_present(i) {return i>=0 && i<6 && load64(qn_slot(i));}
fn qn_name(i) {return qn_slot(i)+272;}
fn qn_score(i) {return load64(qn_slot(i)+8);}
fn qn_deaths(i) {return load64(qn_slot(i)+16);}
fn qn_respawn(i) {return load64(qn_slot(i)+24);}
fn qn_team(i) {return load64(qn_slot(i)+32);}
fn qn_teams() {return qn_game!=0 || qn_coop;}
fn qn_bot(i) {return qn_present(i) && (qn_botmask&(1<<i))!=0;}
fn qn_bot_count(team) {
    let n=0;let i=1;
    while i<6 {
        if qn_bot(i) && qn_team(i)==team {n=n+1;}
        i=i+1;
    }
    return n;
}
fn qn_settings() {
    qn_field=q_chosen_field(qn_game);
    qn_allies=render__limit(q_ally_bots,0,2);qn_opponents=render__limit(q_enemy_bots,1,3);
    return 1;
}
fn qn_humans() {
    let n=0;let i=0;
    while i<6 {
        if qn_present(i) && !qn_bot(i) {n=n+1;}
        i=i+1;
    }
    return n;
}
fn qn_color(i) {
    if qn_teams() {if qn_team(i) {return 0x41baff;}return 0xff5237;}
    if !i {return 0xff6845;}if i==1 {return 0x4abaff;}if i==2 {return 0xffca33;}
    if i==3 {return 0xb18bff;}if i==4 {return 0x54f0af;}return 0xff72c5;
}
fn qn_members(team,living) {
    let n=0;let i=0;
    while i<6 {
        if qn_present(i) && (team<0 || qn_team(i)==team) && (!living || !qn_respawn(i)) {n=n+1;}
        i=i+1;
    }
    return n;
}
fn qn_count() {return qn_members(-1,0);}
fn qn_capacity() {if qn_game==3 && !qn_coop {return 2;}return 6;}
// Fill vacancies after a disconnect, keeping the host on the red team.
// Never change sides during a live round.
fn qn_balance() {
    if qn_offline || qn_coop || !qn_game || qn_phase==4 {return 0;}
    let gap=qn_members(0,0)-qn_members(1,0);
    let i=5;
    while i>0 && (gap>1 || gap< -1) {
        if qn_present(i) && qn_team(i)==(gap<0) {
            if gap>1 {store64(qn_slot(i)+32,1);gap=gap-2;}
            else {store64(qn_slot(i)+32,0);gap=gap+2;}
        }
        i=i-1;
    }
    return 1;
}
fn qn_init() {
    if qn_people {return 1;}
    qn_people=alloc(3072);qn_pred=alloc(512);qn_hostages=alloc(64);
    return qn_people>0 && qn_pred>0 && qn_hostages>0;
}
fn qn_set_name(i,name) {
    let p=qn_slot(i);gui__zero(p+272,16);
    let k=0;
    while name && k<14 && load8(name+k) {
        let c=load8(name+k);if c<32 || c>126 {c=95;}
        store8(p+272+k,c);k=k+1;
    }
    if !k {en_copy(p+272,"Pelaaja ",8);store8(p+280,49+i);}
    return 1;
}
fn qn_add(i,name) {
    let team=qn_members(0,0)>qn_members(1,0);
    let p=qn_slot(i);gui__zero(p,512);store64(p,1);store64(p+32,team);
    return qn_set_name(i,name);
}
// The host and up to two friends always play on the same side.
fn qn_fill_coop(side,level) {
    qn_settings();
    qn_coop=1;qn_side=side;qn_level=level;qn_botmask=0;
    store64(qn_slot(0)+32,side);
    let i=1;
    while i<3+qn_opponents {
        if i<=qn_allies || i>=3 {
            qn_add(i,qb_name(i));qn_botmask=qn_botmask|(1<<i);
            let p=qn_slot(i);store64(p+32,(i/3+side)%2);store64(p+304,i%2);
        }
        i=i+1;
    }
    return 1;
}
// A seat keeps its health, magazine, score and respawn timer when a
// friend takes over from an ally, or the ally takes over on disconnect.
fn qn_takeover(i,bot,name) {
    let p=qn_slot(i);
    en_vec(p+288,0,0,load64(p+88));store64(p+336,0);store64(p+344,0);
    if bot {
        qn_botmask=qn_botmask|(1<<i);qb_reset(i,p);
        return qn_set_name(i,qb_name(i));
    }
    qn_botmask=qn_botmask&(~(1<<i));
    return qn_set_name(i,name);
}

// Positions and controls have the same meaning on every peer. The host
// loads each seat into the shared single-player movement and weapon logic.
fn qn_load(p) {
    q_px=load64(p+40);q_py=load64(p+48);q_pz=load64(p+56);q_yaw=load64(p+64);q_pitch=load64(p+72);
    q_hp=load64(p+80);q_weapon=load64(p+88);q_aim=load64(p+96);q_load=load64(p+104);
    q_delay=load64(p+112);q_flash=load64(p+120);q_kick=load64(p+128);q_recovery=load64(p+136);
    q_bloom=load64(p+144);q_hurt=load64(p+152);q_marker=load64(p+160);q_frag=load64(p+168);
    q_headshot=load64(p+176);q_crouch=load64(p+184);q_jump=load64(p+192);q_bob=load64(p+200);
    q_move=load64(p+208);q_attacker=load64(p+216);q_shots=load64(p+224);q_hits=load64(p+232);
    q_ammo=p+240;return 1;
}
fn qn_store(p) {
    en_vec(p+40,q_px,q_py,q_pz);en_vec(p+64,q_yaw,q_pitch,q_hp);
    en_vec(p+88,q_weapon,q_aim,q_load);en_vec(p+112,q_delay,q_flash,q_kick);
    en_vec(p+136,q_recovery,q_bloom,q_hurt);en_vec(p+160,q_marker,q_frag,q_headshot);
    en_vec(p+184,q_crouch,q_jump,q_bob);en_vec(p+208,q_move,q_attacker,q_shots);
    store64(p+232,q_hits);return 1;
}
fn qn_hx(i) {return load64(qn_hostages+i*24);}
fn qn_hz(i) {return load64(qn_hostages+i*24+8);}
fn qn_saved(i) {return load64(qn_hostages+i*24+16)==-2;}
fn qn_site_d(x,z,k) {return q_dist(x-qn_site_x(k),z-qn_site_z(k));}
fn qn_use(i) {
    if qn_phase!=4 || qn_countdown || qn_between || qn_respawn(i) {return 0;}
    let p=qn_slot(i);let x=load64(p+40);let z=load64(p+56);
    if qn_game==1 {
        if qn_team(i) && qn_planted && qn_site_d(x,z,qn_bomb_site)<=2100 {return 3;}
        if !qn_team(i) && !qn_planted {
            if qn_site_d(x,z,1)<=2100 {return 1;}
            if qn_site_d(x,z,2)<=2100 {return 2;}
        }
    }
    if qn_game==2 && qn_team(i) {
        let h=0;
        while h<2 {
            if load64(qn_hostages+h*24+16)==-1 && q_dist(x-qn_hx(h),z-qn_hz(h))<=1900 {return 4+h;}
            h=h+1;
        }
    }
    return 0;
}
fn qn_prompt() {
    let use=qn_use(qn_me);
    if use==1 || use==2 {return "E   ASENNA POMMI";}
    if use==3 {return "E   PURA POMMI";}
    if use>=4 {return "E   OTA MUKAAN";}
    return 0;
}
// Teams start together. For a deathmatch respawn, stay away from live
// opponents and avoid overlapping allies.
fn qn_spawn(i) {
    let p=qn_slot(i);let x=0;let z=17500;let team=qn_team(i);
    if qn_game || (qn_coop && qn_countdown) {
        let rank=0;let j=0;
        while j<i {if qn_present(j) && qn_team(j)==team {rank=rank+1;}j=j+1;}
        if qn_coop {rank=i%3;}
        if rank==1 {x= -4200;}if rank==2 {x=4200;}
        if qn_game==3 {z=9000;}else if team {z=19000;}
        // The middle lane is open end to end. In practice, start the
        // first pair behind cover so neither has a free opening shot.
        if (qn_offline || qn_coop) && !rank && qn_game!=3 {
            x=6900;
            if qn_generation%2 {x= -5800;if team {x= -2950;}}
        }
        if team {z= -z;}
    }else {
        let best= -1;let k=0;
        while k<8 {
            let tx=0;let tz=17500;
            if k==1 {tz= -18200;}
            if k==2 {tx= -12600;tz=16000;}
            if k==3 {tx=13000;tz=15800;}
            if k==4 {tx= -9500;tz= -3000;}
            if k==5 {tx=11800;tz=6200;}
            if k==6 {tx= -14200;tz= -18100;}
            if k==7 {tx=14500;tz= -16500;}
            let d=60000;let j=0;
            while j<6 {
                let b=qn_slot(j);
                if j!=i && qn_present(j) && load64(b+80)>0 {
                    let range=q_dist(tx-load64(b+40),tz-load64(b+56));
                    if !qn_coop || qn_team(j)!=team || range<1000 {d=en_min(d,range);}
                }
                j=j+1;
            }
            if d>best && q_clear(tx,tz,370) {best=d;x=tx;z=tz;}
            k=k+1;
        }
    }
    let gun=load64(p+304);if i==qn_me {gun=qn_weapon;store64(p+304,gun);}
    gui__zero(p+40,232);store64(p+24,0);store64(p+296,0);store64(p+336,0);store64(p+344,0);
    en_vec(p+40,x,1620,z);store64(p+64,fixed3_atan2_mdeg(-x,z));
    store64(p+72,-2400);store64(p+80,100);store64(p+88,gun);
    store64(p+240,30);store64(p+248,90);store64(p+256,30);store64(p+264,90);
    if qn_bot(i) {qb_reset(i,p);}
    return 1;
}
fn qn_new_round() {
    qt_reset();
    qn_phase=4;qn_generation=qn_generation+1;qn_countdown=3000;qn_between=0;qn_roundwin= -1;
    qn_bomb_site=0;qn_planted=0;qn_fuse=0;qn_rescued=0;qn_progress=0;q_time=0;
    let i=0;
    while i<2 {en_vec(qn_hostages+24*i,qn_home_x(i),qn_home_z(i),-1);i=i+1;}
    i=0;while i<6 {store64(qn_slot(i)+80,0);i=i+1;}
    i=0;while i<6 {if qn_present(i) {qn_spawn(i);}i=i+1;}
    return 1;
}
fn qn_begin() {
    if !qn_host || (qn_phase!=3 && qn_phase!=5) {return 0;}
    if qn_count()<2 {qn_error="Odotetaan toista pelaajaa.";return 0;}
    if qn_count()>qn_capacity() {qn_error="Liikaa pelaajia tähän pelimuotoon.";return 0;}
    qn_balance();
    qn_red=0;qn_blue=0;qn_winner= -1;qn_error=0;
    let i=0;while i<6 {let p=qn_slot(i);store64(p+8,0);store64(p+16,0);i=i+1;}
    return qn_new_round();
}
fn qn_finish(team) {
    if qn_between || qn_phase!=4 {return 0;}
    qn_roundwin=team;qn_between=3750;
    if team==0 {qn_red=qn_red+1;}else if team==1 {qn_blue=qn_blue+1;}
    if qn_red>=3 || qn_blue>=3 {qn_winner=team;qn_between=960;}
    return 1;
}
fn qn_objective(i,dt) {
    let p=qn_slot(i);let use=0;
    if load64(p+288)&128 {use=qn_use(i);}
    if use!=load64(p+344) {store64(p+336,0);store64(p+344,use);}
    if !use {return 0;}
    let elapsed=load64(p+336)+dt;store64(p+336,elapsed);
    let duration=2500;if use==3 {duration=4000;}else if use>=4 {duration=450;}
    if i==qn_me {qn_progress=en_min(1000,elapsed*1000/duration);}
    if elapsed>=duration {
        if use<=2 {qn_bomb_site=use;qn_fuse=35000;qn_planted=1;}
        else if use==3 {qn_finish(1);}
        else {store64(qn_hostages+(use-4)*24+16,i);}
        store64(p+336,0);
    }
    return 1;
}
// Follow the same walkable grid as the guards, including around crates.
fn qn_follow(dt) {
    let h=0;
    while h<2 {
        let a=qn_hostages+h*24;let id=load64(a+16);
        if id>=0 {
            if !qn_present(id) || qn_respawn(id) {store64(a+16,-1);}
            else {
                let p=qn_slot(id);let x=load64(a);let z=load64(a+8);
                q_px=load64(p+40);q_pz=load64(p+56);
                if q_dist(q_px-x,q_pz-z)>950+h*350 {
                    let dx=q_px-x;let dz=q_pz-z;let d=q_dist(dx,dz);
                    if q_cover(x,600,z,dx*1000000/d,0,dz*1000000/d,d)<d {
                        q_routes();let next=q_next(x,z);dx=q_cx(next)-x;dz=q_cz(next)-z;
                    }
                    let speed=dt*5;let len=en_max(1,q_dist(dx,dz));
                    let tx=x+speed*dx/len;let tz=z+speed*dz/len;
                    if q_clear(tx,z,260) {x=tx;}if q_clear(x,tz,260) {z=tz;}
                    store64(a,x);store64(a+8,z);
                }
                if qn_site_d(x,z,0)<=2300 {store64(a+16,-2);qn_rescued=qn_rescued+1;}
            }
        }
        h=h+1;
    }
    if qn_rescued>=2 {qn_finish(1);}return 1;
}

// Map slot numbers to five local figures without rendering oneself.
fn qn_other(me,k) {return k+(k>=me);}
fn qn_others(me) {
    let k=0;
    while k<5 {
        let i=qn_other(me,k);let p=qn_slot(i);let b=q_foes+k*96;
        if !qn_present(i) {store64(b+16,0);store64(b+48,0);store64(b+40,0);}
        else {
            en_vec(b,load64(p+40),load64(p+56),load64(p+80));
            en_vec(b+24,-load64(p+64),load64(p+200),load64(p+152));
            store64(b+48,load64(p+120));store64(b+64,load64(p+48));
            let t=load64(p+192);store64(b+72,t*(670-t)/205);store64(b+80,i);
        }
        k=k+1;
    }
    return 1;
}
fn qn_damage(p,i) {
    let j=load64(q_victim+80);let other=qn_slot(j);
    if qn_teams() && qn_team(j)==qn_team(i) {return 0;}
    let health=load64(q_victim+16);
    store64(other+80,health);store64(other+152,380);
    let dx=q_px-load64(other+40);let dz=q_pz-load64(other+56);
    let a=load64(other+64);
    store64(other+216,(dx*fixed3_cos(a)+dz*fixed3_sin(a))/en_max(1,q_dist(dx,dz))/12500);
    if !health {
        store64(other+16,qn_deaths(j)+1);store64(other+24,3000);store64(other+120,0);
        store64(other+296,0);store64(other+336,0);
        store64(p+8,qn_score(i)+1);
        if !qn_game && qn_coop {
            if qn_team(i) {qn_blue=qn_blue+1;}else {qn_red=qn_red+1;}
            if qn_red>=10 || qn_blue>=10 {qn_winner=qn_team(i);qn_between=960;}
        }else if !qn_game && qn_score(i)>=10 {qn_winner=i;qn_between=960;}
    }
    return 1;
}
// Controls are a held mask (movement, crouch, trigger, sights, use)
// plus latched edges (jump, reload, click). Clients never submit hits.
fn qn_step_player(i,p,dt,authority) {
    let buttons=load64(p+288);let edges=load64(p+296);store64(p+296,0);
    if load64(p+24) {
        if i==qn_me {q_spark=0;}
        if authority {
            let left=load64(p+24)-dt;
            if left<=0 && !qn_game {qn_spawn(i);}
            else {
                store64(p+24,en_max(1,left));
                qn_load(p);q_effect_tick(dt);qn_store(p);
            }
        }
        return 0;
    }
    let old_mode=q_mode;let mute=qs_muted;let old_spark=q_spark;
    let sx=q_sx;let sy=q_sy;let sz=q_sz;
    if i!=qn_me {qs_muted=1;}
    q_mode=1;qn_load(p);qn_others(i);
    q_trigger=(buttons&32)!=0;q_aiming=(buttons&64)!=0;q_tap=(edges&4)!=0;
    let low=(buttons&16)!=0;
    if (edges&1) && !q_jump && !low {q_jump=1;}
    if load64(p+304)!=q_weapon {q_select(load64(p+304));}
    if edges&2 {q_reload();}
    qt_shooter=i;
    q_player_tick(dt,((buttons>>1)&1)-(buttons&1),((buttons>>3)&1)-((buttons>>2)&1),low);
    qt_shooter=0;
    if q_victim && qn_teams() && qn_team(load64(q_victim+80))==qn_team(i) {
        q_hits=load64(p+232);q_marker=0;q_frag=0;q_headshot=0;
    }else if authority && q_victim {qn_damage(p,i);}
    qn_store(p);qs_muted=mute;q_mode=old_mode;
    if i!=qn_me {q_spark=old_spark;q_sx=sx;q_sy=sy;q_sz=sz;}
    return 1;
}
fn qn_sim(dt) {
    if qn_phase!=4 {return 0;}
    qt_tick(dt);
    let i=0;
    if qn_between {
        // Keep the finishing shot and fall moving without accepting input.
        q_spark=en_max(0,q_spark-dt);
        while i<6 {
            if qn_present(i) {
                let p=qn_slot(i);
                qn_load(p);q_effect_tick(dt);qn_store(p);
                if qn_respawn(i) {store64(p+24,en_max(1,qn_respawn(i)-dt));}
            }
            i=i+1;
        }
        qn_between=en_max(0,qn_between-dt);
        if !qn_between {
            if qn_winner>=0 {qn_phase=5;}else {qn_new_round();}
        }
        return 1;
    }
    qn_progress=0;
    if qn_countdown {qn_countdown=en_max(0,qn_countdown-dt);return 1;}
    q_time=q_time+dt;
    while i<6 && !qn_between {
        if qn_present(i) {
            if qn_bot(i) && !qn_respawn(i) {qb_control(i,qn_slot(i));}
            qn_step_player(i,qn_slot(i),dt,1);
        }
        i=i+1;
    }
    if !qn_game {
        if q_time>=300000 && !qn_between {
            if qn_coop {
                qn_winner= -1;if qn_blue!=qn_red {qn_winner=qn_blue>qn_red;}
                qn_phase=5;return 1;
            }
            i=0;let best= -1;qn_winner= -1;
            while i<6 {
                if qn_present(i) && qn_score(i)>=best {
                    if qn_score(i)==best {qn_winner= -1;}else {best=qn_score(i);qn_winner=i;}
                }
                i=i+1;
            }
            qn_phase=5;
        }
        return 1;
    }
    i=0;
    while i<6 && !qn_between {
        if qn_present(i) {qn_objective(i,dt);}
        i=i+1;
    }
    if qn_game==2 {qn_follow(dt);}
    if !qn_members(1,1) {qn_finish(0);}
    else if qn_planted {
        qn_fuse=en_max(0,qn_fuse-dt);if !qn_fuse {qn_finish(0);}
    }else if !qn_members(0,1) {qn_finish(1);}
    else if q_time>=100000 {
        if qn_game==3 {qn_finish(-1);}else {qn_finish(qn_game==1);}
    }
    return 1;
}
