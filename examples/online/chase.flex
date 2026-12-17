// Chase the gold star. The first pilot to touch it scores a point.
import "game/online.flex";

fn game_open(host) {
    let room=game_room(host,73,8,1);
    if host {game_server_spawn(room,2,3500,0,0);}
    return room;
}
fn game_play(server,player,cmd) {
    game_move_xz(player,cmd,72,5620,2800);
    if server {
        let star=game_server_slot(server,game_server_players(server));
        let x=game_entity_x(player)-game_entity_x(star);
        let z=game_entity_z(player)-game_entity_z(star);
        if x*x+z*z<320*320 {
            let n=game_entity_value(star)+1;
            game_entity_state(player,0,game_entity_value(player)+1);
            game_entity_place(star,(n*4391+8500)%10000-5000,0,(n*2579+2100)%4200-2100);
            game_entity_state(star,0,n);
        }
    }
    return 1;
}
fn main() {return 0;}
