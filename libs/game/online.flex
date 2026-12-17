// Optional shared game loop. The importing game supplies game_play(server,
// player, input). The server handle is zero during local prediction/replay.
// The input record and player are borrowed for this call only.
import "multiplayer.flex";
import "input.flex";
import "net/view.flex";

// For small rooms, put every nearby player and object in the same view.
// Use game_server/game_client in game_open for custom limits or an edit log.
fn game_room(host,world,players,objects) {
    if players<1 || players>256 || objects<0 || objects>256-players {return 0;}
    let total=players+objects;
    if host {return game_server(world,players,total,total,1500000000,0);}
    return game_client(world,total,0);
}
fn game_online_hz() {return 60;}
fn game_online_period() {return 3;}
// Reserve the centre for the first player. Spread later seats out on a
// grid in X/Z. Games with spawn rules can supply their own game_join.
fn gnet_seat(n) {
    if n%2 {return (n+1)/2;}
    return -(n/2);
}
fn game_online_join(s) {
    let i=0;
    while i<game_server_players(s) && game_server_slot(s,i) {i=i+1;}
    if i==game_server_players(s) {return 0;}
    return game_server_join(s,gnet_seat(i%16)*640,0,gnet_seat(i/16)*320);
}
// After game_server_step, simulate exactly the available commands. Never
// generate extra moves from a client's wall time.
fn game_online_step(s,tick) {
    let i=0;
    while i<game_server_players(s) {
        let player=game_server_slot(s,i);
        if player {
            let id=game_entity_id(player);let cmd=game_server_next(s,id);
            while cmd {
                game_play(s,player,cmd);
                cmd=game_server_next(s,id);
            }
        }
        i=i+1;
    }
    return tick;
}
fn game_online_predict(c,limit) {
    while limit>0 && game_client_next(c) {
        game_play(0,game_client_work(c),game_client_next(c));
        if !game_client_commit(c) {return 0;}
        limit=limit-1;
    }
    return 1;
}

// Local input and clock belong to one client. No module-level state.
// Clock, button edges, yaw, pitch, optional held pointer and target X/Z.
fn game_online_controls() {
    let u=gnet_zero(alloc(56),56);
    store64(u,game_clock(game_online_hz(),8));store64(u+8,game_input());return u;
}
fn game_online_reset(u) {
    game_clock_reset(load64(u));game_input_clear(load64(u+8));
    gnet_zero(u+16,40);return 1;
}
fn game_online_sample(u,buttons,yaw,pitch) {
    if !gnet_controls(buttons,yaw,pitch) {return 0;}
    game_input_sample(load64(u+8),buttons);
    store64(u+16,yaw);store64(u+24,pitch);return 1;
}
fn game_online_point(u,x,z,active) {
    if !gnet_xyz(x) || !gnet_xyz(z) {return 0;}
    store64(u+32,active);store64(u+40,x);store64(u+48,z);return 1;
}
fn gnet_actions(c,u) {
    let keys=load64(u+8);
    let buttons=game_input_held(keys)|game_input_pressed(keys);
    if load64(u+32) && !(buttons&15) {
        let p=game_client_local(c);
        let x=load64(u+40)-game_entity_x(p);let z=load64(u+48)-game_entity_z(p);
        if x>65 {buttons=buttons|8;}if x< -65 {buttons=buttons|4;}
        if z>65 {buttons=buttons|2;}if z< -65 {buttons=buttons|1;}
    }
    return buttons;
}
fn game_online_frame(c,u,now) {
    if !game_client_self(c) {return 0;}
    let due=game_advance(load64(u),now);
    // Reserve one prediction per new sample. A pointer must steer from the
    // previous tick's pose even when several ticks share a display frame.
    if !game_online_predict(c,16-due) {return 0;}
    while due && game_client_can_queue(c) {
        if !game_client_queue(c,gnet_actions(c,u),load64(u+16),load64(u+24)) {return 0;}
        if !game_online_predict(c,1) {return 0;}
        due=due-1;
    }
    return 1;
}

// Optional top-down controls. The low four bits are forward/back/left/right.
fn game_input_x(cmd) {let b=game_input_buttons(cmd);return ((b>>3)&1)-((b>>2)&1);}
fn game_input_z(cmd) {let b=game_input_buttons(cmd);return ((b>>1)&1)-(b&1);}
fn game_move_xz(p,cmd,speed,xmax,zmax) {
    if speed<0 || speed>1500000000 || xmax<0 || zmax<0 {return 0;}
    let dx=game_input_x(cmd);let dz=game_input_z(cmd);
    if dx && dz {speed=speed*707/1000;}
    let x=game_entity_x(p)+dx*speed;let z=game_entity_z(p)+dz*speed;
    if x>xmax {x=xmax;}if x< -xmax {x= -xmax;}
    if z>zmax {z=zmax;}if z< -zmax {z= -zmax;}
    return game_entity_place(p,x,game_entity_y(p),z);
}
