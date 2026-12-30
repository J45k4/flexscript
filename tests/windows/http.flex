// Exercise the public HTTP state machine against a local Winsock peer.
// The listener can queue this small GET while the client is stepping.
import "../../libs/http.flex";

fn test_http_url(listener,p) {
    store64(p,32);
    if syscall(51,listener,p+8,p,0,0,0) {return 0;}
    let port=load8(p+10)*256+load8(p+11);
    if !port {return 0;}
    let pos=p+64;
    net_copy(pos,"/ready",7);
    while port {
        pos=pos-1;store8(pos,48+port%10);port=port/10;
    }
    let prefix="http://127.0.0.1:";
    pos=pos-net_length(prefix);net_copy(pos,prefix,net_length(prefix));
    return pos;
}

fn test_http_reply(peer,buf,deadline) {
    let n=0;
    while n<4 || !net_equal(buf+n-4,"\r\n\r\n") {
        if n>=4096 {return 0;}
        let got=tcp_read(peer,buf+n,4096-n,deadline);
        if got<=0 {return 0;}
        n=n+got;store8(buf+n,0);
    }
    let line="GET /ready HTTP/1.1\r\n";
    if n<net_length(line) {return 0;}
    store8(buf+net_length(line),0);
    if !net_equal(buf,line) {return 0;}
    let reply="HTTP/1.1 200 OK\r\nContent-Length: 8\r\nConnection: close\r\n\r\nloopback";
    return tcp_write(peer,reply,net_length(reply),deadline);
}

fn test_http_get(r,listener,buf) {
    while !http_client_sending(r) {
        if http_client_step(r) {return 10;}
        syscall(24,0,0,0,0,0,0);
    }
    while http_client_sending(r) {
        if http_client_step(r) {return 11;}
    }
    let deadline=net_now()+2000;
    let peer=tcp_accept(listener,deadline);
    if peer<0 {return 12;}
    let sent=test_http_reply(peer,buf,deadline);
    if tcp_close(peer) || !sent {return 13;}
    if http_client_wait(r)!=1 || http_client_error(r) {return 14;}
    if http_client_status(r)!=200 || http_client_size(r)!=8
        || !net_equal(http_client_data(r),"loopback") {return 15;}
    return 0;
}

fn main() {
    let p=alloc(4097);
    let options=http_client_options();
    let listener=tcp_listen("127.0.0.1","0",2);
    if p<0 || !options || listener<0 {return 1;}
    store64(options,5000);store64(options+8,64);
    let url=test_http_url(listener,p);
    if !url {return 2;}
    let cancelled=http_client_start("GET",url,"",0,0,options);
    if !cancelled {return 3;}
    http_client_cancel(cancelled);
    if http_client_wait(cancelled)!= -1 || !http_client_error(cancelled) {return 4;}
    http_client_free(cancelled);
    let request=http_client_start("GET",url,"",0,0,options);
    http_client_options_free(options);
    if !request {return 5;}
    let result=test_http_get(request,listener,p);
    http_client_free(request);
    tcp_close(listener);syscall(11,p,4097,0,0,0,0);
    return result;
}
