// Host-side gameplay under the same maximum timestep as the live game.
// No sockets, window, GPU or audio device required.
import "../../examples/quay/versus.flex";
import "../../examples/quay/yard.flex";
import "../../examples/quay/aim.flex";

fn vs_advance(ms) {
    while ms>0 {
        let dt=en_min(16,ms);qn_sim(dt);ms=ms-dt;
    }
    return 1;
}
fn vs_match(mode) {
    gui__zero(qn_people,3072);
    qn_phase=3;qn_host=1;qn_me=0;qn_game=mode;
    qn_add(0,"A");
    h_assert(!qn_begin(),"cannot start alone");
    qn_add(1,"B");
    h_assert(!qn_team(0) && qn_team(1),"opposing teams");
    h_assert(qn_begin() && qn_phase==4 && qn_countdown==3000,"round starts with countdown");
    vs_advance(3000);
    h_assert(!qn_countdown && !q_time && !qn_between,"clock starts after countdown");
    return 1;
}
fn vs_place(i,x,z) {
    h_assert(q_clear(x,z,350),"test position must be walkable");
    en_vec(qn_slot(i)+40,x,1620,z);return 1;
}
fn vs_hold(i,buttons,ms) {
    store64(qn_slot(i)+288,buttons);vs_advance(ms);store64(qn_slot(i)+288,0);return 1;
}
fn vs_shot() {
    // Both maps have a clear central lane along -Z.
    vs_place(0,0,3500);vs_place(1,0,-3500);
    store64(qn_slot(0)+64,0);store64(qn_slot(0)+72,0);
    vs_hold(0,32,16);return 1;
}
fn vs_deathmatch() {
    vs_match(0);h_assert(qn_capacity()==6,"deathmatch capacity");
    vs_shot();
    h_assert(qn_score(0)==1 && qn_deaths(1)==1 && qn_respawn(1)>0,"host scores one elimination");
    vs_advance(qn_respawn(1)-1);h_assert(qn_respawn(1)==1,"respawn delay");
    vs_advance(1);h_assert(!qn_respawn(1) && load64(qn_slot(1)+80)==100,"respawn at full health");
    store64(qn_slot(0)+8,9);vs_shot();
    h_assert(qn_between && qn_respawn(1),"show the final fall before the scoreboard");
    vs_advance(qn_between);
    h_assert(qn_phase==5 && qn_winner==0 && qn_score(0)==10,"first to ten");
    vs_match(0);q_time=299999;vs_advance(1);
    h_assert(qn_phase==5 && qn_winner== -1,"equal scores at time limit");
    vs_match(0);store64(qn_slot(1)+8,3);q_time=299999;vs_advance(1);
    h_assert(qn_phase==5 && qn_winner==1,"highest score at time limit");
    return 1;
}
fn vs_plant(k) {
    vs_place(0,qn_site_x(k),qn_site_z(k));
    h_assert(qn_use(0)==k && !qn_use(1),"attackers can use either site");
    vs_hold(0,128,1400);vs_advance(16);
    h_assert(!qn_progress,"releasing use cancels progress");
    vs_hold(0,128,2499);h_assert(!qn_planted,"incomplete interaction");
    vs_hold(0,128,1);
    h_assert(qn_planted && qn_bomb_site==k && qn_fuse>34000 && !qn_use(0),"active site and timer");
    return 1;
}
fn vs_sites() {
    vs_match(1);
    h_assert(!qn_use(0) && !qn_use(1),"no action outside a site");
    vs_place(0,qn_site_x(1)+2101,qn_site_z(1));
    h_assert(!qn_use(0),"outside painted rim");
    vs_place(0,qn_site_x(1)+2100,qn_site_z(1));
    h_assert(qn_use(0)==1,"on painted rim");
    vs_plant(1);
    vs_place(1,qn_site_x(2),qn_site_z(2));
    h_assert(!qn_use(1),"inactive site");
    vs_place(1,qn_site_x(1)+1100,qn_site_z(1));
    h_assert(qn_use(1)==3,"defender at the active site");
    vs_hold(1,128,3999);h_assert(!qn_between,"defender must hold use");
    vs_hold(1,128,1);
    h_assert(qn_between && qn_blue==1 && qn_roundwin==1,"defender completed action");
    vs_advance(qn_between);
    h_assert(!qn_planted && !qn_fuse && qn_countdown && qn_blue==1,"new round clears site");
    vs_advance(qn_countdown);vs_plant(2);
    q_time=99999;vs_advance(1);
    h_assert(!qn_between && qn_planted,"active site extends round past clock");
    vs_advance(qn_fuse-1);h_assert(!qn_between && qn_fuse==1,"live final millisecond");
    vs_advance(1);h_assert(qn_between && qn_red==1 && !qn_roundwin,"site timer wins for attackers");
    vs_match(1);q_time=99999;vs_advance(1);
    h_assert(qn_blue==1 && qn_between,"no active site at timeout");
    vs_match(1);qn_add(2,"C");qn_spawn(2);
    vs_place(2,0,0);vs_shot();
    h_assert(load64(qn_slot(2)+80)==100 && !qn_score(0) &&
             !load64(qn_slot(0)+232),"teammates do not take damage or grant points");
    return 1;
}
fn vs_escort(i) {
    let x=qn_home_x(i);let z=qn_home_z(i);
    vs_place(1,x,z);
    h_assert(qn_use(1)==4+i,"escort prompt");
    vs_hold(1,128,449);
    h_assert(qn_use(1)==4+i,"brief tap does not start escort");
    vs_hold(1,128,1);h_assert(!qn_use(1),"courier assigned");
    // Put the escort on the other side of cover. The courier must navigate
    // around it with the real walkable grid and collision checks.
    let dx=qn_site_x(0)-x;let dz=qn_site_z(0)-z;let dist=q_dist(dx,dz);
    h_assert(q_cover(x,600,z,dx*1000000/dist,0,dz*1000000/dist,dist)<dist,"indirect route");
    vs_place(1,qn_site_x(0),qn_site_z(0));
    let elapsed=0;
    while !qn_saved(i) && elapsed<14000 {
        vs_advance(16);elapsed=elapsed+16;
        h_assert(q_clear(qn_hx(i),qn_hz(i),260),"courier clear of walls");
        h_assert(q_dist(qn_hx(i)-x,qn_hz(i)-z)<=81,"courier movement bound");
        x=qn_hx(i);z=qn_hz(i);
    }
    h_assert(qn_saved(i) && qn_rescued==i+1 && qn_site_d(x,z,0)<=2300,"return courier to north doors");
    return 1;
}
fn vs_rescue() {
    vs_match(2);vs_place(0,qn_home_x(0),qn_home_z(0));
    h_assert(!qn_use(0),"only blue may escort");
    vs_place(0,0,17500);
    vs_escort(0);h_assert(!qn_between,"second courier still waiting");
    vs_escort(1);h_assert(qn_between && qn_blue==1 && qn_roundwin==1,"both couriers returned");
    vs_advance(qn_between);
    h_assert(!qn_rescued && !qn_saved(0) && !qn_saved(1),"new round resets couriers");
    vs_advance(qn_countdown);q_time=99999;vs_advance(1);
    h_assert(qn_between && qn_red==1 && !qn_roundwin,"rescue timeout");
    vs_match(2);qn_add(2,"C");qn_add(3,"D");qn_spawn(2);qn_spawn(3);
    vs_place(1,qn_home_x(0),qn_home_z(0));vs_hold(1,128,450);
    store64(qn_slot(1),0);vs_advance(16);
    vs_place(3,qn_home_x(0),qn_home_z(0));
    h_assert(qn_use(3)==4 && !qn_saved(0),"courier can be reassigned after disconnect");
    return 1;
}
fn vs_aim() {
    vs_match(3);
    h_assert(qn_capacity()==2 && load64(qn_slot(0)+56)==9000 &&
             load64(qn_slot(1)+56)== -9000,"duel capacity and opposing spawns");
    h_assert(q_clear(8650,8000,350) && !q_clear(8651,8000,350) &&
             q_clear(0,-11150,350) && !q_clear(0,-11151,350),"duel hall bounds");
    q_time=99999;vs_advance(1);
    h_assert(qn_between && qn_roundwin== -1 && !qn_red && !qn_blue,"duel draw");
    let i=0;
    while i<3 {
        vs_advance(qn_between);vs_advance(qn_countdown);
        vs_shot();i=i+1;
        h_assert(qn_red==i && !qn_blue,"one point per duel");
        if i<3 {
            h_assert(qn_phase==4 && qn_between && load64(qn_slot(0)+120),"finishing shot");
            vs_advance(500);
            h_assert(!load64(qn_slot(0)+120) && !load64(qn_slot(0)+128) &&
                     qn_respawn(1)>0 && qn_respawn(1)<=2500,"effects settle during intermission");
        }
    }
    h_assert(qn_between && qn_respawn(1),"last duel still animates the fall");
    vs_advance(qn_between);
    h_assert(qn_phase==5 && !qn_winner && !qn_between,"three round wins end match");
    return 1;
}
fn vs_lobby() {
    vs_match(1);
    qn_add(2,"C");store64(qn_slot(1),0);
    h_assert(!qn_balance() && !qn_team(2),"do not switch a teammate during play");
    qn_phase=3;qn_weapon=1;
    h_assert(qn_begin() && !qn_team(0) && qn_team(2),"rebalance after a departure");
    h_assert(load64(qn_slot(0)+88)==1,"chosen rifle visible during countdown");
    qn_weapon=0;qn_phase=3;qn_game=3;qn_add(1,"B");
    h_assert(!qn_begin(),"no third player in the duel hall");
    return 1;
}
fn vs_full_room() {
    let mode=0;
    while mode<3 {
        qn_phase=3;qn_game=mode;gui__zero(qn_people,3072);
        let i=0;
        while i<6 {qn_add(i,"player");i=i+1;}
        h_assert(qn_begin() && qn_members(0,0)==3 && qn_members(1,0)==3,"full lobby");
        i=0;
        while i<6 {
            qn_load(qn_slot(i));qn_others(i);
            h_assert(q_free(q_px,q_pz,0),"all six spawns clear of cover and other players");
            i=i+1;
        }
        mode=mode+1;
    }
    return 1;
}
fn vs_coop(mode,side) {
    gui__zero(qn_people,3072);
    qn_game=mode;qn_phase=3;qn_host=1;qn_me=0;
    qn_add(0,"host");qn_fill_coop(side,2);
    h_assert(qn_humans()==1 && qn_count()==6 && qn_begin(),"co-op can start before friends arrive");
    let i=0;
    while i<6 {
        qn_load(qn_slot(i));qn_others(i);
        h_assert(q_free(q_px,q_pz,0) && qn_team(i)==(side^(i>=3)),"co-op side and spawn");
        i=i+1;
    }
    let p=qn_slot(1);store64(p+80,37);store64(p+8,4);store64(p+240,9);
    store64(p+288,32);store64(p+296,4);
    qn_takeover(1,0,"guest");
    h_assert(!qn_bot(1) && qn_humans()==2 && !load64(p+288) && !load64(p+296) &&
             load64(p+80)==37 && qn_score(1)==4 && load64(p+240)==9,"join inherits the seat but no inputs");
    store64(p+80,0);store64(p+24,2070);
    qn_takeover(1,1,0);qn_takeover(1,0,"next");
    h_assert(qn_respawn(1)==2070 && !load64(p+80),"leaving and rejoining cannot revive a fallen seat");
    return 1;
}
fn vs_team_dm() {
    vs_coop(0,1);qn_new_round();qn_countdown=0;
    vs_shot();
    h_assert(load64(qn_slot(1)+80)==100 && !qn_score(0) && !qn_blue,"no team DM friendly fire");
    qn_new_round();qn_countdown=0;
    vs_place(0,0,3500);vs_place(3,0,-3500);
    store64(qn_slot(0)+64,0);store64(qn_slot(0)+72,0);qn_blue=9;
    vs_hold(0,32,16);
    h_assert(qn_blue==10 && qn_score(0)==1 && qn_respawn(3) && qn_between,"team score ends match");
    vs_advance(qn_between);
    h_assert(qn_phase==5 && qn_winner==1,"winning team, not the last shooter");
    h_assert(qn_begin() && !qn_blue && !qn_red && qn_humans()==2,"rematch retains friends");
    qn_countdown=0;q_time=299999;qn_red=7;qn_blue=5;vs_advance(1);
    h_assert(qn_phase==5 && qn_winner==0,"team score wins at timeout");
    qn_coop=0;qn_botmask=0;return 1;
}
fn main() {
    let e=engine_create(160,90,4096,ENGINE_SOFTWARE);
    h_assert(e && q_alloc() && qn_init() && quay_yard(e),"yard setup");
    q_duel=1;q_ammo=alloc(32);q_grid_init();
    h_assert(q_clear(qn_site_x(0),qn_site_z(0),2300) &&
             q_clear(qn_site_x(1),qn_site_z(1),2100) &&
             q_clear(qn_site_x(2),qn_site_z(2),2100),"all zones clear");
    vs_deathmatch();vs_sites();vs_rescue();vs_lobby();vs_full_room();vs_team_dm();
    engine_close(e);q_small_map=1;q_wall_count=0;
    e=engine_create(160,90,4096,ENGINE_SOFTWARE);
    h_assert(e && quay_aim_map(e),"duel hall setup");
    q_grid_init();vs_aim();vs_coop(3,0);vs_coop(3,1);engine_close(e);
    h_print(1,"Quay versus checks passed\n");return 0;
}
