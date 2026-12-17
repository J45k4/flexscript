// A native Linux client joins the same room as the Wasm test client.
import "../../examples/relay/src/play.flex";
import "../../libs/game/socket.flex";
import "../../scripts/lib/host.flex";
fn peer_read(c,w) {
    let kind=game_socket_receive(c,w,3000);
    h_assert(kind>0,"native peer lost the game stream");
    if kind<3 {game_received(c,kind,0);game_online_predict(c,16);}
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2,"expected loopback port");
    let c=game_open(0);
    let w=game_socket_open(c,"127.0.0.1",load64(argv+8),"/game",0,3000);
    h_assert(w,"native WebSocket upgrade");
    while !game_client_self(c) {peer_read(c,w);}
    h_assert(game_client_self(c)==10 && game_client_count(c)==10,"separate native player and Wasm player");
    let other=game_client_find(c,9);
    h_assert(other && game_entity_x(other)==3400 && game_entity_value(other)==1,"Wasm player moved and scored");
    let edit=game_net_edit(c,1);
    h_assert(edit && game_edit_kind(edit)==1 && game_edit_word(edit,0)==0 && game_edit_word(edit,1)==9,"late join receives the circuit");
    // More than one send window. The adapter pumps the rest as acks arrive.
    let i=0;
    while i<25 {i=i+1;h_assert(game_client_queue(c,1,0,0)==i,"queue native input");}
    h_assert(game_online_predict(c,25) && game_entity_z(game_client_local(c))== -1700,"predict native movement");
    h_assert(game_socket_flush(c,w,3000),"send native input");
    while game_client_ack(c)<25 {peer_read(c,w);}
    let me=game_client_entity(c,0);
    h_assert(game_entity_x(me)== -630 && game_entity_z(me)== -1700 && !game_client_pending(c),"native movement confirmed");
    // Leave time for the other recipient to observe our last authoritative pose.
    let tick=game_net_tick(c);
    while game_net_tick(c)==tick {peer_read(c,w);}
    game_socket_close(c,w);
    h_assert(!game_client_self(c) && !game_net_revision(c),"native replica reset");
    return 0;
}
