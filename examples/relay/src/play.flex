// Relay is one small game on the public engine API. Both sides run game_play().
// Only the authority can light beacons, score and start the next circuit.
import "../../../libs/game.flex";
import "../../../libs/game/online.flex";

global relay_end=0;
global relay_lit=0;
global relay_last=0;
global relay_seen=0;
global relay_path=0;
global relay_count=0;

fn relay_world() {return 2026121701;}
fn relay_x(i) {
    if i==0 {return 3350;}if i==1 {return 4940;}
    if i==2 {return 1450;}if i==3 {return -1750;}
    if i==4 {return -4820;}if i==5 {return -3130;}
    if i==6 {return -810;}return 3940;
}
fn relay_z(i) {
    if i==0 {return 0;}if i==1 {return -2050;}
    if i==2 {return -1590;}if i==3 {return -2220;}
    if i==4 {return -700;}if i==5 {return 1830;}
    if i==6 {return 1320;}return 2050;
}
fn relay_fly(e,cmd) {
    let keys=game_input_buttons(cmd);
    let dx=game_input_x(cmd);let dz=game_input_z(cmd);
    let cooldown=game_entity_flags(e)&255;
    if cooldown {cooldown=cooldown-1;}
    if keys&16 && !(game_entity_flags(e)&256) && !cooldown && (dx || dz) {cooldown=60;}
    let speed=68;
    if cooldown>51 {speed=178;}
    if dx || dz {
        let angle=dx*90000;
        if dz<0 {angle=dx*45000;}
        if dz>0 {angle=180000-dx*45000;}
        game_entity_look(e,angle,0);
    }
    game_move_xz(e,cmd,speed,5620,2800);
    return game_entity_state(e,cooldown+((keys&16)<<4),game_entity_value(e));
}
fn game_open(host) {
    if !host {
        relay_path=alloc(8*8);
        return game_client(relay_world(),16,4096);
    }
    relay_lit=0;relay_end=0;
    let s=game_server(relay_world(),8,16,16,20000,4096);
    game_server_buttons(s,31);
    let i=0;
    while i<8 {
        let id=game_server_spawn(s,2,relay_x(i),0,relay_z(i));
        game_entity_state(game_server_entity(s,id),0,i);
        i=i+1;
    }
    return s;
}
fn relay_spawn_x(slot) {return -(slot%4)*630;}
fn relay_spawn_z(slot) {return (slot/4)*630;}
fn game_join(s) {
    let slot=0;
    while slot<8 && game_server_slot(s,slot) {slot=slot+1;}
    if slot==8 {return 0;}
    return game_server_join(s,relay_spawn_x(slot),0,relay_spawn_z(slot));
}
fn relay_claim(s,e,tick) {
    let i=0;
    while i<8 {
        let node=game_server_slot(s,8+i);
        let x=game_entity_x(e)-game_entity_x(node);let z=game_entity_z(e)-game_entity_z(node);
        if !game_entity_flags(node) && x*x+z*z<=390*390 {
            let id=game_entity_id(e);
            if game_server_edit(s,1,i,id,tick,0) {
                game_entity_state(node,id,i);relay_lit=relay_lit+1;
                game_entity_state(e,game_entity_flags(e),game_entity_value(e)+1);
                if relay_lit==8 {relay_end=tick+240;}
            }
        }
        i=i+1;
    }
    return 0;
}
fn game_tick(s,tick) {
    if relay_end && tick>=relay_end && game_server_edit(s,2,0,0,tick,0) {
        let n=0;while n<8 {game_entity_state(game_server_slot(s,8+n),0,n);n=n+1;}
        // Launch a new circuit from the grid. A pilot who ends the last
        // circuit on a beacon should not collect that point again at rest.
        n=0;
        while n<game_server_players(s) {
            let pilot=game_server_slot(s,n);
            if pilot {
                game_entity_place(pilot,relay_spawn_x(n),0,relay_spawn_z(n));
                game_entity_look(pilot,0,0);
                game_entity_state(pilot,0,game_entity_value(pilot));
            }
            n=n+1;
        }
        relay_lit=0;relay_end=0;
    }
    return 1;
}
fn game_play(server,player,cmd) {
    relay_fly(player,cmd);
    if server {relay_claim(server,player,game_net_tick(server));}
    return 1;
}

// The edit journal gives the order of the lights along the route.
fn game_reset(c) {
    relay_last=0;relay_seen=0;relay_count=0;return 0;
}
fn game_received(c,kind,now) {
    if kind==1 {relay_last=now;}
    while relay_seen<game_net_revision(c) {
        relay_seen=relay_seen+1;let edit=game_net_edit(c,relay_seen);
        if game_edit_kind(edit)==2 {relay_count=0;}
        else if relay_count<8 {
            let i=game_edit_word(edit,0);
            if i>=0 && i<8 {store64(relay_path+relay_count*8,i);relay_count=relay_count+1;}
        }
    }
    return 0;
}
