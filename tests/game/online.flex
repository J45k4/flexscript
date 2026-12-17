// No device imports. Exercise the public game hooks and controller on
// native and Wasm, including frames that simulate several input ticks.
import "../../libs/game/online.flex";
fn game_open(host) {return game_room(host,42,2,0);}
fn game_play(server,p,cmd) {
    game_move_xz(p,cmd,72,5620,2800);
    game_entity_look(p,game_input_yaw(cmd),game_input_pitch(cmd));
    if server && (game_input_buttons(cmd)&16) {
        game_entity_state(p,0,game_entity_value(p)+1);
    }
    return 1;
}
fn online_snapshot(s,c,id) {
    let n=game_server_snapshot(s,id);
    return game_client_receive(c,game_net_buffer(s),n);
}
fn main() {
    if game_room(0,1,0,0) || game_room(1,1,257,0) || game_room(0,1,2,-1) || game_room(1,1,8,249) {return 1;}
    let s=game_open(1);let c=game_open(0);let u=game_online_controls();
    let a=game_online_join(s);let b=game_online_join(s);
    if !a || !b || game_online_join(s) || game_online_frame(c,u,0) {return 2;}
    if !online_snapshot(s,c,a) || game_client_count(c)!=2 {return 3;}
    if game_online_sample(u,65536,0,0) || game_online_sample(u,8,0,90001) {return 4;}
    if game_online_point(u,4000000000001,0,1) {return 5;}
    if !game_online_frame(c,u,0) {return 6;}
    // A quick tap must survive zero-tick frames and apply exactly once.
    game_online_sample(u,16,6000,0);game_online_sample(u,0,6000,0);
    game_online_frame(c,u,5000);
    if game_client_pending(c) {return 7;}
    game_online_point(u,140,0,1);
    let i=1;
    while i<=2 {
        if !game_online_frame(c,u,i*100000) || game_entity_x(game_client_local(c))!=144 {return 8;}
        i=i+1;
    }
    if game_client_pending(c)!=12 || game_entity_value(game_client_local(c)) {return 9;}
    // Transfer all 12 commands at once. The server still sets the pace.
    while game_client_output(c) {
        if !game_server_input(s,a,game_client_output(c),game_net_input_bytes()) {return 10;}
        if !game_client_sent(c) {return 11;}
    }
    i=1;
    while i<=12 {
        game_online_step(s,game_server_step(s));
        if !online_snapshot(s,c,a) || game_client_ack(c)!=i {return 12;}
        if !game_online_frame(c,u,200000) {return 13;}
        let local=game_client_local(c);
        if game_entity_value(local)!=1 || game_entity_x(local)!=144 || game_entity_yaw(local)!=6000 {return 14;}
        i=i+1;
    }
    if game_client_pending(c) || game_entity_value(game_client_find(c,b)) {return 15;}
    game_online_sample(u,8,0,0);game_online_reset(u);
    game_client_reset(c);
    if !online_snapshot(s,c,b) {return 16;}
    let x=game_entity_x(game_client_local(c));
    game_online_frame(c,u,10000000);game_online_frame(c,u,10016667);
    if game_client_pending(c)!=1 || game_entity_x(game_client_local(c))!=x {return 17;}
    return 0;
}
