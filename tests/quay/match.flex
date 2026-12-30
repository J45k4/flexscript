// Deterministic gameplay checks, no window, mouse or audio device needed.
import "../../examples/quay/match.flex";
import "../../examples/quay/yard.flex";
import "../../examples/quay/aim.flex";

fn test_rounds() {
    let round=0;
    while round<3 {
        q_round();
        let frame=0;
        while frame<3000 && q_mode==1 {
            let i=0;
            while i<5 && !q_delay && !q_load {
                let b=q_foes+i*96;
                let x=load64(b)-q_px;let z=load64(b+8)-q_pz;let d=q_dist(x,z);
                if load64(b+16)>0 && d>0 && q_cover(q_px,q_py,q_pz,x*1000000/d,0,z*1000000/d,d)==d {
                    q_yaw=fixed3_atan2_mdeg(x,-z);q_pitch=0;
                    q_shoot();i=5;
                }
                i=i+1;
            }
            q_tick(16,0,0,0);frame=frame+1;
        }
        h_assert(q_mode==3 && q_won && !q_alive && q_hits>=5,"win against the five moving guards");
        round=round+1;
    }
    h_assert(q_wins==3 && !q_losses,"win match");
    q_round();h_assert(!q_wins && !q_losses && q_hp==100 && q_alive==5,"new match");
    q_time=99999;q_tick(16,0,0,0);
    h_assert(q_mode==3 && !q_won && q_losses==1,"round timeout");
    q_round();let i=0;
    while i<2200 && q_mode==1 {q_tick(16,0,0,0);i=i+1;}
    h_assert(q_mode==3 && !q_hp && q_losses==2,"guards win by damage");
    return 1;
}
fn test_difficulty() {
    // Compare the same guard over the same unobstructed opening. Use actual
    // displacement and the first shot instead of inspecting tuning constants.
    h_assert(q_difficulty==1,"normal difficulty by default");
    let previous_distance=0;let previous_shot=3000;
    let level=0;
    while level<3 {
        q_difficulty=level;q_round();
        let x=load64(q_foes);let z=load64(q_foes+8);
        let frame=0;
        while frame<25 {q_tick(16,0,0,0);frame=frame+1;}
        let distance=q_dist(load64(q_foes)-x,load64(q_foes+8)-z);
        h_assert(distance>previous_distance,"guards move faster at higher difficulty");
        while frame<188 && !load64(q_foes+48) {q_tick(16,0,0,0);frame=frame+1;}
        h_assert(load64(q_foes+48) && q_time<previous_shot,"guards fire sooner at higher difficulty");
        if level==2 {h_assert(q_time>=300 && q_time<500,"hard opener leaves a brief response window");}
        previous_distance=distance;previous_shot=q_time;level=level+1;
    }
    q_difficulty=1;return 1;
}
fn test_pressure() {
    // Sample identical seeds on both maps. Compare damage to a stationary
    // target over a short opening instead of depending on any one lucky hit.
    let saved=q_seed;let normal=0;let hard=0;let i=0;
    while i<8 {
        let level=1;
        while level<=2 {
            q_difficulty=level;q_seed=12977+i*7391;q_round();
            h_assert(load64(q_foes+16)==100,"difficulty leaves guard health unchanged");
            while q_mode==1 && q_time<1792 {q_tick(16,0,0,0);}
            if level==1 {normal=normal+100-q_hp;}else {hard=hard+100-q_hp;}
            level=level+1;
        }
        i=i+1;
    }
    h_assert(hard>normal+8*30,"hard guards punish prolonged exposure");
    q_seed=saved;q_difficulty=1;return 1;
}
fn test_hard_cover() {
    // Interrupt a burst with a solid wall, then expose the player again.
    q_difficulty=2;q_round();
    let i=0;while i<32 && !load64(q_foes+48) {q_tick(16,0,0,0);i=i+1;}
    h_assert(load64(q_foes+48),"hard guard opened fire");
    let hp=q_hp;let count=q_wall_count;
    quay_wall(0,0,9000,200,2600);q_grid_init();
    i=0;
    while i<60 {
        q_tick(16,0,0,0);
        h_assert(q_hp==hp && (i<6 || !load64(q_foes+48)),"no shots or damage through cover");
        i=i+1;
    }
    q_wall_count=count;q_grid_init();
    i=0;while i<10 {q_tick(16,0,0,0);i=i+1;}
    h_assert(!load64(q_foes+48),"no instant shot after breaking line of sight");
    while i<20 && !load64(q_foes+48) {q_tick(16,0,0,0);i=i+1;}
    h_assert(load64(q_foes+48),"hard guard promptly reacquires the exposed player");
    q_difficulty=1;return 1;
}
fn test_solo_aim() {
    // Switch from the populated yard without reallocating the five guard slots.
    let e=engine_create(160,90,4096,ENGINE_SOFTWARE);
    q_small_map=1;q_wall_count=0;
    h_assert(e && quay_aim_map(e),"Aim hall");
    q_grid_init();q_round();
    h_assert(q_alive==1 && load64(q_foes+16)==100 && q_pz>0 && load64(q_foes+8)<0,"Aim duel spawns");
    h_assert(q_clear(q_px,q_pz,350) && !q_clear(8900,0,350),"Aim player and side boundary");
    let i=1;
    while i<5 {
        h_assert(!load64(q_foes+i*96+16),"no leftover yard guards in Aim");i=i+1;
    }
    q_pitch=0;q_tap=1;q_tick(16,0,0,0);
    h_assert(!q_hits && q_alive==1 && q_mode==1,"starting cover stops a direct shot");
    let shot=qt_record(0);
    h_assert(load64(shot+8)==QT_LIFE && load64(shot+32)==9000 &&
             load64(shot+56)==9000-q_cover(0,1620,9000,0,0,-1000000,18000),
             "duel tracer stops at the near face of the starting crate");
    qt_tick(QT_LIFE-1);h_assert(load64(shot+8)==1,"last millisecond of the tracer");
    qt_tick(16);h_assert(!load64(shot+8),"tracer expires before the next shot");
    // Both players have moved into the open centre of the hall.
    q_pz=3000;q_spawn(0,0,-3000);q_delay=0;q_bloom=0;q_recovery=0;
    q_pitch=0;q_yaw=0;q_tap=1;q_tick(16,0,0,0);
    h_assert(q_mode==3 && q_won && !q_alive && q_hits==1,"one elimination wins an Aim round");
    h_assert(load64(shot+8)==QT_LIFE && load64(shot+56)==-2820,"tracer stops on the opponent");
    q_round();i=0;
    h_assert(!load64(shot+8),"no tracer on the next round");
    while i<700 && !load64(q_foes+48) {q_tick(16,0,0,0);i=i+1;}
    h_assert(q_alive==1 && load64(q_foes+48),"the lone Aim opponent respawns and fires");
    h_assert(load64(qt_record(1)+8)==QT_LIFE && !load64(shot+8),"guard has an independent tracer");
    // These reaction benchmarks require an unobstructed line before the
    // test wall is introduced. Covered starts are tested above.
    q_wall_count=0;q_grid_init();test_pressure();test_hard_cover();
    engine_close(e);return 1;
}
fn test_incoming_trace(e) {
    h_assert(qt_build(e) && qt_shot(1,0,1620,-5000,0,0,1000000,5000),"incoming shot");
    let muzzle=alloc(24);en_vec(muzzle,0,1620,-4000);
    qt_tick(40);
    h_assert(qt_pose(e,1,0,muzzle,0,1620,0) && en_world(e),"pose incoming tracer");
    let tip=engine_world_position(e,load64(qt_record(1)+72));
    h_assert(load64(tip+16)< -600 && load64(tip+16)> -4000,"luminous tip stays away from camera");
    return 1;
}
fn main() {
    let e=engine_create(160,90,4096,ENGINE_SOFTWARE);
    h_assert(e && q_alloc() && quay_yard(e),"yard");
    q_ammo=alloc(32);q_grid_init();q_round();
    h_assert(q_clear(q_px,q_pz,350) && !q_clear(15800,0,350),"map edges");
    let wall=q_walls;let wx=(load64(wall)+load64(wall+8))/2;
    let wz=(load64(wall+16)+load64(wall+24))/2;
    h_assert(!q_clear(wx,wz,350) && q_cover(wx,800,load64(wall+24)+500,0,0,-1000000,2000)==500,
             "cover blocks players and shots");
    h_assert(q_cover(wx,10000,load64(wall+24)+500,0,0,-1000000,2000)==2000,"shot clears cover");
    q_pitch=65000;
    h_assert(q_shoot() && !q_shoot() && load64(q_mag())==29,"rate limit and shot cost");
    h_assert(q_reload() && !q_shoot() && !q_reload(),"reload lock");
    q_select(1);h_assert(!q_load && load64(q_mag())==30 && load64(q_ammo)==29,"independent magazines");
    q_select(0);h_assert(q_reload(),"reload again");
    let i=0;while i<130 {q_tick(16,0,0,0);i=i+1;}
    h_assert(!q_load && load64(q_mag())==30 && load64(q_mag()+8)==89,"reserve transfer");
    q_round();q_walk(16,0,1,1);
    h_assert(q_pz<17500 && q_py<1620,"forward and crouch");
    q_round();q_aiming=1;q_jump=1;i=0;
    while i<12 {q_tick(16,0,0,0);i=i+1;}
    h_assert(q_aim==1000 && q_py>1620,"aim and jump");
    test_rounds();test_difficulty();test_pressure();
    test_incoming_trace(e);engine_close(e);test_solo_aim();
    h_print(1,"Quay match checks passed\n");return 0;
}
