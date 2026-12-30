// Exercise the real practice matches without a window or socket.
import "../../examples/quay/camera.flex";
import "../../examples/quay/yard.flex";
import "../../examples/quay/aim.flex";

fn practice(game,team) {
    h_assert(qn_practice(game,team) && qn_count()==qn_capacity() && qn_phase==4,"practice roster");
    h_assert(qn_offline && qn_host && !qnt_memory && !qnet_port,"no network in practice");
    h_assert(qn_team(0)==team && qn_countdown==3000,"side choice and countdown");
    if game==1 || game==2 {h_assert(qn_members(0,1)==3 && qn_members(1,1)==3,"three on three");}
    let i=0;
    while i<qn_count() {
        qn_load(qn_slot(i));qn_others(i);
        h_assert(q_hp==100 && q_free(q_px,q_pz,0),"healthy players and clear spawns");
        i=i+1;
    }
    qn_sim(16);
    h_assert(!q_time && !load64(qn_slot(1)+224),"no bot fire during countdown");
    qn_countdown=0;return 1;
}
fn bots_dm() {
    q_difficulty=2;practice(0,0);
    let p=qn_slot(1);store64(p+240,0);
    qn_sim(16);h_assert(load64(p+104)>0,"empty rifle starts a reload");
    let deaths=0;let respawned=0;
    while qn_phase==4 && q_time<300000 {
        qn_sim(16);
        if qn_deaths(0)>deaths {deaths=qn_deaths(0);}
        if deaths && !qn_respawn(0) && load64(qn_slot(0)+80)==100 {respawned=1;}
    }
    h_assert(respawned && qn_winner>0 && qn_score(qn_winner)==10,"DM bots score, respawn and finish");
    let winner=qn_winner;
    h_assert(qn_begin() && qn_winner== -1 && !qn_score(winner) && !qn_deaths(0),"clean rematch");
    return 1;
}
// Remove other combatants and keep the observer behind solid cover so
// the sole opposing bot can win only by completing the actual objective.
fn isolate() {
    let i=2;while i<6 {store64(qn_slot(i),0);i=i+1;}
    en_vec(qn_slot(0)+40,14800,1620,-19900);qn_countdown=0;return 1;
}
fn bots_objectives() {
    quay_wall(13400,-18400,2250,400,3000);quay_wall(11500,-19650,350,1200,3000);
    q_grid_init();
    let level=0;
    while level<3 {
        q_difficulty=level;
        practice(1,1);
        let round=0;
        while round<2 {
            if round {qn_new_round();}
            isolate();
            while !qn_planted && q_time<18000 && !qn_between {qn_sim(16);}
            h_assert(qn_planted && qn_bomb_site==2-round && q_time>2500,"attacker navigated and planted");
            round=round+1;
        }
        practice(1,0);isolate();qn_planted=1;qn_bomb_site=1;qn_fuse=35000;
        while !qn_between && q_time<18000 {qn_sim(16);}
        h_assert(qn_blue==1 && q_time>4000 && qn_fuse>0,"defender reached the site and defused");
        practice(2,1);practice(2,0);isolate();
        while !qn_between && q_time<45000 {qn_sim(16);}
        h_assert(qn_rescued==2 && qn_saved(0) && qn_saved(1) && qn_blue==1,"one bot can rescue both couriers");
        h_assert(!load64(qn_slot(1)+224),"no firing through solid cover");
        level=level+1;
    }
    return 1;
}
fn bots_duel() {
    let previous=2000;let level=0;
    while level<3 {
        q_difficulty=level;practice(3,0);
        h_assert(qb_enemy(1,qn_slot(1))<0,"no duel target visible from spawn");
        // Compare acquisition at equal distance in an open lane.
        store64(qn_slot(0)+56,3000);store64(qn_slot(1)+56,-3000);
        while q_time<2000 && !load64(qn_slot(1)+224) && !qn_between {qn_sim(16);}
        h_assert(q_time<previous && load64(qn_slot(1)+224),"faster reaction at higher levels");
        previous=q_time;level=level+1;
    }
    h_assert(previous>=180 && previous<350,"hard aim reaction");
    let elapsed=0;
    while qn_phase==4 && elapsed<40000 {qn_sim(16);elapsed=elapsed+16;}
    h_assert(qn_phase==5 && qn_blue==3 && qn_winner==1,"hard duel reaches three round wins");
    return 1;
}
fn bots_camera() {
    practice(1,1);q_mode=1;
    let p=qn_slot(0);store64(p+24,3000);store64(p+80,0);
    qn_held=40;qn_actions=7;qn_pending=7;qn_local_step(100,0);
    h_assert(!qn_held && !qn_actions && !qn_pending && !load64(p+288),"dead controls are cleared");
    q_camera_tick(999);
    h_assert(q_watch<0 && !q_watch_next(),"finish the fall before spectating");
    q_camera_tick(1);
    h_assert(q_watch==2 && q_watch_next() && q_watch==4,"cycle through living allies");
    store64(qn_slot(4)+24,3000);q_camera_tick(16);
    h_assert(q_watch==2,"switch if the watched player falls");
    store64(qn_slot(2)+24,3000);q_camera_tick(16);
    h_assert(q_watch<0 && !q_watch_next(),"never follow an opponent");
    qn_new_round();q_camera_tick(16);
    h_assert(!q_fall_ms && !q_dead() && q_watch<0,"next round restores own view");
    practice(0,0);store64(p+24,1500);store64(p+80,0);q_camera_tick(1500);
    h_assert(q_watch<0,"deathmatch waits for respawn");
    qn_spawn(0);q_camera_tick(16);
    h_assert(!q_fall_ms && !q_dead(),"respawn clears fall");
    return 1;
}
fn main() {
    let e=engine_create(160,90,4096,ENGINE_SOFTWARE);
    h_assert(e && q_alloc() && qn_init() && quay_yard(e),"yard setup");
    q_ammo=alloc(32);qs_muted=1;q_grid_init();
    bots_dm();bots_camera();bots_objectives();engine_close(e);
    q_small_map=1;q_wall_count=0;e=engine_create(160,90,4096,ENGINE_SOFTWARE);
    h_assert(e && quay_aim_map(e),"duel hall setup");
    q_grid_init();bots_duel();engine_close(e);
    h_assert(qn_clear() && !qn_offline && !q_duel && !qn_phase && !qn_count(),"clear practice session");
    h_print(1,"Quay practice bot checks passed\n");return 0;
}
