// Input-only TCP clients. The host owns the clock, world, damage and goals.
// The first packet joins a room. No socket is opened on the main menu.
import "versus.flex";
import "transport.flex";
global QN_MAGIC=0x51303905;
global qn_wire=0;
global qn_invite=0;
global qn_nick=0;
global qn_sent=0;
global qn_received=0;
global qn_hello=0;
global qn_pending=0;
global qn_frame_id=0;
global qn_ready=0;
global qn_held=0;
global qn_local_ammo=0;

fn qn_address() {if qn_host {return qnet_addr;}return qn_invite;}
// Connections are independent of seats. A pending handshake never
// displaces a playing bot. Each connection owns (epoch, last input, seat).
fn qn_peer(socket) {return qn_wire+QNT_FRAME+64+socket*24;}
fn qn_clear() {
    qnet_stop();
    if !qn_init() {return 0;}
    if !qn_wire {
        qn_wire=alloc(QNT_FRAME+208);if qn_wire<=0 {return 0;}
        qn_invite=qn_wire+QNT_FRAME;qn_nick=qn_invite+32;qn_local_ammo=q_ammo;
    }
    gui__zero(qn_people,3072);gui__zero(qn_pred,512);gui__zero(qn_wire,QNT_FRAME+208);
    qt_reset();
    qn_coop=0;qn_side=0;qn_level=1;qn_botmask=0;q_watch= -1;
    qn_field=0;qn_allies=2;qn_opponents=3;
    q_ammo=qn_local_ammo;qn_phase=0;qn_me=0;qn_host=0;qn_error=0;qn_winner= -1;
    qn_generation=0;qn_frame_id=0;qn_countdown=0;qn_between=0;qn_tab=0;qn_progress=0;
    qn_red=0;qn_blue=0;qn_roundwin= -1;qn_planted=0;qn_bomb_site=0;qn_fuse=0;qn_rescued=0;
    gui__zero(qn_hostages,64);
    qn_sent=0;qn_received=0;qn_hello=0;qn_ready=0;qn_pending=0;qn_actions=0;qn_held=0;
    qn_weapon=q_weapon;qn_offline=0;q_duel=0;return 1;
}
// Use the authoritative simulation locally without joining a room or
// opening a listener. Player zero is the only keyboard/mouse seat.
fn qn_practice(game,team) {
    if game<0 || game>3 || !qn_clear() {return 0;}
    qn_game=game;qn_host=1;qn_offline=1;qn_phase=3;q_duel=1;qn_level=q_difficulty;
    let teams=game==1 || game==2;
    if !teams {team=0;}
    qn_settings();qn_side=team;
    let i=0;
    while i<qn_capacity() {
        if !teams || (!(i%2) && i/2<=qn_allies) || (i%2 && i/2<qn_opponents) {
            qn_add(i,qb_name(i));
            store64(qn_slot(i)+32,(i+team)%2);
            if i {qn_botmask=qn_botmask|(1<<i);store64(qn_slot(i)+304,(i/2)%2);}
        }
        i=i+1;
    }
    return qn_begin();
}
fn qn_fail(msg) {
    qn_clear();qn_phase=1;qn_error=msg;if !msg {qn_error="Yhteys katkesi.";}return 0;
}
fn qn_create(port,code,name) {
    if !qn_clear() {return 0;}
    if !code {code=100000+(net_now()*31337+q_rand(900000))%900000;}
    if code<100000 || code>999999 {return qn_fail("Anna kuusinumeroinen koodi.");}
    if !qnet_host(port) {return qn_fail(qnet_error);}
    qn_settings();qn_code=code;qn_host=1;qn_phase=3;qn_add(0,name);return 1;
}
fn qn_coop_create(port,code,name,side,level) {
    if side<0 || side>1 || level<0 || level>2 {return qn_fail("Tarkista joukkue ja vaikeustaso.");}
    if !qn_create(port,code,name) {return 0;}
    return qn_fill_coop(side,level);
}
fn qn_join(address,port,code,name) {
    if !qn_clear() {return 0;}
    if !address || net_length(address)>15 || !port || code<100000 || code>999999 {
        return qn_fail("Tarkista osoite, portti ja koodi.");
    }
    if !qnet_join(address,port) {return qn_fail(qnet_error);}
    qn_code=code;qn_phase=2;net_copy(qn_invite,address,net_length(address));
    if name {net_copy(qn_nick,name,en_min(14,net_length(name)));}
    return 1;
}
fn qn_bound(p,lo,hi) {return render__limit(gui__i32(p),lo,hi);}
fn qn_send_input(now) {
    if !qnet_open(0) {return 0;}
    if qn_hello && qn_phase==2 {return 0;}
    let rate=20;if qn_phase!=4 {rate=350;}
    if qn_hello && now-qn_sent<rate && !qn_pending {return 0;}
    let f=gui__zero(qn_wire,128);gui__put32(f,QN_MAGIC);
    if !qn_hello {
        gui__put32(f+4,1);gui__put32(f+8,qn_code);net_copy(f+12,qn_nick,16);
    }else {
        gui__put32(f+4,2);gui__put32(f+8,qn_generation);
        gui__put32(f+12,qn_held);gui__put32(f+16,qn_pending);
        gui__put32(f+20,qn_weapon);gui__put32(f+24,q_yaw);gui__put32(f+28,q_pitch);
    }
    if !qnet_send(0,f) {return 0;}
    qn_sent=now;qn_pending=0;qn_hello=1;return 1;
}
fn qn_reject(i,reason) {
    let f=gui__zero(qn_wire,QNT_FRAME);gui__put32(f,QN_MAGIC);gui__put32(f+4,6);
    gui__put32(f+8,reason);qnet_send(i,f);qnet_drop(i);return 0;
}
fn qn_disconnect(peer) {
    let i=load64(peer+16);if !i {return 0;}
    store64(peer+16,0);qn_sent=0;
    if qn_coop {
        if qn_bot_count(qn_side)<qn_allies {return qn_takeover(i,1,0);}
        // Empty seats don't become extra bots. Keep this round's state
        // so reconnecting to a fallen seat can't revive it.
        let p=qn_slot(i);store64(p,0);store64(p+312,qn_generation);
        return 1;
    }
    gui__zero(qn_slot(i),512);return 1;
}
fn qn_input(socket,f,now) {
    let peer=qn_peer(socket);let i=load64(peer+16);
    if gui__u32(f)!=QN_MAGIC {return qn_reject(socket,4);}
    if !i {
        if gui__u32(f+4)!=1 || gui__u32(f+8)!=qn_code {return qn_reject(socket,1);}
        i=1;
        if qn_coop {
            // Fill empty seats before replacing one of the selected allies.
            while i<3 && qn_present(i) {i=i+1;}
            if i==3 {i=1;while i<3 && !qn_bot(i) {i=i+1;}}
            if i>=3 {return qn_reject(socket,2);}
            let seat=qn_slot(i);
            if qn_bot(i) || (qn_phase==4 && load64(seat+312)==qn_generation) {
                store64(seat,1);qn_takeover(i,0,f+12);
            }else {
                qn_add(i,f+12);store64(seat+32,qn_side);
                if qn_phase==4 {qn_spawn(i);}
            }
        }else {
            while i<qn_capacity() && qn_present(i) {i=i+1;}
            if i>=qn_capacity() {return qn_reject(socket,2);}
            if qn_phase==4 && qn_game {return qn_reject(socket,3);}
            qn_add(i,f+12);
            if qn_phase==4 {qn_spawn(i);}
        }
        store64(peer+16,i);qn_sent=0;qn_error=0;
    }else {
        let p=qn_slot(i);
        if gui__u32(f+4)!=2 {qnet_drop(socket);return 0;}
        if qn_phase==4 && gui__u32(f+8)==qn_generation && !qn_between && !qn_respawn(i) {
            store64(p+288,load8(f+12));store64(p+304,load8(f+20)&1);
            if qn_countdown {store64(p+88,load64(p+304));}
            if !qn_countdown {store64(p+296,load64(p+296)|(load8(f+16)&7));}
            store64(p+64,qn_bound(f+24,-360000,360000));store64(p+72,qn_bound(f+28,-83000,83000));
        }
    }
    store64(peer+8,now);return 1;
}
fn qn_server_receive(now) {
    let i=1;
    while i<6 {
        let peer=qn_peer(i);let epoch=qnet_epoch(i);
        if load64(peer)!=epoch {
            qn_disconnect(peer);en_vec(peer,epoch,now,0);
        }
        while qnet_recv(i,qn_wire) {qn_input(i,qn_wire,now);}
        if qnet_open(i) {
            let seat=load64(peer+16);let since=now-load64(peer+8);
            if since>500 && seat {store64(qn_slot(seat)+288,0);}
            if since>7000 || (!seat && since>3500) {qnet_drop(i);}
        }
        if !qnet_open(i) {qn_disconnect(peer);}
        i=i+1;
    }
    if qn_phase==4 && (qn_count()<2 || (qn_game && (!qn_members(0,0) || !qn_members(1,0)))) {
        qn_phase=3;qn_sent=0;qn_error="Pelaaja poistui. Odotetaan vastustajaa.";
    }
    if qn_phase==3 {qn_balance();if qn_count()>=2 {qn_error=0;}}
    return 1;
}
// One 112-byte header, six 152-byte records and six 32-byte shot events.
// The wire never contains native pointers or renderer handles.
fn qn_snapshot(f) {
    gui__zero(f,QNT_FRAME);gui__put32(f,QN_MAGIC);gui__put32(f+4,qn_phase);
    gui__put32(f+12,qn_game);gui__put32(f+16,q_time);gui__put32(f+20,qn_countdown);
    gui__put32(f+24,qn_winner);gui__put32(f+28,qn_red);gui__put32(f+32,qn_blue);
    gui__put32(f+36,qn_between);gui__put32(f+40,qn_roundwin);gui__put32(f+44,qn_bomb_site);
    gui__put32(f+48,qn_fuse);gui__put32(f+52,qn_generation);
    store8(f+84,qn_coop);store8(f+85,qn_side);store8(f+86,qn_level);store8(f+87,qn_botmask);
    store8(f+88,qn_field);store8(f+89,qn_allies);store8(f+90,qn_opponents);
    let i=0;
    while i<6 {
        gui__put32(f+56+4*i,load64(qn_hostages+i*8));
        if qn_present(i) {
            let p=qn_slot(i);let at=f+112+i*152;let j=0;
            while j<34 {gui__put32(at+j*4,load64(p+j*8));j=j+1;}
            net_copy(at+136,p+272,16);
            let trace=qt_record(i);
            if qn_phase==4 && load64(trace+8) {
                j=0;
                while j<8 {gui__put32(f+1024+i*32+j*4,load64(trace+j*8));j=j+1;}
            }
        }
        i=i+1;
    }
    return 1;
}
fn qn_broadcast(now) {
    let rate=32;if qn_phase!=4 {rate=180;}
    if qn_sent && now-qn_sent<rate {return 0;}
    qn_sent=now;qn_snapshot(qn_wire);
    let i=1;
    while i<6 {
        let seat=load64(qn_peer(i)+16);
        if seat {
            gui__put32(qn_wire+8,seat);
            let p=qn_slot(seat);let duration=2500;
            if load64(p+344)==3 {duration=4000;}else if load64(p+344)>=4 {duration=450;}
            gui__put32(qn_wire+80,load64(p+336)*1000/duration);
            qnet_send(i,qn_wire);
        }
        i=i+1;
    }
    return 1;
}
fn qn_record(p,a) {
    let j=0;
    while j<34 {
        let n=gui__i32(a+4*j);if n< -500000 || n>500000 {return 0;}
        store64(p+8*j,n);j=j+1;
    }
    if load64(p)<0 || load64(p)>1 || load64(p+32)<0 || load64(p+32)>1 ||
       load64(p+88)<0 || load64(p+88)>1 || load64(p+192)<0 || load64(p+192)>670 ||
       load64(p+96)<0 || load64(p+96)>1000 || load64(p+104)<0 || load64(p+104)>2050 ||
       load64(p+184)<0 || load64(p+184)>1000 || load64(p+80)<0 || load64(p+80)>100 ||
       load64(p+24)<0 || load64(p+24)>3000 {return 0;}
    j=0;
    while j<14 {
        let c=load8(a+136+j);if c && (c<32 || c>126) {return 0;}
        store8(p+272+j,c);j=j+1;
    }
    store8(p+286,0);return 1;
}
fn qn_read_shot(i,data) {
    let shot=qt_record(i);let serial=gui__u32(data);
    // The local trigger already drew its own shot. Repeated snapshots
    // of a remote shot must never restart the effect.
    if !serial || i==qn_me || load64(shot)==serial {return 0;}
    store64(shot,serial);store64(shot+8,qn_bound(data+4,1,QT_LIFE));
    let j=2;
    while j<8 {
        store64(shot+j*8,qn_bound(data+j*4,-70000,70000));j=j+1;
    }
    return 1;
}
fn qn_snapshot_read(f) {
    if gui__u32(f)!=QN_MAGIC {return qn_fail("Peliversiot eivät vastaa toisiaan.");}
    let phase=gui__u32(f+4);let seat=gui__u32(f+8);let game=gui__u32(f+12);
    if phase==6 {
        if seat==1 {return qn_fail("Väärä pelikoodi.");}
        if seat==2 {return qn_fail("Peli on täynnä.");}
        if seat==4 {return qn_fail("Peliversiot eivät vastaa toisiaan.");}
        return qn_fail("Ottelu on käynnissä. Liity seuraavaan peliin.");
    }
    if phase<3 || phase>5 || seat<1 || seat>5 || game>3 {return qn_fail("Virheellinen peliviesti.");}
    qn_me=seat;qn_game=game;qn_phase=phase;
    qn_coop=load8(f+84);qn_side=load8(f+85);qn_level=load8(f+86);qn_botmask=load8(f+87);
    qn_field=load8(f+88);qn_allies=load8(f+89);qn_opponents=load8(f+90);
    if qn_field>4 || (qn_field>=3)!=(game==3) {return qn_fail("Tuntematon kenttä.");}
    // Bits 1 and 2 can change as friends join. Seat 0 is the host.
    if qn_coop>1 || qn_side>1 || qn_level>2 || (!qn_coop && qn_botmask) ||
       qn_allies>2 || qn_opponents<1 || qn_opponents>3 ||
       (qn_coop && (seat>2 || (qn_botmask&249)!=((1<<qn_opponents)-1)*8 || (qn_botmask&(1<<seat)))) {
        return qn_fail("Vialliset joukkuetiedot.");
    }
    q_time=qn_bound(f+16,0,300000);qn_countdown=qn_bound(f+20,0,3000);
    qn_winner=qn_bound(f+24,-1,5);qn_red=qn_bound(f+28,0,10);qn_blue=qn_bound(f+32,0,10);
    qn_between=qn_bound(f+36,0,3750);qn_roundwin=qn_bound(f+40,-1,1);
    qn_bomb_site=qn_bound(f+44,0,2);qn_planted=qn_bomb_site!=0;
    qn_fuse=qn_bound(f+48,0,35000);
    if qn_generation!=gui__u32(f+52) {qt_reset();}
    qn_generation=gui__u32(f+52);
    qn_progress=qn_bound(f+80,0,1000);
    let i=0;
    while i<6 {
        if i%3==2 {store64(qn_hostages+i*8,qn_bound(f+56+4*i,-2,5));}
        else {store64(qn_hostages+i*8,qn_bound(f+56+4*i,-30000,30000));}
        if !qn_record(qn_slot(i),f+112+i*152) {return qn_fail("Vialliset pelaajatiedot.");}
        if qn_present(i) {qn_read_shot(i,f+1024+i*32);}
        else {store64(qt_record(i)+8,0);}
        if qn_coop && ((i>=3 && qn_present(i)!=(i<3+qn_opponents)) ||
            (qn_present(i) && qn_team(i)!=(qn_side+i/3)%2) ||
            (!qn_present(i) && (qn_botmask&(1<<i)))) {return qn_fail("Vialliset joukkuetiedot.");}
        i=i+1;
    }
    if !qn_present(seat) || !qn_present(0) {return qn_fail("Paikka ei ole käytössä.");}
    if qn_coop && qn_bot_count(qn_side)!=en_min(qn_allies,3-qn_humans()) {return qn_fail("Viallinen bottimäärä.");}
    qn_rescued=qn_saved(0)+qn_saved(1);return 1;
}
fn qn_receive(now) {
    if !qnet_pump(now) {return qn_fail(qnet_error);}
    if qn_host {return qn_server_receive(now);}
    if !qn_received {qn_received=now;}
    while qnet_recv(0,qn_wire) {
        if !qn_snapshot_read(qn_wire) {return 0;}
        qn_received=now;
    }
    if now-qn_received>7000 {return qn_fail("Palvelin ei vastannut.");}
    return 1;
}

// Preserve immediate local camera, jump and reload motion. Reconcile
// distance errors against the host without snapping to each 32 ms sample.
fn qn_correct(p,dt) {
    let v=qn_pred;
    if qn_between || load64(p+24) || load64(v+24) || load64(v+16)!=load64(p+16) {
        en_copy(v,p,288);qn_load(v);return 1;
    }
    let dx=load64(p+40)-load64(v+40);let dz=load64(p+56)-load64(v+56);
    let delta=q_dist(dx,dz);
    if delta>1250 {
        store64(v+40,load64(p+40));store64(v+56,load64(p+56));
    }else if delta>320 || (!load64(v+208) && !load64(p+208)) {
        let scale=en_min(dt*15,1000);
        let x=load64(v+40)+dx*scale/1000;let z=load64(v+56)+dz*scale/1000;
        if delta<12 {x=load64(p+40);z=load64(p+56);}
        if q_clear(x,z,350) {store64(v+40,x);store64(v+56,z);}
    }
    store64(v+80,load64(p+80));store64(v+152,load64(p+152));store64(v+216,load64(p+216));
    store64(v+160,load64(p+160));store64(v+168,load64(p+168));store64(v+176,load64(p+176));
    if !load64(v+104) && !load64(p+104) && !load64(v+112) && !(qn_held&32) {
        en_copy(v+240,p+240,32);
    }
    return 1;
}
fn qn_local_step(now,dt) {
    let p=qn_slot(qn_me);let local=p;
    if !qn_host {local=qn_pred;}
    if !qn_ready || qn_frame_id!=qn_generation {
        qn_ready=1;qn_frame_id=qn_generation;qn_pending=0;qn_actions=0;
        if !qn_host {en_copy(local,p,288);}
        qn_load(local);
    }
    if !qn_host {qn_correct(p,dt);if qn_between {q_spark=en_max(0,q_spark-dt);}}
    if qn_countdown {store64(local+88,qn_weapon);}
    if qn_countdown || qn_between || qn_respawn(qn_me) {qn_actions=0;qn_pending=0;}
    if qn_respawn(qn_me) || qn_between {qn_held=0;}
    else {store64(local+64,q_yaw);store64(local+72,q_pitch);}
    store64(local+304,qn_weapon);
    store64(local+288,qn_held);store64(local+296,load64(local+296)|qn_actions);
    if !qn_host {
        qn_pending=qn_pending|qn_actions;
        qn_send_input(now);
    }
    qn_actions=0;
    while dt>0 {
        let step=en_min(dt,16);
        if qn_host {qn_sim(step);}
        else if !qn_countdown && !qn_between {qn_step_player(qn_me,local,step,0);}
        dt=dt-step;
    }
    qn_load(local);qn_others(qn_me);
    q_alive=qn_count()-1;
    let x=q_px;let z=q_pz;let yaw=q_yaw;
    if qn_present(q_watch) && qn_respawn(qn_me) {
        let view=qn_slot(q_watch);x=load64(view+40);z=load64(view+56);yaw=load64(view+64);
    }
    let i=0;
    while i<6 {
        let other=qn_slot(i);
        if i!=qn_me && qn_present(i) && load64(other+224)>load64(other+368) {
            let dx=load64(other+40)-x;let dz=load64(other+56)-z;
            if i==q_watch {qs_play(load64(other+88),0);}
            else {qs_play(2,(dx*fixed3_cos(yaw)+dz*fixed3_sin(yaw))/en_max(1,q_dist(dx,dz))/12500);}
        }
        store64(other+368,load64(other+224));i=i+1;
    }
    return 1;
}
