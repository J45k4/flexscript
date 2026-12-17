// The same assertions run without any host imports on native and Wasm.
import "../../libs/game.flex";

fn state_packet(s,c,id) {
    let len=game_server_snapshot(s,id);
    return game_client_receive(c,game_net_buffer(s),len);
}
fn send_one(s,c,id) {
    let p=game_client_output(c);
    if !p || !game_server_input(s,id,p,game_net_input_bytes()) {return 0;}
    return game_client_sent(c);
}
fn move_one(e,input) {
    return game_entity_place(e,game_entity_x(e)+game_input_buttons(input),0,0);
}
fn predict(c,limit) {
    let n=0;
    while n<limit && game_client_next(c) {
        move_one(game_client_work(c),game_client_next(c));
        if !game_client_commit(c) {return -1;}
        n=n+1;
    }
    return n;
}
fn advance(s,id) {
    let e=game_server_entity(s,id);let n=0;
    game_server_step(s);
    let p=game_server_next(s,id);
    while p {
        move_one(e,p);n=n+1;p=game_server_next(s,id);
    }
    return n;
}
// Called once per tick by the real WebSocket host in multiplayer.mjs.
fn advance_all(s,tick) {
    let i=0;
    while i<game_server_players(s) {
        let e=game_server_slot(s,i);
        if e {
            let id=game_entity_id(e);let p=game_server_next(s,id);
            while p {move_one(e,p);p=game_server_next(s,id);}
        }
        i=i+1;
    }
    return tick;
}
fn test_presence() {
    if game_server(0,1,1,1,1,0) || game_server(7,3,2,2,1,0) || game_client(1,257,0) {return 1;}
    if game_server(7,1,3,1,1500000001,0) || game_client(7,1,65537) {return 2;}
    let s=game_server(7,2,6,3,1000,0);let c=game_client(7,3,0);
    if !s || !c || game_client_queue(c,1,0,0) || game_client_local(c) {return 3;}
    let a=game_server_join(s,0,0,0);let b=game_server_join(s,1000,0,0);
    let n=game_server_spawn(s,4,0,0,12);let other=game_server_spawn(s,2,12,0,0);
    let far=game_server_spawn(s,2,800,0,800);let huge=game_server_spawn(s,2,4000000000000,0,0);
    if !a || !b || !far || !huge || game_server_join(s,0,0,0) || game_server_spawn(s,2,0,0,0) {return 4;}
    if game_server_despawn(s,a) || game_server_leave(s,n) || game_server_snapshot(s,n) {return 5;}
    let e=game_server_entity(s,b);
    game_entity_look(e,179000,5000);game_entity_state(e,55,1234);
    if state_packet(s,c,a)!=1 || game_client_self(c)!=a || game_client_count(c)!=3 {return 6;}
    if game_entity_id(game_client_entity(c,1))!=b || game_entity_id(game_client_entity(c,2))!=n {return 7;}
    if game_client_find(c,other) || game_client_find(c,far) || game_client_find(c,huge) {return 8;}
    let remote=game_client_find(c,b);
    if game_entity_value(remote)!=1234 || game_entity_flags(remote)!=55 {return 9;}
    // A row moving into another index keeps history by ID.
    game_entity_place(e,200,0,0);game_entity_look(e,-179000,-5000);
    game_server_step(s);
    if state_packet(s,c,a)!=1 || game_client_lerp(c,1,0,500000)!=600 {return 10;}
    if game_client_lerp(c,1,3,500000)!=180000 || game_client_lerp(c,1,4,500000)!=0 {return 11;}
    if game_client_lerp(c,1,0,-1)!=1000 || game_client_lerp(c,1,0,1000001)!=200 {return 12;}
    game_server_leave(s,b);game_server_step(s);
    if state_packet(s,c,a)!=1 || game_client_find(c,b) || game_entity_id(game_client_entity(c,1))!=n {return 13;}
    let again=game_server_join(s,800,0,0);
    if again==b || !again || game_server_leave(s,b) || game_server_next(s,b) || game_server_entity(s,b) {return 14;}
    game_server_step(s);
    if state_packet(s,c,a)!=1 || game_client_lerp(c,1,0,0)!=800 {return 15;}
    if !game_server_despawn(s,n) || game_server_despawn(s,n) {return 16;}
    let newer=game_server_spawn(s,3,43,0,0);
    if newer<=again || game_server_spawn(s,1,0,0,0) {return 17;}
    game_entity_place(game_server_entity(s,again),1001,0,0);game_server_step(s);
    if !state_packet(s,c,a) || game_client_find(c,again) || game_client_find(c,n) {return 18;}
    if game_entity_id(game_client_entity(c,1))!=other || game_client_lerp(c,1,0,0)!=12 {return 19;}
    return 0;
}
fn test_prediction() {
    let s=game_server(8,2,2,2,10000,0);
    let a=game_server_join(s,0,0,0);let b=game_server_join(s,0,0,0);
    let c=game_client(8,2,0);let second=game_client(8,2,0);
    if !state_packet(s,c,a) || !state_packet(s,second,b) {return 20;}
    if game_client_queue(c,65536,0,0) || game_client_queue(c,0,0,90001) || game_client_queue(c,0,1000000001,0) {return 21;}
    let i=1;
    while i<=12 {
        if game_client_queue(c,3,7,-90)!=i || !send_one(s,c,a) {return 22;}
        i=i+1;
    }
    if predict(c,128)!=12 || game_entity_x(game_client_local(c))!=36 || game_server_next(s,a) {return 23;}
    if advance(s,a)!=1 || state_packet(s,c,a)!=1 || game_client_ack(c)!=1 || game_client_pending(c)!=11 {return 24;}
    if game_client_due(c) || game_entity_x(game_client_local(c))!=36 {return 25;}
    // A host-only correction arrives while 10 predicted inputs are in flight.
    advance(s,a);game_entity_place(game_server_entity(s,a),-50,0,0);
    if !state_packet(s,c,a) || game_client_due(c)!=10 || predict(c,4)!=4 {return 26;}
    if game_entity_x(game_client_work(c))!= -38 || game_entity_x(game_client_local(c))!=36 {return 27;}
    if !state_packet(s,second,b) || game_client_ack(second) || game_entity_x(game_client_find(second,a))!= -50 {return 28;}
    // The next ack agrees with a corrected checkpoint. Do not start over.
    advance(s,a);
    if !state_packet(s,c,a) || game_client_due(c)!=6 || game_client_pending(c)!=9 {return 29;}
    if !game_client_queue(c,1,0,0) || !send_one(s,c,a) || predict(c,20)!=7 {return 30;}
    if game_entity_x(game_client_local(c))!= -19 || game_client_commit(c) {return 31;}
    i=0;
    while i<10 {if advance(s,a)!=1 {return 32;}i=i+1;}
    if !state_packet(s,c,a) || game_client_pending(c) || game_client_due(c) || game_entity_x(game_client_local(c))!= -19 {return 33;}
    if state_packet(s,c,a) || game_client_output(c) || game_client_sent(c) {return 34;}
    // A server-side move with no fresh ack must still change the local pose.
    advance(s,a);game_entity_place(game_server_entity(s,a),12,0,0);
    if !state_packet(s,c,a) || game_entity_x(game_client_local(c))!=12 {return 35;}
    game_server_leave(s,a);
    let next=game_server_join(s,3,5,7);advance(s,next);
    if state_packet(s,c,next) || game_client_self(c)!=a {return 36;}
    game_client_reset(c);
    if game_client_self(c) || game_client_count(c) || !state_packet(s,c,next) || game_client_self(c)!=next {return 37;}
    return 0;
}
fn test_input_credit() {
    let s=game_server(9,1,1,1,0,0);let c=game_client(9,1,0);
    let id=game_server_join(s,0,0,0);state_packet(s,c,id);
    if !game_server_buttons(s,3) || game_server_buttons(s,65536) {return 40;}
    let i=0;
    while i<128 {if !game_client_queue(c,1,0,0) {return 41;}i=i+1;}
    if game_client_queue(c,1,0,0) || predict(c,128)!=128 {return 42;}
    let p=game_client_output(c);
    if game_server_input(s,id+1,p,40) || game_server_input(s,id,p,39) || game_server_input(s,id,p,41) {return 43;}
    store64(p+8,2);if game_server_input(s,id,p,40) {return 44;}store64(p+8,1);
    store64(p+16,4);if game_server_input(s,id,p,40) {return 45;}store64(p+16,1);
    store64(p+32,-90001);if game_server_input(s,id,p,40) {return 46;}store64(p+32,0);
    i=0;
    while i<16 {if !send_one(s,c,id) {return 47;}i=i+1;}
    if game_client_output(c) || game_server_input(s,id,p,40) {return 48;}
    store64(p+8,17);if game_server_input(s,id,p,40) {return 49;}store64(p+8,1);
    // Keep 128 pending, exercising both ring wrap and unchanged acknowledgments.
    i=0;
    while i<320 {
        if advance(s,id)!=1 || !state_packet(s,c,id) || game_client_due(c) {return 50;}
        if !game_client_queue(c,1,0,0) || !send_one(s,c,id) || predict(c,1)!=1 {return 51;}
        i=i+1;
    }
    if game_client_ack(c)!=320 || game_client_pending(c)!=128 || game_entity_x(game_client_local(c))!=448 {return 52;}
    game_server_leave(s,id);let next=game_server_join(s,0,0,0);
    if game_server_next(s,next) || game_server_input(s,id,p,40) {return 53;}
    game_client_reset(c);state_packet(s,c,next);
    if advance(s,next)!=0 {return 54;}
    i=0;
    while i<3 {game_client_queue(c,1,0,0);send_one(s,c,next);i=i+1;}
    if advance(s,next)!=2 || game_server_next(s,next) || advance(s,next)!=1 {return 55;}
    return 0;
}
fn test_validation() {
    let s=game_server(11,2,2,2,10,0);let c=game_client(11,2,0);
    let a=game_server_join(s,0,0,0);let b=game_server_join(s,1,0,0);
    if !state_packet(s,c,a) {return 60;}
    game_server_step(s);game_entity_place(game_server_entity(s,a),5,0,0);
    let n=game_server_snapshot(s,a);let p=game_net_buffer(s);
    let i=0;while i<n {if game_client_receive(c,p,i) {return 61;}i=i+1;}
    if game_client_receive(c,p,n+8) || game_client_receive(c,0,n) {return 62;}
    i=0;
    while i<6 {
        let v=load64(p+i*8);store64(p+i*8,-1);
        if game_client_receive(c,p,n) {return 63;}
        store64(p+i*8,v);i=i+1;
    }
    store64(p+24,1);if game_client_receive(c,p,n) {return 64;}store64(p+24,0);
    store64(p+120,a);if game_client_receive(c,p,n) {return 65;}store64(p+120,b);
    store64(p+136,4000000000001);if game_client_receive(c,p,n) {return 66;}store64(p+136,1);
    if game_net_tick(c)!=0 || game_client_ack(c) || game_entity_x(game_client_entity(c,0))!=0 || game_entity_x(game_client_local(c))!=0 {return 67;}
    if game_client_receive(c,p,n)!=1 || game_entity_x(game_client_local(c))!=5 {return 68;}
    return 0;
}
fn test_journal() {
    let s=game_server(71,2,2,2,1000,70);let c=game_client(71,2,70);
    let a=game_server_join(s,0,0,0);let b=game_server_join(s,0,0,0);
    if !state_packet(s,c,a) || game_server_changes(s,a) {return 70;}
    let i=1;
    while i<=70 {
        if game_server_edit(s,3,i,11,13,-i)!=i {return 71;}
        i=i+1;
    }
    if game_server_edit(s,1,0,0,0,0) || game_server_snapshot(s,a) {return 72;}
    let p=game_net_buffer(s);let n=game_server_changes(s,a);
    if n!=2592 || game_client_receive(c,p,n-1) {return 73;}
    store64(p+32+63*40,0);
    if game_client_receive(c,p,n) || game_net_revision(c) {return 74;}
    store64(p+32+63*40,3);
    if game_client_receive(c,p,n)!=2 || game_client_receive(c,p,n) || game_net_revision(c)!=64 {return 75;}
    n=game_server_changes(s,a);let late=game_client(71,2,70);
    if game_client_receive(late,p,n) || game_client_receive(c,p,n)!=2 || game_server_changes(s,a) {return 76;}
    game_server_step(s);
    if !state_packet(s,c,a) || game_net_revision(c)!=70 || state_packet(s,late,a) {return 77;}
    while game_net_revision(late)<70 {
        n=game_server_changes(s,b);if game_client_receive(late,p,n)!=2 {return 78;}
    }
    if !state_packet(s,late,b) || game_client_self(late)!=b {return 79;}
    i=1;
    while i<=70 {
        let edit=game_net_edit(late,i);
        if !edit || game_edit_kind(edit)!=3 || game_edit_word(edit,0)!=i || game_edit_word(edit,3)!= -i {return 80;}
        i=i+1;
    }
    if game_net_edit(late,0) || game_net_edit(late,71) {return 81;}
    game_client_reset(late);if game_net_revision(late) || game_net_edit(late,1) {return 82;}
    return 0;
}
fn main() {
    let code=test_presence();if code {return code;}
    code=test_prediction();if code {return code;}
    code=test_input_credit();if code {return code;}
    code=test_validation();if code {return code;}
    return test_journal();
}
