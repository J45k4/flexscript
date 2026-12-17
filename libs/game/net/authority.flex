import "records.flex";

// Server after the common header: player slots, total slots, interest radius,
// last issued ID, entity table, per-connection input queues, ranking scratch,
// allowed button bits. No allocation during join, simulation or replication.
fn game_server(world,players,entities,visible,radius,edits) {
    if players<1 || players>256 || entities<players || entities>65536 ||
       visible>entities || radius<0 || radius>1500000000 {return 0;}
    let s=gnet_create(128,world,visible,edits);
    if !s {return 0;}
    let table=gnet_zero(alloc(entities*72+players*680+visible*16),entities*72);
    store64(s+64,players);store64(s+72,entities);store64(s+80,radius);
    store64(s+96,table);store64(s+104,table+entities*72);
    store64(s+112,table+entities*72+players*680);store64(s+120,65535);
    return s;
}
fn game_server_buttons(s,mask) {
    if mask<0 || mask>65535 {return 0;}
    store64(s+120,mask);return 1;
}
fn game_server_players(s) {return load64(s+64);}
fn game_server_capacity(s) {return load64(s+72);}
fn game_server_slot(s,index) {
    if index<0 || index>=game_server_capacity(s) {return 0;}
    let e=load64(s+96)+index*72;
    if !game_entity_id(e) {return 0;}
    return e;
}
fn gnet_find(s,id,limit) {
    if !gnet_id(id) {return -1;}
    let i=0;let table=load64(s+96);
    while i<limit {
        if load64(table+i*72)==id {return i;}
        i=i+1;
    }
    return -1;
}
fn game_server_entity(s,id) {
    return game_server_slot(s,gnet_find(s,id,game_server_capacity(s)));
}
// Peer: highest received sequence, highest simulated sequence, tick credit,
// current dequeue budget, delivered edit revision, 16 input packets.
fn gnet_peer(s,slot) {return load64(s+104)+slot*680;}
fn gnet_spawn(s,kind,x,y,z) {
    let id=load64(s+88)+1;
    if !gnet_id(id) || !gnet_xyz(x) || !gnet_xyz(y) || !gnet_xyz(z) {return 0;}
    let i=game_server_players(s);let end=game_server_capacity(s);
    if kind==1 {end=i;i=0;}
    while i<end {
        let e=load64(s+96)+i*72;
        if !load64(e) {
            gnet_zero(e,72);store64(e,id);store64(e+8,kind);game_entity_place(e,x,y,z);
            if kind==1 {gnet_zero(gnet_peer(s,i),680);}
            store64(s+88,id);return id;
        }
        i=i+1;
    }
    return 0;
}
fn game_server_join(s,x,y,z) {return gnet_spawn(s,1,x,y,z);}
fn game_server_spawn(s,kind,x,y,z) {
    if kind<2 || kind>65535 {return 0;}
    return gnet_spawn(s,kind,x,y,z);
}
fn game_server_leave(s,id) {
    let slot=gnet_find(s,id,game_server_players(s));
    if slot<0 {return 0;}
    gnet_zero(game_server_slot(s,slot),72);gnet_zero(gnet_peer(s,slot),680);return 1;
}
fn game_server_despawn(s,id) {
    let e=game_server_entity(s,id);
    if !e || game_entity_kind(e)==1 {return 0;}
    gnet_zero(e,72);return 1;
}

// The socket owns id. Reliable ordered delivery means a gap, duplicate or
// queue overflow is a protocol violation, never an instruction to catch up.
fn game_server_input(s,id,p,bytes) {
    if !p || bytes!=game_net_input_bytes() || load64(p)!=gnet_input_tag() {return 0;}
    let slot=gnet_find(s,id,game_server_players(s));
    if slot<0 {return 0;}
    let peer=gnet_peer(s,slot);let seq=game_input_seq(p);let keys=game_input_buttons(p);
    if seq!=load64(peer)+1 || seq>1000000000 || seq-load64(peer+8)>16 {return 0;}
    if !gnet_controls(keys,game_input_yaw(p),game_input_pitch(p)) || (keys&load64(s+120))!=keys {return 0;}
    game_copy_snapshot(peer+40+(seq%16)*40,p,5);store64(peer,seq);return 1;
}
// Call once per fixed tick. At most two inputs per player, with a second
// step paid for by a previously missed tick. Never advance on packet arrival.
fn game_server_step(s) {
    let tick=game_net_tick(s)+1;store64(s+56,tick);
    let i=0;
    while i<game_server_players(s) {
        if game_server_slot(s,i) {
            let peer=gnet_peer(s,i);let due=load64(peer)-load64(peer+8);
            let budget=0;let credit=load64(peer+16);
            if !due {if credit<16 {credit=credit+1;}}
            else {
                budget=1;
                if due>=2 && credit {budget=2;credit=credit-1;}
            }
            store64(peer+16,credit);store64(peer+24,budget);
        }
        i=i+1;
    }
    return tick;
}
fn game_server_next(s,id) {
    let slot=gnet_find(s,id,game_server_players(s));
    if slot<0 {return 0;}
    let peer=gnet_peer(s,slot);let budget=load64(peer+24);
    if !budget {return 0;}
    let seq=load64(peer+8)+1;
    store64(peer+24,budget-1);store64(peer+8,seq);
    return peer+40+(seq%16)*40;
}

// Reserve row 0 for self. Within the radius, players precede other kinds.
// Ties break by stable ID, regardless of entity table slot reuse.
fn gnet_rank(s,e,distance,count) {
    let ranked=load64(s+112);let cap=game_net_limit(s);
    let player=game_entity_kind(e)==1;
    let pos=count;let earlier=1;
    while pos>1 && earlier {
        let prev=ranked+(pos-1)*16;let other=load64(prev);
        let same=(game_entity_kind(other)==1)==player;
        if same {
            let d=load64(prev+8);
            earlier=distance<d || (distance==d && game_entity_id(e)<game_entity_id(other));
        } else {earlier=player;}
        if earlier {
            if pos<cap {store64(prev+16,other);store64(prev+24,load64(prev+8));}
            pos=pos-1;
        }
    }
    if pos<cap {
        store64(ranked+pos*16,e);store64(ranked+pos*16+8,distance);
        if count<cap {count=count+1;}
    }
    return count;
}
fn gnet_interest(s,self) {
    let radius=load64(s+80);let count=1;
    store64(load64(s+112),self);
    if game_net_limit(s)==1 {return count;}
    let i=0;
    while i<game_server_capacity(s) {
        let e=game_server_slot(s,i);
        if e && e!=self {
            // Reject distant components before squaring large world coordinates.
            let x=game_entity_x(e)-game_entity_x(self);
            let y=game_entity_y(e)-game_entity_y(self);
            let z=game_entity_z(e)-game_entity_z(self);
            if x>= -radius && x<=radius && y>= -radius && y<=radius && z>= -radius && z<=radius {
                let d=x*x+y*y+z*z;
                if d<=radius*radius {count=gnet_rank(s,e,d,count);}
            }
        }
        i=i+1;
    }
    return count;
}

// Returns byte count in game_net_buffer(s). Each non-empty batch advances
// this peer's cursor. Send it reliably before the next batch or disconnect.
fn game_server_changes(s,id) {
    let slot=gnet_find(s,id,game_server_players(s));
    if slot<0 {return 0;}
    let peer=gnet_peer(s,slot);let after=load64(peer+32);
    let count=game_net_revision(s)-after;
    if !count {return 0;}
    if count>64 {count=64;}
    let p=game_net_buffer(s);
    store64(p,gnet_edit_tag());store64(p+8,game_net_world(s));
    store64(p+16,after);store64(p+24,count);
    game_copy_snapshot(p+32,game_net_edit(s,after+1),count*5);
    store64(peer+32,after+count);return 32+count*40;
}
// Header: tag, world key, tick, receiver's ack, edit revision, record count.
// No other player's controls, queue state or sequence numbers are serialized.
fn game_server_snapshot(s,id) {
    let slot=gnet_find(s,id,game_server_players(s));
    if slot<0 {return 0;}
    let peer=gnet_peer(s,slot);
    if load64(peer+32)!=game_net_revision(s) {return 0;}
    let count=gnet_interest(s,game_server_slot(s,slot));let p=game_net_buffer(s);
    store64(p,gnet_state_tag());store64(p+8,game_net_world(s));
    store64(p+16,game_net_tick(s));store64(p+24,load64(peer+8));
    store64(p+32,game_net_revision(s));store64(p+40,count);
    let i=0;
    while i<count {
        let e=load64(load64(s+112)+i*16);
        if !gnet_valid_entity(e) {return 0;}
        game_copy_snapshot(p+48+i*72,e,9);i=i+1;
    }
    return game_net_snapshot_bytes(count);
}
