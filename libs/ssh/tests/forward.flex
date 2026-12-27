import "../forward.flex";

fn sfr_test_policy(w) {
    if !sfr_options(0,1,1) || !sfr_options(2147483647,65535,2147483647)
        || sfr_options(-1,1,1) || sfr_options(4294967296,1,1)
        || sfr_options(0,0,1) || sfr_options(0,65536,1)
        || sfr_options(0,1,0) || sfr_options(0,1,2147483648) {return 2;}
    if ssh_forward_once(0,0,"localhost",80,100) || sfr_host(0) || sfr_host("")
        || sfr_host("bad host") || sfr_host("bad\n") || !sfr_host("::1") {return 3;}
    cr_fill(w,97,256);
    if sfr_host(w) {return 4;}
    store8(w+255,0);if !sfr_host(w) {return 5;}

    // Test rejection with synthetic sockaddr bytes. Never bind a wildcard.
    cr_clear16(w);store8(w,2);store8(w+2,0x12);store8(w+3,0x34);
    if sfr_loopback_port(w,16) {return 6;}
    store8(w+4,192);store8(w+6,2);store8(w+7,1);
    if sfr_loopback_port(w,16) {return 7;}
    store8(w+4,127);
    if sfr_loopback_port(w,16)!=4660 || sfr_loopback_port(w,15)
        || sfr_loopback_port(w,28) || sfr_loopback_port(w,-1) {return 8;}
    store8(w+1,1);if sfr_loopback_port(w,16) {return 9;}
    store8(w+1,0);store8(w,10);if sfr_loopback_port(w,16) {return 10;}
    store8(w,2);store8(w+2,0);store8(w+3,0);
    if sfr_loopback_port(w,16) {return 11;}
    // Round-trip every possible octet, checking the 16-byte output extent.
    let i=0;
    while i<256 {
        cr_fill(w+5,i,3);cr_fill(w+16,170,17);
        let n=sfr_origin(w,w+16);
        if n<9 || n>15 || load8(w+16+n) || load8(w+32)!=170
            || !snd_ipv4(w+16,n,w+40) || !crypto_equal(w+40,w+4,4) {return 12;}
        i=i+1;
    }
    return 0;
}

fn sfr_test_buffers(q) {
    cr_clear16(q);
    if sfr_stage(q,-4) || sfr_stage(q,-11) || sfr_stage(q,-32)!= -1
        || sfr_stage(q,32769)!= -1 || sfr_stage(q,0)!=2 {return 13;}
    if sfr_stage(q,32768)!=1 || sfr_stage(q,0)!= -1 || sfr_stage(q,1)!= -1
        || sfr_advance(q,0)!= -1 || sfr_advance(q,32769)!= -1
        || sfr_advance(q,-4) || sfr_advance(q,-11) || sfr_advance(q,-32)!= -1
        || load64(q)!=0 || load64(q+8)!=32768 {return 14;}
    if sfr_packet(32768,0) || sfr_packet(32768,500)!=500 || sfr_packet(3,32768)!=3
        || sfr_advance(q,500)!=1 || load64(q)!=500 || load64(q+8)!=32268
        || sfr_advance(q,32268)!=1 || sfr_stage(q,1)!=1 || load64(q)!=0 {return 15;}
    if sfr_events(0,0,0,0)!=1 || sfr_events(0,0,0,1)!=5 || sfr_events(1,0,0,0)
        || sfr_events(0,0,1,0) || sfr_events(0,1,0,1)!=4 || sfr_events(0,0,1,1)!=4 {return 16;}
    return 0;
}

// Use only numeric loopback endpoints. The client closes its send half
// first. The accepted side receives the FIN and can still send a reply.
fn sfr_test_stream(client,fd,port,w) {
    if sfr_listener(client,w) || sfr_listener(fd,w) || sfr_endpoint(fd,0,w)!=port
        || sfr_endpoint(fd,1,w)!=ssh_tcp_port(client) || sfr_origin(w,w+24)!=9
        || !sw_eq(w+24,9,"127.0.0.1") {return 20;}
    let q=w+64;cr_clear16(q);
    if sfr_recv(fd,q)!=0 || sfr_wait(w,fd,1,-1,5)!= -1 {return 21;}
    let end=sn_now()+2000;
    if !sn_write(client,"x",1,end) || syscall(48,client,1,0,0,0,0)
        || sfr_wait(w,client,0,fd,1000)!=1 || sfr_recv(fd,q)!=1
        || load64(q+8)!=1 || load8(q+16)!=120 || sfr_recv(fd,q)!= -1 {return 22;}
    if sfr_advance(q,1)!=1 || !sn_wait(fd,1,end) || sfr_recv(fd,q)!=2 {return 23;}
    let i=0;
    while i<32768 {store8(q+16+i,i);i=i+1;}
    if sfr_stage(q,32768)!=1 {return 24;}
    while load64(q+8) {
        if !sn_wait(fd,4,end) || sfr_send(fd,q)<0 {return 25;}
    }
    if syscall(48,fd,1,0,0,0,0) {return 26;}
    let out=q+32784;
    if !sn_exact(client,out,32768,end,w) || !crypto_equal(q+16,out,32768)
        || sn_read(client,out,1,end)!=0 {return 27;}
    // EPIPE must leave the unsent byte intact and never raise SIGPIPE.
    if sfr_stage(q,1)!=1 || sfr_send(fd,q)!= -1 || load64(q+8)!=1 {return 28;}
    return 0;
}
fn sfr_test_connection(listener,port,w) {
    let client=ssh_tcp_connect("127.0.0.1",port,2000);
    if client<0 {return 18;}
    let fd=ssh_tcp_accept(listener,2000);let rc=19;
    if fd>=0 {
        rc=sfr_test_stream(client,fd,port,w);
        sn_close(fd);
    }
    sn_close(client);
    return rc;
}
fn sfr_test_loopback(w) {
    let listener=ssh_tcp_listen(0,2);
    if listener<0 {return 17;}
    let port=ssh_tcp_port(listener);let rc=29;
    if port>0 && sfr_listener(listener,w) && !sfr_listener(listener+4294967296,w)
        && ssh_tcp_accept(listener,5)<0 {
        rc=sfr_test_connection(listener,port,w);
        if !rc {rc=sfr_test_connection(listener,port,w);}
        if !rc && (!sfr_listener(listener,w) || ssh_tcp_port(listener)!=port) {rc=30;}
    }
    sn_close(listener);
    return rc;
}

// A disposable authenticated peer checks the wire request and replies with
// fixed bytes. It never dials the requested service or runs any command.
fn sfr_test_record(s,type) {
    let n=st_receive(s);
    if !n || load8(st_in(s))!=type {return 0;}
    return st_reader(s,n);
}
fn sfr_test_open(s,client,accept) {
    let c=sfr_test_record(s,90);
    if !c || !sw_match(c,"direct-tcpip") {return -1;}
    let id=sw_get32(c);
    if sw_get32(c)<98309 || sw_get32(c)<16384 || !sw_match(c,"localhost")
        || sw_get32(c)!=12345 || !sw_match(c,"127.0.0.1")
        || sw_get32(c)!=ssh_tcp_port(client) || sw_left(c)!=0 {return -1;}
    if !accept {
        c=st_writer(s,92);
        sw_word(c,id);sw_word(c,1);sw_text(c,"denied");sw_text(c,"");
        if !st_message(s,c) {return -1;}
        return id;
    }
    // No initial credit. Subsequent four-byte windows must each be split
    // over at least two packets even if the whole request arrived at once.
    c=st_writer(s,91);
    sw_word(c,id);sw_word(c,17);sw_word(c,0);sw_word(c,3);
    if !st_message(s,c) {return -1;}
    return id;
}
fn sfr_test_response(s,client,id,p) {
    let c=st_writer(s,94);sw_word(c,id);sw_text(c,"reply");
    if !st_message(s,c) {return 0;}
    c=st_writer(s,96);sw_word(c,id);
    let end=sn_now()+5000;
    return st_message(s,c) && sn_exact(client,p,5,end,p+8)
        && crypto_equal(p,"reply",5) && sn_read(client,p,1,end)==0;
}
// Queue more than the small TCP socket buffers, but less than one SSH
// window adjustment threshold. Defer the local read until the upload has
// completed, forcing the relay to process credit with a blocked download.
fn sfr_test_bulk(s,client,id,p,writing) {
    let end=sn_now()+5000;
    let i=0;
    while i<6 {
        let j=0;
        while j<16384 {store8(p+j,i+j);j=j+1;}
        if writing {
            let c=st_writer(s,94);sw_word(c,id);sw_string(c,p,16384);
            if !st_message(s,c) {return 0;}
        }else if !sn_exact(client,p+16384,16384,end,p+32768)
            || !crypto_equal(p,p+16384,16384) {return 0;}
        i=i+1;
    }
    return 1;
}
fn sfr_test_exchange(s,client,remote_first,p) {
    let id=sfr_test_open(s,client,1);
    if id<0 {return 31;}
    if remote_first && !sfr_test_response(s,client,id,p) {return 32;}
    if !remote_first && !sfr_test_bulk(s,client,id,p,1) {return 54;}
    let data="request!";
    if !sn_write(client,data,8,sn_now()+5000) || syscall(48,client,1,0,0,0,0) {return 33;}
    let used=0;let credit=0;
    while used<8 {
        if !credit {
            let grant=st_writer(s,93);sw_word(grant,id);sw_word(grant,4);
            if !st_message(s,grant) {return 34;}
            credit=4;
        }
        let packet=sfr_test_record(s,94);
        if !packet || sw_get32(packet)!=17 {return 35;}
        let buf=sw_field(packet);let n=sw_length(packet);
        if !buf || sw_left(packet)!=0 || n<1 || n>3 || n>credit
            || !crypto_equal(buf,data+used,n) {return 36;}
        used=used+n;credit=credit-n;
    }
    let c=sfr_test_record(s,96);
    if !c || sw_get32(c)!=17 || sw_left(c)!=0 {return 37;}
    if !remote_first && !sfr_test_bulk(s,client,id,p,0) {return 55;}
    if !remote_first && !sfr_test_response(s,client,id,p) {return 38;}
    c=st_writer(s,97);sw_word(c,id);if !st_message(s,c) {return 39;}
    c=sfr_test_record(s,97);
    if !c || sw_get32(c)!=17 || sw_left(c)!=0 {return 40;}
    return 0;
}
fn sfr_test_failures(s,denied,idle,p) {
    if sfr_test_open(s,denied,0)<0 || sn_read(denied,p,1,sn_now()+5000)!=0 {return 50;}
    let id=sfr_test_open(s,idle,1);
    if id<0 {return 51;}
    // Neither endpoint sends data. Timeout closes just this channel.
    let c=sfr_test_record(s,97);
    if !c || sw_get32(c)!=17 || sw_left(c)!=0 {return 52;}
    c=st_writer(s,97);sw_word(c,id);
    if !st_message(s,c) || sn_read(idle,p,1,sn_now()+5000)!=0 {return 53;}
    return 0;
}
fn sfr_test_forwarder(fd,listener,port,w) {
    let s=ssh_client_fd(fd,"127.0.0.1",port,5000);
    if !s {return 41;}
    // A pre-auth call must leave the first queued client untouched.
    let ok=!ssh_forward_once(s,listener,"localhost",12345,100)
        && ssh_verify_key(s,w+64) && ssh_auth_seed(s,"test",w+32)
        && !ssh_forward_once(s,listener,"localhost",12345,5000)
        && !ssh_forward_once(s,listener,"localhost",12345,50)
        && ssh_forward_once(s,listener,"localhost",12345,5000)
        && ssh_forward_once(s,listener,"localhost",12345,5000)
        && !ssh_forward_once(s,listener,"localhost",12345,5)
        && ssh_tcp_port(listener)==port && ssh_authenticated(s);
    ssh_close(s);
    if !ok {return 42;}
    return 0;
}
fn sfr_test_authenticated(w) {
    if !crypto_random(w,64) || !crypto_ed25519_public(w,w+64)
        || !crypto_ed25519_public(w+32,w+96) {return 43;}
    let listener=ssh_tcp_listen(0,8);let port=ssh_tcp_port(listener);
    if port<=0 {return 44;}
    // Establish the SSH transport, then queue four distinct local clients.
    let transport=ssh_tcp_connect("127.0.0.1",port,2000);
    let server=ssh_tcp_accept(listener,2000);
    // The local TCP connections inherit SO_SNDBUF from the listener.
    store64(w+128,8192);
    if syscall(54,listener,1,7,w+128,4,0) {return 56;}
    let denied=ssh_tcp_connect("127.0.0.1",port,2000);
    let idle=ssh_tcp_connect("127.0.0.1",port,2000);
    let a=ssh_tcp_connect("127.0.0.1",port,2000);
    let b=ssh_tcp_connect("127.0.0.1",port,2000);
    if transport<0 || server<0 || denied<0 || idle<0 || a<0 || b<0 {return 45;}
    if syscall(54,a,1,8,w+128,4,0) {return 57;} // SO_RCVBUF
    let pid=syscall(57,0,0,0,0,0,0);
    if pid<0 {return 46;}
    if !pid {
        sn_close(denied);sn_close(idle);sn_close(a);sn_close(b);sn_close(server);
        let code=sfr_test_forwarder(transport,listener,port,w);
        sn_close(listener);cr_free(w,65616);
        syscall(60,code,0,0,0,0,0);
        return 47;
    }
    sn_close(transport);sn_close(listener);
    let s=ssh_server_fd(server,w,5000);let rc=48;
    if s && ssh_server_auth(s,"test",w+96) && !sfr_ready(s) {
        rc=sfr_test_failures(s,denied,idle,w+128);
        if !rc {rc=sfr_test_exchange(s,a,0,w+128);}
        if !rc {rc=sfr_test_exchange(s,b,1,w+128);}
    }
    ssh_close(s);sn_close(denied);sn_close(idle);sn_close(a);sn_close(b);
    store64(w,0);
    let waited=syscall(61,pid,w,0,0,0,0);
    while waited== -4 {waited=syscall(61,pid,w,0,0,0,0);}
    if !rc && (waited!=pid || load64(w)!=0) {return 49;}
    return rc;
}
fn main() {
    let w=cr_alloc(65616);if !w {return 1;}
    let rc=sfr_test_policy(w);
    if !rc {rc=sfr_test_buffers(w);}
    if !rc {rc=sfr_test_loopback(w);}
    if !rc {rc=sfr_test_authenticated(w);}
    cr_free(w,65616);
    return rc;
}
