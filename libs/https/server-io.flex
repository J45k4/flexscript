// Native Linux poll loop. All sockets are nonblocking, including accept.
// Each slot owns its wire suffix, protocol state and request arena.
import "server-request.flex";
import "../ssh/net.flex";

fn nhs_limits(port,body,budget,timeout) {
    return port>=0 && port<=65535 && body>=0 && body<=1073741824 && budget>=0
        && timeout>0 && timeout<=2147483647;
}
fn nhs_bind(s,address,port) {
    let row=s+104;
    if !snd_numeric(address,snd_len(address),port,row) {return -1;}
    let family=load8(row);
    let fd=syscall(41,family,0x80801,0,0,0,0);
    if fd<0 {return -1;}
    store64(s+88,1);
    if syscall(54,fd,1,2,s+88,4,0)
        || (family==10 && syscall(54,fd,41,26,s+88,4,0))
        || syscall(49,fd,row,sn_size(family),0,0,0)
        || syscall(50,fd,https_server_capacity(),0,0,0,0) {
        sn_close(fd);return -1;
    }
    return fd;
}
fn https_server_bind(config,address,port,max_body,budget,deadline_ms) {
    if !nhs_limits(port,max_body,budget,deadline_ms) || config<=0 || address<=0 {return 0;}
    let s=cr_alloc(nhs_size());
    if !s {return 0;}
    let fd=nhs_bind(s,address,port);
    if fd<0 {return cr_free(s,nhs_size());}
    let bound=ssh_tcp_port(fd);
    if bound<=0 || !nts_retain(config) {sn_close(fd);return cr_free(s,nhs_size());}
    store64(s,fd);store64(s+8,config);store64(s+16,bound);
    store64(s+24,max_body);store64(s+32,budget);store64(s+48,deadline_ms);
    return s;
}
fn https_server_listen(config,port,max_body,budget,deadline_ms) {
    return https_server_bind(config,"127.0.0.1",port,max_body,budget,deadline_ms);
}
fn nhs_drop(c) {
    let s=load64(c);
    if nhs_current(s)==c {store64(s+64,0);}
    store64(nhs_slot(s,load64(c+160)),0);
    store64(s+56,load64(s+56)-1);
    sn_close(load64(c+8));
    nhs_forget_request(c);
    if load64(c+128) {syscall(11,load64(c+128),load64(c+136),0,0,0,0);}
    h2_server_free(nhs_h2(c));tls_server_free(nhs_tls(c));
    nhs_charge(c,0);
    return cr_free(c,nhs_connection_size());
}
fn https_server_stop(s) {
    if s<=0 {return 0;}
    sn_close(load64(s));
    let i=0;
    while i<https_server_capacity() {
        let c=load64(nhs_slot(s,i));
        if c {nhs_drop(c);}
        i=i+1;
    }
    tls_server_config_free(load64(s+8));
    cr_free(s,nhs_size());
    return 1;
}
fn nhs_renew(c) {
    let s=load64(c);
    let end=sn_deadline(sn_clock(s+88),load64(s+48));
    store64(c+32,end);
    return end>0;
}
fn nhs_attach(s,i,fd) {
    // The certificate and cache clocks are Unix seconds. Deadlines always
    // use monotonic milliseconds, independent of wall-clock adjustments.
    if syscall(228,0,s+88,0,0,0,0) {return 0;}
    let t=tls_server_new(load64(s+8),load64(s+88));
    if !t {return 0;}
    let c=cr_alloc(nhs_connection_size());
    if !c {return tls_server_free(t);}
    store64(c,s);store64(c+8,fd);store64(c+16,t);store64(c+160,i);
    if !nhs_renew(c) {tls_server_free(t);return cr_free(c,nhs_connection_size());}
    store64(nhs_slot(s,i),c);store64(s+56,load64(s+56)+1);
    return 1;
}
fn nhs_accept(s) {
    let i=0;let left=8;
    while left && https_server_active(s)<https_server_capacity() {
        while i<https_server_capacity() && load64(nhs_slot(s,i)) {i=i+1;}
        if i==https_server_capacity() {return 0;}
        let fd=syscall(288,load64(s),0,0,0x80800,0,0);
        if fd<0 {
            // Linux can return a pending connection's network error
            // directly from accept4. The listener remains usable.
            return fd== -11 || fd== -4 || fd== -103 || fd== -100 || fd== -71
                || fd== -92 || fd== -112 || fd== -64 || fd== -113 || fd== -95 || fd== -101;
        }
        if !nhs_attach(s,i,fd) {sn_close(fd);return 1;}
        left=left-1;i=i+1;
    }
    return 1;
}

// Each step makes progress (1), waits for a socket (0), or retires the
// slot (-1). No application handler ever sees unauthenticated bytes.
fn nhs_chunk(n) {if n>16384 {return 16384;}return n;}
fn nhs_send(c,t,n) {
    let k=syscall(44,load64(c+8),tls_server_output(t),n,0x4040,0,0);
    if k== -11 || k== -4 {return 0;}
    if k<=0 || k>n || !tls_server_drain(t,k) {return -1;}
    return 1;
}
fn nhs_wire_advance(c,at,n,k) {
    if at<0 || at>=16384 || k<1 || k>n || n>16384-at {return -1;}
    store64(c+48,at+k);store64(c+56,n-k);
    return 1;
}
fn nhs_receive(c,t) {
    let n=load64(c+56);
    if !n {
        n=syscall(45,load64(c+8),nhs_wire(c),16384,64,0,0);
        if n== -11 || n== -4 {return 0;}
        if !n {tls_server_eof(t);return -1;}
        if n<0 || n>16384 {return -1;}
        store64(c+48,0);
    }
    let at=load64(c+48);
    let k=tls_server_feed(t,nhs_wire(c)+at,n);
    return nhs_wire_advance(c,at,n,k);
}
fn nhs_established(c,t) {
    let phase=1;
    if tls_server_alpn(t)==2 {
        let h=h2_server_new(load64(load64(c)+24),nhs_room(c));
        if !h {return -1;}
        store64(c+24,h);phase=2;
    }
    store64(c+40,phase);
    if !nhs_renew(c) {return -1;}
    return 1;
}
fn nhs_http1_output(c,t) {
    let at=load64(c+144);
    let size=load64(c+136);
    let n=nhs_chunk(size-at);
    if !tls_server_write(t,load64(c+128)+at,n) {return -1;}
    store64(c+144,at+n);
    if at+n==size {store64(c+40,4);}
    return 1;
}
fn nhs_http2_step(c,t,h) {
    let selected=nhs_stream(c);
    if selected<0 {return -1;}
    if selected {return 1;}
    // Drain even after a connection error, so the peer receives GOAWAY.
    let n=nhs_chunk(h2_server_output_size(h));
    if n {
        if !tls_server_write(t,h2_server_output(h),n) || !h2_server_drain(h,n)
            || !nhs_sync(c) {return -1;}
        return 1;
    }
    if h2_server_done(h) {store64(c+40,4);return 1;}
    let available=tls_server_data_size(t);
    if !available {return nhs_receive(c,t);}
    if !h2_server_budget(h,nhs_room(c)) {return -1;}
    let used=h2_server_feed(h,tls_server_data(t),available);
    if !nhs_sync(c) {return -1;}
    if used<0 && h2_server_failed(h) {return 1;}
    if used<=0 || used>available || !tls_server_consume(t,used) {return -1;}
    return 1;
}
fn nhs_step(c) {
    let t=nhs_tls(c);
    let pending=tls_server_output_size(t);
    if pending {return nhs_send(c,t,pending);}
    let phase=load64(c+40);
    if phase==5 {return -1;}
    if phase==4 || tls_server_peer_closed(t) {
        if !tls_server_close(t) {return -1;}
        store64(c+40,5);return 1;
    }
    if !phase {
        if tls_server_ready(t) {return nhs_established(c,t);}
        return nhs_receive(c,t);
    }
    if tls_server_key_update_needed(t) {
        if !tls_server_key_update(t,0) {return -1;}
        return 1;
    }
    if phase==3 {return nhs_http1_output(c,t);}
    if phase==2 {return nhs_http2_step(c,t,nhs_h2(c));}
    let n=tls_server_data_size(t);
    if !n {return nhs_receive(c,t);}
    if !nhs_http1_input(c,tls_server_data(t),n) || !tls_server_consume(t,n) {return -1;}
    return 1;
}
fn nhs_drive(c) {
    let left=32;
    while left && !load64(c+152) {
        let r=nhs_step(c);
        if r<0 {return nhs_drop(c);}
        if !r {store64(c+168,0);return 0;}
        left=left-1;
    }
    // Revisit a partially processed wire suffix even if the kernel has no
    // more readable bytes. A blocked send above waits for POLLOUT instead.
    store64(c+168,!left);
    return 1;
}
fn nhs_index(start,offset) {return (start+offset)&63;}
fn nhs_pollfd(fd,writing) {
    if fd<0 {return 0xffffffff;}
    if writing {return fd|(4<<32);}
    return fd|(1<<32);
}
fn nhs_poll_delay(delay,now,deadline,immediate) {
    let left=sn_left(now,deadline);
    if immediate {return 0;}
    if left<delay {return left;}
    return delay;
}
fn nhs_interests(s,delay,now) {
    let fd=load64(s);
    if https_server_active(s)>=https_server_capacity() {fd= -1;}
    store64(s+136,nhs_pollfd(fd,0));
    let i=0;
    while i<https_server_capacity() {
        let c=load64(nhs_slot(s,i));
        let word=nhs_pollfd(-1,0);
        if c {
            let ready=load64(c+152);
            if !ready {word=nhs_pollfd(load64(c+8),tls_server_output_size(nhs_tls(c)));}
            delay=nhs_poll_delay(delay,now,load64(c+32),ready || load64(c+168));
        }
        store64(nhs_events(s,i),word);i=i+1;
    }
    return delay;
}
fn https_server_poll(s,delay_ms) {
    if s<=0 || nhs_current(s) || delay_ms<0 || delay_ms>2147483647 {return 0;}
    let now=sn_clock(s+88);
    if now<0 {return 0;}
    let wait=nhs_interests(s,delay_ms,now);
    let count=syscall(7,s+136,65,wait,0,0,0);
    if count== -4 {return 1;}
    if count<0 || (load64(s+136)>>48)&56 {return 0;}
    let start=load64(s+80);let i=0;
    while i<https_server_capacity() {
        let index=nhs_index(start,i);
        let c=load64(nhs_slot(s,index));
        if c {
            now=sn_clock(s+88);
            if now<0 {return 0;}
            let events=(load64(nhs_events(s,index))>>48)&65535;
            if now>=load64(c+32) || (events&32) {nhs_drop(c);}
            else if !load64(c+152) && (events || load64(c+168)) {nhs_drive(c);}
        }
        i=i+1;
    }
    store64(s+80,nhs_index(start,1));
    if (load64(s+136)>>48)&1 {return nhs_accept(s);}
    return 1;
}
