import "kex.flex";
import "hosts.flex";

// Both fd constructors consume the socket on every outcome. The client
// authenticates the exchange signature first. Login remains disabled until
// the application verifies the server's identity against independent trust.
fn st_start(s) {
    if !s {return 0;}
    store64(s+56,st_deadline(s));
    if !st_identify(s) || !kx_run(s,0) {return ssh_close(s);}
    store64(s+56,0);store64(s+32,1);
    return s;
}
fn ssh_client_fd_options(fd,host,port,timeout_ms,kex_names,host_names,compress) {
    let s=st_new(fd,0,timeout_ms);if !s {return 0;}
    let n=sw_len(host);
    if n<1 || n>255 || port<1 || port>65535 {return ssh_close(s);}
    // Brackets delimit an IPv6 literal on input. known_hosts constructs
    // its own [host]:port form and must receive the bare address.
    if n>=4 && load8(host)==91 && load8(host+n-1)==93 {
        if !snd_ipv6(host+1,n-2,st_raw(s)) {return ssh_close(s);}
        host=host+1;n=n-2;
    }
    if (compress!=0 && compress!=1) || !kx_policy(st_kex_list(s),128,kex_names,1)
        || !kx_policy(st_host_list(s),512,host_names,2) {return ssh_close(s);}
    store64(s+304,compress);
    cr_copy(s+640,host,n);store64(s+96,port);
    return st_start(s);
}
fn ssh_client_fd(fd,host,port,timeout_ms) {
    return ssh_client_fd_options(fd,host,port,timeout_ms,0,0,0);
}
fn ssh_connect(host,port,timeout_ms) {
    if timeout_ms<=0 || timeout_ms>2147483647 {return 0;}
    let fd=ssh_tcp_connect(host,port,timeout_ms);
    return ssh_client_fd(fd,host,port,timeout_ms);
}
fn ssh_server_fd(fd,seed,timeout_ms) {
    let s=st_new(fd,1,timeout_ms);if !s {return 0;}
    if !crypto_ed25519_public(seed,st_pub(s)) {return ssh_close(s);}
    cr_copy(st_seed(s),seed,32);
    return st_start(s);
}
fn st_untrusted(s) {return st_live(s) && !st_server(s) && load64(s+32)==1;}
fn st_mark_trusted(s,match) {
    if !st_untrusted(s) || match!=1 {return 0;}
    store64(s+32,2);return 1;
}
fn st_trust(s,match) {
    if st_mark_trusted(s,match) {return 1;}
    return st_fail(s,"SSH server identity verification failed");
}
fn ssh_verify_key(s,pub) {
    if !st_untrusted(s) {return 0;}
    return st_trust(s,st_host_id(s)==1 && crypto_equal(st_pub(s),pub,32));
}
fn ssh_verify_host(s,path) {
    if !st_untrusted(s) {return 0;}
    return st_trust(s,ssh_known_host_blob(path,s+640,load64(s+96),st_host_blob(s),st_host_len(s)));
}
fn ssh_connect_known(host,port,path,timeout_ms) {
    if path<=0 {return 0;}
    let s=ssh_connect(host,port,timeout_ms);
    if !ssh_verify_host(s,path) {return ssh_close(s);}
    return s;
}
fn ssh_connect_pinned(host,port,pub,timeout_ms) {
    if !cr_span(pub,32) || timeout_ms<=0 || timeout_ms>2147483647 {return 0;}
    let fd=ssh_tcp_connect(host,port,timeout_ms);
    let s=ssh_client_fd_options(fd,host,port,timeout_ms,0,"ssh-ed25519",0);
    if !ssh_verify_key(s,pub) {return ssh_close(s);}
    return s;
}
fn ssh_authenticated(s) {return st_live(s) && load64(s+32)==3;}

// An application can request an earlier rekey, never increase the built-in
// limits. Check before sending and after receiving, including one-way flows.
fn ssh_set_rekey_limit(s,bytes) {
    if !st_live(s) || bytes<16384 || bytes>1073741824 {return 0;}
    store64(s+64,bytes);return 1;
}
// A peer may disconnect immediately after the last channel CLOSE exchange.
// A closing selection must never block rekey for other registered channels.
// Peer-initiated KEXINITs still go through st_event during this interval.
fn st_closing(s) {
    let q=load64(s+112);
    if !q || !load64(q+88) {return 0;}
    let i=0;
    while i<sc_limit() {
        let other=load64(sc_table(s)+i*8);
        if other && other!=q {return 0;}
        i=i+1;
    }
    return 1;
}
fn ssh_rekey(s) {
    if !ssh_authenticated(s) || ssh_channel_queued(s) || st_closing(s) {return 0;}
    return kx_run(s,0);
}
fn st_due(d,limit) {
    if load64(d+32)>=limit || load64(d+40)>=8388608 {return 1;}
    if load64(d+56)==3 {return load64(d+48)>=0xffff0000;}
    return cr_load32be(d+20)==0xffffffff && cr_load32be(d+24)>=0xffff0000;
}
fn st_maintain(s) {
    if !st_live(s) {return 0;}
    if !ssh_authenticated(s) || ssh_channel_queued(s) || st_closing(s) {return 1;}
    let limit=load64(s+64);
    if st_due(st_tx(s),limit) || st_due(st_rx(s),limit) || sn_now()-load64(s+72)>=3600000 {
        return kx_run(s,0);
    }
    return 1;
}
fn st_message(s,c) {
    if !sw_ok(c) || sw_size(c)<1 {return st_fail(s,"Invalid SSH message size");}
    return st_maintain(s) && st_send(s,st_out(s),sw_size(c));
}
// A positive result is a payload in st_in(s). -1 is a fully handled
// transport event. A polling caller must be allowed to return to its loop
// after e.g. a peer-initiated rekey with no following application packet.
fn st_event(s) {
    if !st_live(s) {return 0;}
    if st_deferred(s) {return st_pop(s);}
    let n=st_read(s);if !n {return 0;}
    let type=load8(st_in(s));
    if type==20 {
        if !kx_run(s,n) {return 0;}
        return -1;
    }
    if kx_skip(type) {return -1;}
    if type<50 && type!=5 && type!=6 {return st_fail(s,"Unexpected SSH transport message");}
    return n;
}
fn st_receive(s) {
    let n=st_event(s);
    while n<0 {n=st_event(s);}
    return n;
}
