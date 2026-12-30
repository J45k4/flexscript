// Driven by scripts/test-quay-network.ps1. Each process owns its own
// socket state. No window, audio device, LAN interface or fixed port.
import "../../examples/quay/network.flex";
import "../../examples/quay/yard.flex";
import "../../examples/quay/aim.flex";

fn nt_wait() {return syscall(7,0,0,2,0,0,0);}
fn nt_rejected(port,code,message) {
    h_assert(qn_join("127.0.0.1",port,code,"probe"),"start rejected join");
    let end=net_now()+6000;
    while net_now()<end {
        let now=net_now();
        if !qn_receive(now) {
            h_assert(qn_phase==1 && qn_error && net_equal(qn_error,message),"specific join rejection");
            h_assert(!qnet_open(0),"rejected client disconnected");return 1;
        }
        h_assert(qn_phase==2,"rejected client must never enter lobby");
        qn_send_input(now);nt_wait();
    }
    return 0;
}
fn nt_ready() {
    // Each player sends different view angles and a held input. The
    // authoritative simulation raises sights and broadcasts both seats.
    let i=1;
    while i<=2 {
        let p=qn_slot(i);
        if load64(p+64)!=i*3500 || load64(p+72)!= -1200 || load64(p+96)!=1000 {return 0;}
        i=i+1;
    }
    return 1;
}
fn nt_server(duel) {
    qn_game=duel*3;
    h_assert(qn_create(0,123456,"host") && qnet_port>0,"create ephemeral lobby");
    h_assert(qn_address() && net_equal(qn_address(),"127.0.0.1"),"socket bound only to loopback");
    h_print(1,h_int(qnet_port));h_print(1,"\n");
    let end=net_now()+12000;let first=0;
    while net_now()<end {
        let now=net_now();
        h_assert(qn_receive(now),"server transport");
        if qn_present(1) {
            if !first {first=qnet_epoch(1);}
            h_assert(first && qnet_epoch(1)==first && net_equal(qn_name(1),"west"),"first slot stable");
            h_assert(duel || first>1,"new epoch after wrong-code connection");
        }
        if duel {
            h_assert(qn_count()<=2 && !qn_present(2),"duel room capacity");
            // qn_server_receive records the epoch before checking the
            // greeting. The surplus connection closes on the same tick.
            if load64(qn_peer(2)) && !qnet_open(2) {
                h_assert(qn_count()==2 && qnet_open(1),"full room retained its peer");
                return 1;
            }
        }else if qn_count()==3 {
            if qn_phase==3 {
                h_assert(net_equal(qn_name(2),"east") && qnet_epoch(2)>first,"second peer");
                h_assert(qn_begin(),"begin network game");qn_countdown=0;q_duel=1;
            }
            qn_local_step(now,16);
            // Both clients acknowledge the replicated state by crouching.
            if load64(qn_slot(1)+184)>0 && load64(qn_slot(2)+184)>0 {
                h_assert(nt_ready() && qn_phase==4,"client inputs arrived independently");return 1;
            }
        }
        qn_broadcast(now);nt_wait();
    }
    return 0;
}
fn nt_peer(port,seat,duel) {
    let name="west";if seat==2 {name="east";}
    h_assert(qn_join("127.0.0.1",port,123456,name),"join loopback lobby");
    let end=net_now()+10000;let joined=0;let received=0;
    while net_now()<end {
        let now=net_now();
        if !qn_receive(now) {
            h_assert(joined && (duel || received),"host disconnected before checks");
            h_assert(qn_phase==1 && qn_error && !qnet_open(0) && !qn_count(),"client clears closed session");
            return 1;
        }
        if qn_phase>=3 && !joined {
            h_assert(qn_me==seat && qn_game==duel*3,"replicated seat and mode");
            h_assert(net_equal(qn_name(seat),name) && net_equal(qn_name(0),"host"),"replicated names");
            joined=1;h_print(1,"joined\n");
        }
        if qn_phase==4 {
            h_assert(!duel && qn_count()==3 && qn_generation>0,"live three-player snapshot");
            q_yaw=3500*seat;q_pitch= -1200;qn_held=64;
            if nt_ready() {received=1;}
            if received {qn_held=64|16;}
            q_duel=1;qn_local_step(now,16);
            h_assert(qn_ready && qn_frame_id==qn_generation,"local prediction initialized");
        }else {qn_send_input(now);}
        nt_wait();
    }
    return 0;
}
// Exercise the real network path in every co-op mode, not the offline
// practice simulation. Human allies always occupy the first seats here.
fn nt_roster(game) {
    h_assert(qn_coop && !qn_offline && qn_game==game,"co-op mode");
    h_assert(qn_field==3*(game==3) && qn_allies==2 && qn_opponents==3,"default field and team sizes");
    h_assert(qn_side==1-game%2 && qn_level==(game+2)%3,"side and difficulty replicated");
    h_assert(qn_count()==6 && qn_members(0,0)==3 && qn_members(1,0)==3,"two full teams");
    let humans=0;let i=0;
    while i<6 {
        h_assert(qn_team(i)==(qn_side^(i>=3)),"co-op team assignment");
        if !qn_bot(i) {h_assert(i<3,"human on host team");humans=humans+1;}
        i=i+1;
    }
    h_assert(!qn_bot(0) && humans==qn_humans(),"human count");
    return humans;
}
fn nt_motion(before,first) {
    let i=3;
    while i<6 {
        let p=qn_slot(i);let x=load64(p+40);let z=load64(p+56);
        if first {store64(before,x);store64(before+8,z);}
        else if x!=load64(before) || z!=load64(before+8) {return 1;}
        before=before+16;i=i+1;
    }
    return 0;
}
fn nt_coop_host(game) {
    let scene=engine_create(160,90,4096,ENGINE_SOFTWARE);
    qn_game=game;q_small_map=game==3;
    if q_small_map {h_assert(scene && quay_aim_map(scene),"aim hall");}
    else {h_assert(scene && quay_yard(scene),"yard");}
    q_grid_init();
    h_assert(qn_coop_create(0,123456,"host",1-game%2,(game+2)%3),"create co-op");
    h_assert(qn_host && nt_roster(game)==1 && net_equal(qn_address(),"127.0.0.1"),"host and five bots");
    h_print(1,h_int(qnet_port));h_print(1,"\n");
    let end=net_now()+14000;let before=alloc(48);let moved=0;let replaced=0;
    while net_now()<end {
        let now=net_now();
        h_assert(qn_receive(now),"co-op server connection");
        let humans=nt_roster(game);
        if qn_phase==3 {
            // Wait for the full-room probe to be rejected before starting.
            if load64(qn_peer(3)) && !qnet_open(3) {
                h_assert(humans==3 && !qn_bot(1) && !qn_bot(2),"three human allies");
                h_assert(qn_begin(),"start co-op");q_duel=1;qn_countdown=0;
                // A non-default reserve distinguishes a takeover from a
                // respawn. TDM must preserve scores above the round limit.
                store64(qn_slot(2)+248,71);
                if !game {qn_red=4;qn_blue=6;}
                nt_motion(before,1);qn_sent=0;
            }
        }else {
            h_assert(qn_phase==4 && qn_generation==1,"same round during handover");
            // Keep the test inside the first engagement on slow machines.
            let dt=8;if moved && q_time>=100 {dt=1;}
            qn_local_step(now,dt);
            if nt_motion(before,0) {moved=1;}
            if humans==2 {
                h_assert(moved && qn_bot(2) && !qn_bot(1),"departing player replaced by bot");
                replaced=1;
            }
            if replaced && humans==3 && load64(qn_slot(1)+64)==3300 && load64(qn_slot(2)+64)==4400 {
                h_assert(net_equal(qn_name(2),"north") && !qn_bot(2),"live substitute controlling seat");
                engine_close(scene);return 1;
            }
        }
        qn_broadcast(now);nt_wait();
    }
    engine_close(scene);return 0;
}
fn nt_coop_peer(port,game,role) {
    let name="west";let seat=1;
    if role==2 {name="east";seat=2;}
    if role==3 {name="north";seat=2;}
    h_assert(qn_join("127.0.0.1",port,123456,name),"join co-op");
    let end=net_now()+12000;let joined=0;let before=alloc(48);
    let active=0;let moved=0;let replaced=0;let substitute=0;
    while net_now()<end {
        let now=net_now();
        if !qn_receive(now) {
            h_assert(substitute && qn_error && !qnet_open(0),"disconnect after co-op handover");
            return 1;
        }
        if qn_phase>=3 {
            let humans=nt_roster(game);
            h_assert(qn_me==seat && !qn_bot(seat) && net_equal(qn_name(seat),name),"assigned human seat");
            if !joined {
                h_assert((role==3 && qn_phase==4) || (role!=3 && qn_phase==3),"join phase");
                joined=1;h_print(1,"joined\n");
            }
            if qn_phase==4 {
                h_assert(qn_generation==1,"client stayed in original round");
                h_assert(load64(qn_slot(2)+248)==71,"seat inventory survives handover");
                if !game {h_assert(qn_red>=4 && qn_blue>=6,"team totals replicated");}
                if nt_motion(before,!active) {moved=1;}
                active=1;
                // Distinct angles acknowledge what each client has actually
                // received from the server. East leaves only after both peers
                // have observed replicated motion in the opposing bot team.
                if moved {q_yaw=role*1100;}
                if role==2 && moved && load64(qn_slot(1)+64)==1100 && load64(qn_slot(2)+64)==2200 {
                    h_assert(humans==3,"both human peers in first snapshot");return 1;
                }
                if role==1 && qn_bot(2) && !replaced {
                    h_assert(moved && humans==2,"replicated bot replacement");
                    replaced=1;h_print(1,"refilled\n");
                }
                if humans==3 && net_equal(qn_name(2),"north") {
                    h_assert((role==1 && replaced) || role==3,"arrival during ongoing game");
                    substitute=1;q_yaw=3300+1100*(role==3);
                }
            }
        }
        qn_send_input(now);nt_wait();
    }
    return 0;
}
// Exercise the four modes again with a partially filled team. The guest
// processes keep their local defaults, so only a snapshot can set these
// non-default map and bot selections.
fn nt_custom_roster(game) {
    let field=1+game/2;if game==3 {field=4;}
    let side=game>=2;let allies=game%2;let enemies=1+game/2;
    h_assert(qn_coop && !qn_offline && qn_game==game && qn_side==side,"custom room and side");
    h_assert(qn_field==field && qn_allies==allies && qn_opponents==enemies,"custom field and bot limits");
    let humans=qn_humans();let bots=en_min(allies,3-humans);
    h_assert(humans>=1 && humans<=3 && !qn_bot(0) && qn_team(0)==side,"host team");
    h_assert(qn_bot_count(side)==bots && qn_bot_count(1-side)==enemies,"selected bot caps");
    h_assert(qn_members(side,0)==humans+bots && qn_count()==humans+bots+enemies,"no extra seats");
    let i=3;
    while i<6 {
        h_assert(qn_present(i)==(i<3+enemies) && (!qn_present(i) || qn_bot(i)),"opposition slots");
        i=i+1;
    }
    return humans;
}
fn nt_custom_host(game) {
    qn_game=game;q_field_choice=1+game/2;q_aim_choice=4;
    q_ally_bots=game%2;q_enemy_bots=1+game/2;
    h_assert(qn_coop_create(0,123456,"host",game>=2,1),"create custom room");
    h_assert(nt_custom_roster(game)==1 && net_equal(qn_address(),"127.0.0.1"),"custom loopback host");
    h_print(1,h_int(qnet_port));h_print(1,"\n");
    let end=net_now()+12000;let saw_departure=0;
    while net_now()<end {
        let now=net_now();h_assert(qn_receive(now),"custom host transport");
        let humans=nt_custom_roster(game);
        if qn_phase==3 {
            // The fourth human has just received a full-room rejection.
            if load64(qn_peer(3)) && !qnet_open(3) {
                h_assert(humans==3 && qn_begin(),"start custom game after full-room probe");
                // Keep the host simulation still so later snapshots repeat
                // the same events even if the client effects have expired.
                qn_countdown=0;qt_serial=70000;
                h_assert(qt_shot(1,100,1520,1000,0,0,-1000000,1500) &&
                         qt_shot(2,200,1520,1000,0,0,-1000000,1500) &&
                         qt_shot(3,-1200,1820,1000,360000,-480000,-800000,3000),"queue three tracers");
                qt_tick(7);
                qn_sent=0;
            }
        }else {
            h_assert(qn_phase==4 && qn_generation==1,"custom match survived disconnect");
            if humans==2 {saw_departure=1;}
            if humans==1 {
                h_assert(saw_departure && !qn_present(1+q_ally_bots),"last departure restores vacancy");
                h_assert(qn_bot_count(qn_side)==q_ally_bots,"no surplus replacement bots");
                return 1;
            }
        }
        qn_broadcast(now);nt_wait();
    }
    return 0;
}
fn nt_traces(seat,seen) {
    let bot=qt_record(3);let local=qt_record(seat);
    h_assert(!load64(local) && !load64(local+8),"local shot echo suppressed");
    h_assert(load64(bot)==70003 && load64(qt_record(3-seat))==70003-seat,"remote shot serials");
    h_assert(load64(bot+16)==-1200 && load64(bot+24)==1820 && load64(bot+32)==1000,"remote shot origin");
    h_assert(load64(bot+40)==-120 && load64(bot+48)==380 && load64(bot+56)==-1400,"remote shot impact");
    if !seen {
        h_assert(load64(bot+8)==QT_LIFE-7,"remote remaining lifetime");
        qt_tick(QT_LIFE);
        // The server can only echo this angle in a subsequent snapshot.
        q_yaw=4100+seat;qn_sent=0;
    }else {h_assert(!load64(bot+8),"repeated shot does not restart an expired tracer");}
    return 1;
}
fn nt_custom_peer(port,game,first) {
    let name="second";let seat=2-game%2;
    if first {name="first";seat=1+game%2;}
    h_assert(qn_join("127.0.0.1",port,123456,name),"join custom room");
    let end=net_now()+10000;let joined=0;let seen=0;
    while net_now()<end {
        let now=net_now();h_assert(qn_receive(now),"custom client transport");
        if qn_phase>=3 {
            let humans=nt_custom_roster(game);
            h_assert(qn_me==seat && !qn_bot(seat) && net_equal(qn_name(seat),name),"empty seat before bot takeover");
            if !joined {
                h_assert(qn_phase==3 && humans==3-first,"custom lobby join order");
                joined=1;h_print(1,"joined\n");
            }
            if qn_phase==4 {
                seen=nt_traces(seat,seen);
                // The second peer leaves first. The first stays until it
                // observes the replacement (or vacancy) over the wire.
                if !first && load64(qn_slot(1)+64)==4101 && load64(qn_slot(2)+64)==4102 {
                    h_assert(humans==3,"both peers acknowledged shot events");return 1;
                }
                if humans==2 {
                    h_assert(qn_present(3-seat)==game%2 && qn_bot(3-seat)==game%2,"selected replacement replicated");
                    return 1;
                }
            }
        }
        qn_send_input(now);nt_wait();
    }
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc>=2 && q_alloc() && qn_init(),"network test setup");
    qnet_loopback=1;q_ammo=alloc(32);h_assert(q_ammo>0,"ammunition");
    let role=load64(argv+8);let port=0;let ok=0;
    if argc>=3 {port=h_number(load64(argv+16));}
    if argc==4 {
        let game=h_number(load64(argv+24));
        if net_equal(role,"coop") {ok=nt_coop_host(game);}
        if net_equal(role,"ally") {ok=nt_coop_peer(port,game,1);}
        if net_equal(role,"leaver") {ok=nt_coop_peer(port,game,2);}
        if net_equal(role,"substitute") {ok=nt_coop_peer(port,game,3);}
        if net_equal(role,"custom") {ok=nt_custom_host(game);}
        if net_equal(role,"first") {ok=nt_custom_peer(port,game,1);}
        if net_equal(role,"second") {ok=nt_custom_peer(port,game,0);}
    }
    if net_equal(role,"host") {ok=nt_server(0);}
    if net_equal(role,"duel") {ok=nt_server(1);}
    if net_equal(role,"west") {ok=nt_peer(port,1,0);}
    if net_equal(role,"east") {ok=nt_peer(port,2,0);}
    if net_equal(role,"duelist") {ok=nt_peer(port,1,1);}
    if net_equal(role,"wrong") {ok=nt_rejected(port,654321,"Väärä pelikoodi.");}
    if net_equal(role,"full") {ok=nt_rejected(port,123456,"Peli on täynnä.");}
    qnet_stop();h_assert(ok,"network role failed or timed out");return 0;
}
