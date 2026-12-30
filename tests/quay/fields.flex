// Build each arena in a fresh scene, keeping the simulation alive across
// switches so stale cover, guard records and cached routes are observable.
import "../../examples/quay/fields.flex";
import "../../examples/quay/network.flex";

fn field_starts() {
    q_grid_init();q_round();
    h_assert(q_clear(q_px,q_pz,350) && q_alive==5-4*q_small_map,"solo start");
    let i=0;
    while i<5 {
        let b=q_foes+i*96;
        if i<q_alive {
            let x=load64(b);let z=load64(b+8);
            h_assert(load64(b+16)==100 && q_clear(x,z,350),"guard start");
            h_assert(load64(q_grid+q_next(x,z)*8)>0,"guard route to player");
        }else {h_assert(!load64(b+16),"no guards left from previous field");}
        i=i+1;
    }
    let north= -19000;let south=17500;
    if q_small_map {north= -9000;south=9000;}
    i= -1;
    while i<=1 {
        h_assert(q_clear(i*4200,north,350) && q_clear(i*4200,south,350),"team starts");
        i=i+1;
    }
    return 1;
}

fn field_roster(game,team) {
    h_assert(qn_practice(game,team) && qn_field==q_live_field,"practice field");
    h_assert(qn_humans()==1 && qn_team(0)==team && !qn_bot(0),"human side");
    if game==1 || game==2 {
        h_assert(qn_bot_count(team)==q_ally_bots && qn_bot_count(1-team)==q_enemy_bots &&
                 qn_count()==1+q_ally_bots+q_enemy_bots,"independent team sizes");
    }else {h_assert(qn_count()==qn_capacity(),"deathmatch or duel roster");}
    // A reduced roster can leave holes in the seat array.
    let i=0;
    while i<6 {
        if qn_present(i) {
            qn_load(qn_slot(i));qn_others(i);
            h_assert(q_hp==100 && q_free(q_px,q_pz,0),"no overlap with cover or teammates");
        }
        i=i+1;
    }
    return 1;
}

fn field_objectives() {
    h_assert(q_clear(-5800,17500,350) && q_clear(-2950,-19000,350) &&
             q_clear(6900,17500,350) && q_clear(6900,-19000,350),"alternate starts");
    let i=0;
    while i<3 {
        h_assert(q_clear(qn_site_x(i),qn_site_z(i),350),"reachable objective centre");
        if i<2 {h_assert(q_clear(qn_home_x(i),qn_home_z(i),350),"courier start");}
        i=i+1;
    }
    field_roster(0,0);
    let allies=0;
    while allies<=2 {
        let enemies=1;
        while enemies<=3 {
            q_ally_bots=allies;q_enemy_bots=enemies;
            field_roster(1,0);field_roster(2,1);
            enemies=enemies+1;
        }
        allies=allies+1;
    }
    return 1;
}

fn field_duel() {
    let south=q_cover(0,1620,9000,0,0,-1000000,18000);
    let north=q_cover(0,1620,-9000,0,0,1000000,18000);
    h_assert(south==north && south>350 && south<9000,"equal cover at both duel starts");
    q_difficulty=2;q_seed=12977;field_roster(3,0);
    let bot=qn_slot(1);let round=0;
    while round<2 {
        // The second round asks the bot to flank on the opposite side.
        if round {qn_new_round();}
        qn_countdown=0;qn_local_step(0,0);
        h_assert(!q_px && q_pz==9000 && !load64(bot+40) && load64(bot+56)==-9000 &&
                 qb_enemy(1,bot)<0,"duelists cannot see one another at spawn");
        q_yaw=0;q_pitch=0;qn_actions=4;qn_local_step(16,16);
        h_assert(q_shots==1 && !q_hits && q_spark && load64(bot+80)==100,"opening shot hits cover");
        let flank=0;
        while !qn_between && q_time<12000 && q_hp==100 {
            qn_local_step(q_time+16,16);
            let x=load64(bot+40);let z=load64(bot+56);
            h_assert(q_clear(x,z,350),"duelist stays outside cover");
            flank=en_max(flank,render__abs(x));
        }
        h_assert(flank>1000 && load64(bot+224)>0 && q_hp<100,"bot flanks and hits idle player");
        round=round+1;
    }
    return 1;
}

fn main() {
    h_assert(q_alloc() && qn_init(),"simulation storage");
    q_ammo=alloc(32);qs_muted=1;
    let id=0;
    while id<5 {
        let e=engine_create(160,90,4096,ENGINE_SOFTWARE);
        h_assert(e && qn_clear() && quay_field(e,id),q_field_name(id));
        h_assert(q_live_field==id && q_small_map==(id>=3) && q_wall_count,"field dimensions and cover");
        field_starts();
        if id<3 {q_field_choice=id;field_objectives();}
        else {q_aim_choice=id;field_duel();}
        engine_close(e);id=id+1;
    }
    h_print(1,"Quay field checks passed\n");return 0;
}
