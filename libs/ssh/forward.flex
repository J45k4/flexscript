// One local TCP connection to one caller-configured RFC 4254 direct-tcpip
// destination. The listener and authenticated connection stay caller-owned.
import "channel.flex";

fn sfr_options(listener,port,ms) {
    return sn_fd(listener) && port>=1 && port<=65535
        && ms>=1 && ms<=0x7fffffff;
}
// Reject an unavailable connection before taking a client from the queue.
fn sfr_eligible(s) {
    return ssh_authenticated(s) && !st_server(s) && !sc_get(s) && sn_fd(ssh_fd(s));
}
fn sfr_ready(s) {return sfr_eligible(s) && sg_idle(s);}
fn sfr_host(host) {
    if !cr_span(host,256) {return 0;}
    let i=0;
    while i<256 {
        let c=load8(host+i);
        if !c {return i>0;}
        if c<33 || c>126 {return 0;}
        i=i+1;
    }
    return 0;
}

// Linux sockaddr_in. Check the full native family, exact kernel length and
// the first network-order address octet. Zero is never a connected port.
fn sfr_loopback_port(addr,len) {
    if len!=16 || load8(addr)!=2 || load8(addr+1)!=0 || load8(addr+4)!=127 {return 0;}
    return snd_u16(addr+2);
}
fn sfr_endpoint(fd,peer,w) {
    store64(w+16,16);
    let op=51; // getsockname
    if peer {op=52;} // getpeername
    if syscall(op,fd,w,w+16,0,0,0)!=0 {return 0;}
    return sfr_loopback_port(w,load64(w+16));
}
fn sfr_socket_is(fd,option,value,w) {
    store64(w,0);store64(w+8,4);
    return syscall(55,fd,1,option,w,w+8,0)==0 && load64(w+8)==4 && load64(w)==value;
}
fn sfr_listener(fd,w) {
    // ssh_tcp_accept also checks O_NONBLOCK without changing any flags.
    return sn_fd(fd) && sfr_endpoint(fd,0,w)>0
        && sfr_socket_is(fd,3,1,w) && sfr_socket_is(fd,38,6,w)
        && sfr_socket_is(fd,30,1,w); // SOCK_STREAM, TCP, SO_ACCEPTCONN
}
fn sfr_octet(p,x) {
    let n=0;
    if x>=100 {store8(p,48+x/100);n=1;}
    if x>=10 {store8(p+n,48+(x/10)%10);n=n+1;}
    store8(p+n,48+x%10);
    return n+1;
}
// The originator is the accepted TCP peer, including its ephemeral port.
fn sfr_origin(addr,p) {
    let n=sfr_octet(p,load8(addr+4));store8(p+n,46);
    n=n+1+sfr_octet(p+n+1,load8(addr+5));store8(p+n,46);
    n=n+1+sfr_octet(p+n+1,load8(addr+6));store8(p+n,46);
    n=n+1+sfr_octet(p+n+1,load8(addr+7));store8(p+n,0);
    return n;
}

// Each direction owns a 16-byte (offset, remaining) header followed by
// 32768 bytes. Never refill a partially drained buffer. A receive returns
// -1 on failure, 0 to retry, 1 for bytes or 2 for a local FIN.
fn sfr_slot() {return 16+32768;}
fn sfr_stage(q,n) {
    if load64(q+8) {return -1;}
    if n== -4 || n== -11 {return 0;}
    if n<0 || n>32768 {return -1;}
    if !n {return 2;}
    store64(q,0);store64(q+8,n);
    return 1;
}
fn sfr_advance(q,n) {
    if n== -4 || n== -11 {return 0;}
    let left=load64(q+8);
    if n<=0 || n>left {return -1;}
    store64(q,load64(q)+n);store64(q+8,left-n);
    return 1;
}
fn sfr_packet(left,credit) {
    if credit<=0 {return 0;}
    if left>credit {return credit;}
    return left;
}
fn sfr_recv(fd,q) {
    if load64(q+8) {return -1;}
    return sfr_stage(q,syscall(45,fd,q+16,32768,64,0,0)); // MSG_DONTWAIT
}
fn sfr_send(fd,q) {
    // MSG_DONTWAIT | MSG_NOSIGNAL. A slow reader must not stop uploads.
    return sfr_advance(q,syscall(44,fd,q+16+load64(q),load64(q+8),0x4040,0,0));
}
fn sfr_events(sent_eof,closed,up,down) {
    let events=0;
    if !sent_eof && !closed && !up {events=1;}
    if down {events=events|4;}
    return events;
}
// Return 1 to pump a packet, 0 to recheck the local queues and -1 to stop.
fn sfr_polled(ready,ms,local,remote) {
    if ready== -4 {return 0;}
    if ready<0 || (!ready && ms>0) {return -1;}
    if !ready {return 0;}
    if (local&40) || (remote&32) {return -1;} // POLLERR / POLLNVAL
    // Drain final packets on POLLIN or POLLHUP before treating ERR as fatal.
    if remote&17 {return 1;}
    if remote&8 {return -1;}
    return 0;
}
fn sfr_wait_until(w,fd,events,transport,ms,expire) {
    // Disable inactive descriptors completely, including unsolicited HUP.
    if !events {fd=-1;}
    store64(w,(fd&0xffffffff)|(events<<32));
    store64(w+8,(transport&0xffffffff)|(1<<32));
    let ready=syscall(7,w,2,ms,0,0,0);
    if !expire {ms=0;}
    return sfr_polled(ready,ms,load8(w+6),load8(w+14));
}
fn sfr_wait(w,fd,events,transport,ms) {return sfr_wait_until(w,fd,events,transport,ms,1);}

// The first 32 scratch bytes hold two pollfds or a timespec, and a stream ID.
// Try both directions every turn and pump at most one incoming SSH packet.
// Window updates and rekey messages alone never extend the idle deadline.
fn sfr_relay(s,fd,ms,w) {
    let up=w+32;let down=up+sfr_slot();
    cr_clear16(up);cr_clear16(down);
    let sent_eof=0;let sent_fin=0;
    let deadline=0;
    if ms {
        deadline=sn_deadline(sn_clock(w),ms);
        if deadline<0 {return 0;}
    }
    while 1 {
        if !ssh_channel_closed(s) && !ssh_keepalive_tick(s) {return 0;}
        let progress=0;
        let pending=ssh_channel_pending(s);
        if pending<0 {return 0;}
        if pending && !load64(down+8) {
            let got=ssh_channel_take(s,down+16,32768,w+16);
            if sfr_stage(down,got)!=1 || load64(w+16)!=0 {return 0;}
            progress=1;
        }
        if load64(down+8) {
            let sent=sfr_send(fd,down);
            if sent<0 {return 0;}
            if sent {progress=1;}
        }
        if !sent_fin && !load64(down+8) && ssh_channel_eof(s) {
            if syscall(48,fd,1,0,0,0,0)!=0 {return 0;} // SHUT_WR
            sent_fin=1;progress=1;
        }
        if !sent_eof && !ssh_channel_closed(s) {
            if !load64(up+8) {
                let received=sfr_recv(fd,up);
                if received<0 {return 0;}
                if received==2 {
                    if !ssh_channel_send_eof(s) {return 0;}
                    sent_eof=1;
                }
                if received {progress=1;}
            }
            if load64(up+8) {
                let n=sfr_packet(load64(up+8),ssh_channel_capacity(s));
                if n {
                    let sent=ssh_channel_try_write(s,up+16+load64(up),n);
                    if sent<0 || (sent && sfr_advance(up,sent)!=1) {return 0;}
                    if sent {progress=1;}
                }
            }
        }
        let closed=ssh_channel_closed(s);
        if sent_fin && (sent_eof || closed) {return load64(up+8)==0;}
        let wait= -1;
        if ms {
            let now=sn_clock(w);
            if progress {deadline=sn_deadline(now,ms);}
            wait=sn_left(now,deadline);
            if !wait {return 0;}
        }
        let queued=!closed && ssh_channel_queued(s);
        if progress || queued {wait=0;}
        let events=sfr_events(sent_eof,closed,load64(up+8),load64(down+8));
        let transport=-1;
        if !closed {
            transport=ssh_fd(s);
            if transport<0 {return 0;}
        }
        let delay=wait;
        if !closed {delay=ssh_keepalive_wait(s,wait);}
        let pump=sfr_wait_until(w,fd,events,transport,delay,delay==wait);
        if pump<0 || ((queued || pump) && !ssh_channel_pump(s)) {return 0;}
    }
    return 0;
}

fn sfr_forward(s,listener,host,port,ms,w) {
    if !sfr_listener(listener,w) {return 0;}
    let fd=ssh_tcp_accept(listener,ms);
    if fd<0 {return 0;}
    let opened=0;
    if sfr_endpoint(fd,0,w) {
        let origin_port=sfr_endpoint(fd,1,w);
        if origin_port {
            sfr_origin(w,w+24);
            opened=ssh_channel_direct(s,host,port,w+24,origin_port);
        }
    }
    let ok=opened && sfr_relay(s,fd,ms,w);
    sn_close(fd);
    if !opened {return 0;}
    if !ok {ssh_channel_close(s);return 0;}
    if ssh_channel_closed(s) {return ssh_channel_close(s);}
    if ssh_channel_finish(s) {return 1;}
    ssh_channel_close(s);
    return 0;
}
fn ssh_forward_once(s,listener,target_host,target_port,timeout_ms) {
    if !sfr_options(listener,target_port,timeout_ms) || !sfr_host(target_host)
        || !sfr_ready(s) {return 0;}
    let size=32+2*sfr_slot();
    let w=cr_alloc(size);if !w {return 0;}
    let ok=sfr_forward(s,listener,target_host,target_port,timeout_ms,w);
    cr_free(w,size);
    return ok;
}
