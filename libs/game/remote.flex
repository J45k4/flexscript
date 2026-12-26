// Single-player game streaming on native Linux. HTTP serves three immutable
// resources. A same-origin WebSocket carries both controls and pictures.
// Run on a trusted network only. Pairing controls access. Traffic is cleartext.
import "../../scripts/lib/host.flex";
import "../../lib/bytes.flex";
import "../websocket/handshake.flex";

global GAME_REMOTE_WINDOW=6;
global GAME_REMOTE_TIMEOUT=3000;
global GAME_REMOTE_SLOTS=8;
global GAME_REMOTE_REQUEST=8192;

// Require canonical decimal IPv4 for a specific private LAN interface.
// No resolver aliases, wildcard bind, alternate integer forms or public IPs.
fn game_remote_lan(s) {
    if !s {return 0;}
    let i=0;let at=0;let ip=0;
    while i<4 {
        let start=at;let part=0;
        while load8(s+at)>=48 && load8(s+at)<=57 {
            part=part*10+load8(s+at)-48;at=at+1;
            if part>255 || (at>start+1 && load8(s+start)==48) {return 0;}
        }
        if at==start || (i<3 && load8(s+at)!=46) || (i==3 && load8(s+at)) {return 0;}
        ip=(ip<<8)|part;at=at+1;i=i+1;
    }
    return (ip>>24)==10 || (ip>>20)==0xac1 || (ip>>16)==0xc0a8;
}

fn gr_page(host,mime,data) {
    let b=h_buffer();
    h_text(b,"HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: ");h_text(b,mime);
    h_text(b,"\r\nContent-Length: ");h_text(b,h_int(h_len(data)));
    h_text(b,"\r\nCache-Control: no-store\r\nReferrer-Policy: no-referrer\r\n");
    h_text(b,"Cross-Origin-Resource-Policy: same-origin\r\nX-Frame-Options: DENY\r\nX-Content-Type-Options: nosniff\r\n");
    h_text(b,"Content-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; media-src blob:; connect-src ws://");
    h_text(b,host);h_text(b,"; base-uri 'none'; frame-ancestors 'none'; form-action 'none'\r\n\r\n");
    return h_text(b,data);
}
// Server lifetime uses the host arena. 0 listener, 8 authority, 16 origin,
// 24 key, 32..48 responses, 56 player, 64 pollfd array, 72 header scratch,
// 80 per-connection slots, 88 max outbound payload, 96 WebSocket reply,
// 104 maximum number of unacknowledged pictures.
fn gr_slot(s,i) {return load64(s+80)+i*(GAME_REMOTE_REQUEST+24);}
fn game_remote_open(address,port,html,css,js,capacity) {
    if (!h_equal(address,"127.0.0.1") && !game_remote_lan(address)) ||
       port<0 || port>65535 || (port && port<1024) ||
       !html || !css || !js || capacity<125 || capacity>16777216 || !ws_crypto_init() {return 0;}
    let random=h_take(16);if !ws_random(random,16) {return 0;}
    let fd=tcp_listen(address,h_int(port),16);if fd<0 {return 0;}
    let addr=h_take(32);store64(addr+24,16);
    if syscall(51,fd,addr,addr+24,0,0,0) {tcp_close(fd);return 0;}
    port=load8(addr+2)*256+load8(addr+3);
    let host=h_cat3(address,":",h_int(port));let s=h_zero(h_take(112),112);
    store64(s,fd);store64(s+8,host);store64(s+16,h_cat("http://",host));store64(s+24,h_hex(random,16));
    store64(s+32,gr_page(host,"text/html; charset=utf-8",html));
    store64(s+40,gr_page(host,"text/css; charset=utf-8",css));
    store64(s+48,gr_page(host,"text/javascript; charset=utf-8",js));
    store64(s+64,h_take((GAME_REMOTE_SLOTS+2)*8));store64(s+72,h_take(2*GAME_REMOTE_REQUEST+4096));
    store64(s+80,h_take((GAME_REMOTE_REQUEST+24)*GAME_REMOTE_SLOTS));
    store64(s+88,capacity);store64(s+96,h_take(512));store64(s+104,GAME_REMOTE_WINDOW);
    let i=0;while i<GAME_REMOTE_SLOTS {store64(gr_slot(s,i),-1);i=i+1;}
    return s;
}
// Set before accepting a player. A/V players need enough samples to start
// their audio clocks before they can acknowledge the first video pictures.
fn game_remote_window(s,n) {
    if !s || load64(s+56) || n<1 || n>32 {return 0;}
    store64(s+104,n);return n;
}
fn game_remote_capacity(s) {return load64(s+104);}
// The fragment is stripped before the initial HTTP request. Never serve
// the key as part of a resource or return it as the selected subprotocol.
fn game_remote_url(s) {return h_cat3(load64(s+16),"/#",load64(s+24));}
fn gr_paired(protocol,key) {
    if !protocol || !h_starts(protocol,"flex-play-v1,") {return 0;}
    let p=protocol+13;while load8(p)==32 || load8(p)==9 {p=p+1;}
    if !h_starts(p,"pair.") || h_len(p+5)!=32 {return 0;}
    let diff=0;let i=0;
    while i<32 {diff=diff|(load8(p+5+i)^load8(key+i));i=i+1;}
    return !diff;
}
fn gr_deny(fd,status) {
    let reply="HTTP/1.1 403 Forbidden\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";
    if status==400 {reply="HTTP/1.1 400 Bad Request\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";}
    if status==404 {reply="HTTP/1.1 404 Not Found\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";}
    if status==409 {reply="HTTP/1.1 409 Conflict\r\nConnection: close\r\nContent-Length: 0\r\n\r\n";}
    tcp_write(fd,reply,h_len(reply),net_now()+50);return 0;
}
// Player 0 fd, 8 input codec (small even if video packets are large),
// 16 output codec, 24 input sequence, 32 presented, 40 sent, 48 ack deadline,
// 56/64 signed axes, 72 held, 80 pending presses, 88 last input, 96 scratch.
fn game_remote_leave(s) {
    let p=load64(s+56);if !p {return 0;}
    store64(s+56,0);tcp_close(load64(p));websocket_free(load64(p+8));websocket_free(load64(p+16));
    syscall(11,p,256,0,0,0,0);return 0;
}
fn game_remote_close(s) {
    if !s {return 0;}
    game_remote_leave(s);tcp_close(load64(s));let i=0;
    while i<GAME_REMOTE_SLOTS {h_close(load64(gr_slot(s,i)));i=i+1;}
    return 0;
}
fn gr_route(s,fd,request,n) {
    let headers=ws_headers(request,n,load64(s+72));
    if !headers || ws_header(headers,"Transfer-Encoding") || ws_header(headers,"Content-Length") ||
       load64(headers+24) {return gr_deny(fd,400);}
    let origin=ws_header(headers,"Origin");
    if !h_equal(ws_header(headers,"Host"),load64(s+8)) || load64(headers+24) ||
       (origin && !h_equal(origin,load64(s+16))) {return gr_deny(fd,403);}
    let route=load64(headers);let page=0;
    if h_equal(route,"GET / HTTP/1.1") {page=load64(s+32);}
    else if h_equal(route,"GET /remote.css HTTP/1.1") {page=load64(s+40);}
    else if h_equal(route,"GET /remote.js HTTP/1.1") {page=load64(s+48);}
    if page {tcp_write(fd,h_data(page),h_size(page),net_now()+50);return 0;}
    if !h_equal(route,"GET /play HTTP/1.1") {return gr_deny(fd,404);}
    if !origin || !gr_paired(ws_header(headers,"Sec-WebSocket-Protocol"),load64(s+24)) ||
       load64(headers+24) {return gr_deny(fd,403);}
    if load64(s+56) {return gr_deny(fd,409);}
    let reply=load64(s+96);let size=websocket_server_upgrade(request,n,reply,512);
    if size<=0 {return gr_deny(fd,400);}
    let selected="Sec-WebSocket-Protocol: flex-play-v1\r\n\r\n";
    size=ws_emit(reply,size-2,selected,h_len(selected),512);
    if size<=0 {return 0;}
    let p=alloc(256);if p<=0 {return 0;}
    store64(p,fd);store64(p+8,websocket_new(1,125));store64(p+16,websocket_new(1,load64(s+88)));
    if !load64(p+8) || !load64(p+16) || !tcp_write(fd,reply,size,net_now()+100) {
        websocket_free(load64(p+8));websocket_free(load64(p+16));syscall(11,p,256,0,0,0,0);return 0;
    }
    store64(p+48,net_now()+GAME_REMOTE_TIMEOUT);store64(s+56,p);return 1;
}
// One nonblocking read per slot per poll. A half-sent HTTP header cannot
// block a running game or indefinitely reserve one of the bounded slots.
fn gr_http(s,slot,ready,now) {
    let fd=load64(slot);if fd<0 {return 0;}
    if now<load64(slot+8) {
        if !ready {return 0;}
        let used=load64(slot+16);let data=slot+24;
        let n=syscall(0,fd,data+used,GAME_REMOTE_REQUEST-used,0,0,0);
        if n==-4 || n==-11 {return 0;}
        if n>0 {
            used=used+n;store64(slot+16,used);
            let end=websocket_header_size(data,used);
            if !end && used<GAME_REMOTE_REQUEST {return 0;}
            if end!=used {gr_deny(fd,400);}
            else if gr_route(s,fd,data,used) {store64(slot,-1);return 1;}
        }
    }
    tcp_close(fd);store64(slot,-1);return 0;
}
fn gr_accept(s,now) {
    let fd=syscall(288,load64(s),0,0,0x80800,0,0);
    if fd<0 {return 0;}
    let i=0;
    while i<GAME_REMOTE_SLOTS {
        let slot=gr_slot(s,i);
        if load64(slot)<0 {
            store64(slot,fd);store64(slot+8,now+2000);store64(slot+16,0);
            let one=load64(s+96);store64(one,1);syscall(54,fd,6,1,one,4,0); // TCP_NODELAY
            return 1;
        }
        i=i+1;
    }
    tcp_close(fd);return 0;
}
fn gr_send(p,w,op,data,n) {
    return websocket_frame(w,op,data,n) &&
        tcp_write(load64(p),websocket_output(w),websocket_output_size(w),net_now()+250);
}
// Reliable ordered 12-byte input. LE u32 sequence, LE u32 last displayed
// frame, i8 x/y percentages, held buttons, one-shot presses. Never trust a
// client time delta, simulation position, button index or frame number.
fn gr_controls(p,data,n,now,held,press) {
    if n!=12 {return 0;}
    let seq=bytes_load32(data);let frame=bytes_load32(data+4);
    let x=load8(data+8);let y=load8(data+9);let buttons=load8(data+10);let actions=load8(data+11);
    if x>=128 {x=x-256;}if y>=128 {y=y-256;}
    if seq!=load64(p+24)+1 || frame<load64(p+32) || frame>load64(p+40) ||
       x< -100 || x>100 || y< -100 || y>100 || (buttons&held)!=buttons || (actions&press)!=actions {return 0;}
    if frame>load64(p+32) {store64(p+48,now+GAME_REMOTE_TIMEOUT);}
    store64(p+24,seq);store64(p+32,frame);store64(p+56,x);store64(p+64,y);
    store64(p+72,buttons);store64(p+80,load64(p+80)|actions);store64(p+88,now);return 1;
}
fn gr_read(p,now,held,press) {
    let w=load64(p+8);let batch=0;
    while batch<16 {
        let n=syscall(0,load64(p),p+96,websocket_input_capacity(w),0,0,0);
        if n==-11 || n==-4 {return 1;}
        if n<=0 || websocket_feed(w,p+96,n)!=n {return 0;}
        let op=websocket_next(w);
        while op {
            if op<0 {return 0;}
            let data=websocket_data(w);let size=websocket_size(w);
            if op==8 {gr_send(p,w,8,data,size);return 0;}
            if op==9 {if !gr_send(p,w,10,data,size) {return 0;}}
            else if op!=10 && (op!=2 || !gr_controls(p,data,size,now,held,press)) {
                store8(p+96,3);store8(p+97,240);gr_send(p,w,8,p+96,2);return 0; // 1008
            }
            op=websocket_next(w);
        }
        batch=batch+1;
    }
    return 0; // Flood. Do not spend the render loop draining stale controls.
}
fn gr_poll(s,ms,held,press) {
    let fds=load64(s+64);let p=load64(s+56);let i=0;
    store64(fds,load64(s)|(1<<32));store64(fds+8,0xffffffff);
    if p {store64(fds+8,load64(p)|(1<<32));}
    while i<GAME_REMOTE_SLOTS {
        store64(fds+16+8*i,(load64(gr_slot(s,i))&0xffffffff)|(1<<32));i=i+1;
    }
    let n=syscall(7,fds,GAME_REMOTE_SLOTS+2,ms,0,0,0);
    if n<0 {return n==-4;}
    let now=net_now();
    if p && (load64(fds+8)>>48) && !gr_read(p,now,held,press) {return 0;}
    i=0;
    while i<GAME_REMOTE_SLOTS {
        gr_http(s,gr_slot(s,i),load64(fds+16+8*i)>>48,now);i=i+1;
    }
    if load64(fds)>>48 {gr_accept(s,now);}
    return 1;
}
fn game_remote_accept(s) {
    while !load64(s+56) {if !gr_poll(s,1000,0,0) {return 0;}}
    return load64(s+56);
}
// Wait for the next presentation slot while collecting input and serving
// HTTP. Only display acknowledgments release space for more pictures.
fn game_remote_ready(s,deadline,held,press) {
    let p=load64(s+56);if !p {return 0;}
    while 1 {
        let now=net_now();let ms=deadline-now;
        if now>=load64(p+48) {return 0;}
        if ms<0 {ms=0;}
        if load64(p+40)-load64(p+32)>=game_remote_capacity(s) || ms>load64(p+48)-now {ms=load64(p+48)-now;}
        if !gr_poll(s,ms,held,press) {return 0;}
        now=net_now();if now>=load64(p+48) {return 0;}
        if now>=deadline && load64(p+40)-load64(p+32)<game_remote_capacity(s) {
            if now-load64(p+88)>500 {store64(p+56,0);store64(p+64,0);store64(p+72,0);store64(p+80,0);}
            return 1;
        }
    }
    return 0;
}
fn game_remote_x(p) {return load64(p+56);}
fn game_remote_y(p) {return load64(p+64);}
fn game_remote_buttons(p) {return load64(p+72);}
fn game_remote_pressed(p) {let actions=load64(p+80);store64(p+80,0);return actions;}
fn game_remote_sequence(p) {return load64(p+24);}
fn game_remote_frames(p) {return load64(p+40);}
fn game_remote_send(p,data,n,picture) {
    if !n || !gr_send(p,load64(p+16),2,data,n) {return 0;}
    if picture {store64(p+40,game_remote_frames(p)+1);}
    return 1;
}
