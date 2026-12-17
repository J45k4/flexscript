// Optional synchronous Linux adapter. A render loop can instead feed
// game_client_receive directly from an incremental WebSocket codec.
import "../websocket.flex";
import "multiplayer.flex";

fn game_socket_open(client,host,service,path,tls,timeout) {
    let n=game_net_capacity(client);
    if n<125 {n=125;}
    let w=websocket_connect(host,service,path,"",timeout,n,tls);
    if w {game_client_reset(client);}
    return w;
}
fn game_socket_flush(client,w,timeout) {
    let p=game_client_output(client);
    while p {
        if !websocket_stream_send(w,2,p,game_net_input_bytes(),timeout) {return 0;}
        game_client_sent(client);p=game_client_output(client);
    }
    return 1;
}
// 1 snapshot, 2 edits, 3 ping/pong handled, 0 peer close, -1 failure.
// The caller owns w and must close it on either close or failure.
fn game_socket_receive(client,w,timeout) {
    let op=websocket_stream_receive(w,timeout);
    if op==8 || !op {return 0;}
    if op==9 || op==10 {return 3;}
    if op!=2 {return -1;}
    let kind=game_client_receive(client,websocket_data(w),websocket_size(w));
    if !kind || !game_socket_flush(client,w,timeout) {return -1;}
    return kind;
}
fn game_socket_close(client,w) {
    websocket_free(w);return game_client_reset(client);
}
