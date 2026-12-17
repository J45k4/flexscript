import "records.flex";

// Replica after the common header: self, queued, sent, acknowledged,
// simulated, count, current baseline, previous poses, 128 input/checkpoint
// pairs, working pose, displayed pose, revision at last snapshot.
fn game_client_reset(c) {
    store64(c+24,0);store64(c+56,-1);gnet_zero(c+64,48);
    gnet_zero(load64(c+136),144);store64(c+152,0);return 1;
}
fn game_client(world,visible,edits) {
    let c=gnet_create(160,world,visible,edits);
    if !c {return 0;}
    let rows=alloc(visible*144+128*112+144);let work=rows+visible*144+128*112;
    store64(c+112,rows);store64(c+120,rows+visible*72);
    store64(c+128,rows+visible*144);store64(c+136,work);store64(c+144,work+72);
    game_client_reset(c);return c;
}
fn game_client_self(c) {return load64(c+64);}
fn game_client_ack(c) {return load64(c+88);}
fn game_client_pending(c) {return load64(c+72)-game_client_ack(c);}
fn game_client_count(c) {return load64(c+104);}
fn game_client_entity(c,index) {
    if index<0 || index>=game_client_count(c) {return 0;}
    return load64(c+112)+index*72;
}
fn game_client_find(c,id) {
    let i=0;
    while i<game_client_count(c) {
        let row=game_client_entity(c,i);
        if game_entity_id(row)==id {return row;}
        i=i+1;
    }
    return 0;
}
// The local pose holds the last fully predicted result. It never rewinds
// to an intermediate step while a correction spans multiple render frames.
fn game_client_local(c) {if !game_client_self(c) {return 0;}return load64(c+144);}
fn game_client_work(c) {if !game_client_self(c) {return 0;}return load64(c+136);}
fn gnet_history(c,seq) {return load64(c+128)+(seq%128)*112;}
fn game_client_can_queue(c) {return game_client_self(c) && game_client_pending(c)<128;}
fn game_client_queue(c,keys,yaw,pitch) {
    if !game_client_can_queue(c) || !gnet_controls(keys,yaw,pitch) {return 0;}
    let seq=load64(c+72)+1;
    if seq>1000000000 {return 0;}
    let p=gnet_history(c,seq);
    store64(p,gnet_input_tag());store64(p+8,seq);store64(p+16,keys);
    store64(p+24,yaw);store64(p+32,pitch);store64(c+72,seq);return seq;
}
// Sending and predicting are independent. The transport must mark a
// packet sent only after its ordered stream has accepted all 40 bytes.
fn game_client_output(c) {
    let sent=load64(c+80);
    if sent>=load64(c+72) || sent-game_client_ack(c)>=16 {return 0;}
    return gnet_history(c,sent+1);
}
fn game_client_sent(c) {
    if !game_client_output(c) {return 0;}
    store64(c+80,load64(c+80)+1);return 1;
}
// Predict and reconcile through the SAME game step used on the server.
// Apply next to work, then commit exactly once. Bound this loop per frame.
fn game_client_due(c) {return load64(c+72)-load64(c+96);}
fn game_client_next(c) {
    if !game_client_due(c) {return 0;}
    return gnet_history(c,load64(c+96)+1);
}
fn game_client_commit(c) {
    let p=game_client_next(c);let work=game_client_work(c);
    if !p || game_entity_id(work)!=game_client_self(c) || game_entity_kind(work)!=1 || !gnet_valid_entity(work) {return 0;}
    game_copy_snapshot(p+40,work,9);store64(c+96,game_input_seq(p));
    if !game_client_due(c) {game_copy_snapshot(game_client_local(c),work,9);}
    return 1;
}
fn gnet_matches(c,ack,self) {
    if !game_client_self(c) || ack>load64(c+96) || game_net_revision(c)!=load64(c+152) {return 0;}
    // For an unchanged ack use the prior authoritative baseline. Its
    // checkpoint slot can already have wrapped at 128 outstanding inputs.
    let old=game_client_entity(c,0);
    if ack!=game_client_ack(c) {old=gnet_history(c,ack)+40;}
    let i=0;
    while i<72 {
        if load64(self+i)!=load64(old+i) {return 0;}
        i=i+8;
    }
    return 1;
}
fn gnet_valid_snapshot(c,p,bytes) {
    if bytes<120 || load64(p)!=gnet_state_tag() || load64(p+8)!=game_net_world(c) {return 0;}
    let tick=load64(p+16);let ack=load64(p+24);let count=load64(p+40);
    if tick<=game_net_tick(c) || tick>1000000000000 || ack<game_client_ack(c) || ack>load64(c+80) {return 0;}
    if ack-game_client_ack(c)>(tick-game_net_tick(c))*2 || ack>tick {return 0;}
    if count<1 || count>game_net_limit(c) || bytes!=game_net_snapshot_bytes(count) {return 0;}
    if load64(p+32)!=game_net_revision(c) || game_entity_kind(p+48)!=1 {return 0;}
    if game_client_self(c) && game_entity_id(p+48)!=game_client_self(c) {return 0;}
    let i=0;
    while i<count {
        let row=p+48+i*72;
        if !gnet_valid_entity(row) {return 0;}
        let j=0;
        while j<i {
            if game_entity_id(p+48+j*72)==game_entity_id(row) {return 0;}
            j=j+1;
        }
        i=i+1;
    }
    return 1;
}
// Returns 0 on invalid/stale data, 1 for a snapshot, 2 for an edit batch.
// Nothing changes until the entire incoming message has been validated.
fn game_client_receive(c,p,bytes) {
    if !p || bytes<8 || bytes>game_net_capacity(c) {return 0;}
    if load64(p)==gnet_edit_tag() {return gnet_accept_edits(c,p,bytes);}
    if !gnet_valid_snapshot(c,p,bytes) {return 0;}
    let ack=load64(p+24);let count=load64(p+40);let self=p+48;
    let keep=gnet_matches(c,ack,self);
    let i=0;
    while i<count {
        let e=self+i*72;let old=game_client_find(c,game_entity_id(e));
        if !old || game_entity_kind(old)!=game_entity_kind(e) {old=e;}
        game_copy_snapshot(load64(c+120)+i*72,old,9);i=i+1;
    }
    game_copy_snapshot(load64(c+112),self,count*9);
    store64(c+56,load64(p+16));store64(c+64,game_entity_id(self));
    store64(c+88,ack);store64(c+104,count);store64(c+152,game_net_revision(c));
    if !keep {
        game_copy_snapshot(game_client_work(c),self,9);
        store64(c+96,ack);
        if !game_client_due(c) {game_copy_snapshot(game_client_local(c),self,9);}
    }
    return 1;
}
// Smooth replicated x/y/z (axis 0/1/2), yaw (3) and pitch (4). The caller
// supplies the fraction since the last snapshot in millionths. Clamp at
// both ends. New IDs have no history and appear at their actual location.
fn game_client_lerp(c,index,axis,fraction) {
    let now=game_client_entity(c,index);
    if !now || axis<0 || axis>4 {return 0;}
    let offset=16+axis*8;
    let before=load64(load64(c+120)+index*72+offset);let after=load64(now+offset);
    if fraction<=0 {return before;}
    if fraction>=1000000 {return after;}
    let delta=after-before;
    if axis==3 {
        delta=delta%360000;
        if delta>180000 {delta=delta-360000;}
        if delta< -180000 {delta=delta+360000;}
    }
    return before+delta*fraction/1000000;
}
