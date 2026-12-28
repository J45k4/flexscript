// Foreground connection sharing. One event loop owns the authenticated
// transport. Local processes exchange data, never the SSH descriptor.
import "control-client.flex";

// 512 listener (-1 once draining), 528 pollfd[36], 832 signal guard,
// 992 clock, 1024 shared request scratch, 34816 client rows. Leave room
// for a check or stop request even with 32 running exec channels.
fn sctl_limit() {return 33;}
fn sctl_poll(w,i) {return w+552+8*i;}
// 0 fd+1 (zero unused), 8 channel handle (zero awaiting request),
// 16 handshake deadline, 24 input EOF (1 received, 2 sent), 32 outbound
// record size, 40 stream, 48 stdin terminal slot, then one output record.
fn sctl_row_size() {return 48+2*sht_slot();}
fn sctl_row(w,i) {return w+34816+i*sctl_row_size();}
fn sctl_record(q) {return q+48+sht_slot();}
fn sctl_retire(w) {
    let fd=load64(w+512);
    if fd>=0 {
        store64(w+512,-1);sctl_release(w,1);sn_close(fd);
    }
    return 0;
}
fn sctl_drop(s,q) {
    if !load64(q) {return 0;}
    sn_close(load64(q)-1);
    let h=load64(q+8);
    if h && ssh_channel_select(s,h) {ssh_channel_abort(s);}
    crypto_wipe(q,sctl_row_size());return 0;
}
fn sctl_accept(w) {
    let fd=syscall(288,load64(w+512),0,0,0x80800,0,0);
    if fd<0 {return fd== -11 || fd== -4 || fd== -103;}
    if !sctl_current(w) {sn_close(fd);return 0;}
    if sctl_peer(w,fd) {
        let i=0;
        while i<sctl_limit() {
            let q=sctl_row(w,i);
            if !load64(q) {
                store64(q,fd+1);store64(q+16,sn_deadline(sn_clock(w+992),5000));
                return 1;
            }
            i=i+1;
        }
    }
    sn_close(fd);return 1;
}
// Only this gate may create a session or retire the listener. An ack
// fits in the fresh socket's empty queue. Fail closed if it cannot be sent.
fn sctl_hello(s,w,q,user) {
    if load64(w+512)<0 || !sn_left(sn_clock(w+992),load64(q+16)) {return 0;}
    let scratch=w+1024;let frame=scratch+32;let fd=load64(q)-1;
    let n=sctl_recv(fd,frame,sctl_max());
    if !n {return 1;}
    if n<0 {return 0;}
    let op=sctl_parse(scratch,n,s+640,load64(s+96),user);
    if !op {return 0;}
    if op==1 {
        if !ssh_channel_select(s,0) {return 0;}
        if !ssh_channel_exec(s,load64(scratch)) {
            if ssh_channel_current(s) {ssh_channel_abort(s);}
            return 0;
        }
        let h=ssh_channel_current(s);if !h {return 0;}
        store64(q+8,h);
    }
    if op==3 {sctl_retire(w);}
    return sctl_send(fd,frame,sctl_header(frame,128+op,0))==1 && op==1;
}
fn sctl_local(q,events) {
    let fd=load64(q)-1;let out=sctl_record(q);
    if (events&4) && load64(q+32) {
        let sent=sctl_send(fd,out,load64(q+32));
        if sent<0 {return 0;}
        if sent {
            if load8(out+3)==8 {return 0;}
            store64(q+32,0);
        }
    }
    if events&1 {
        let input=q+48;
        let n=sctl_recv(fd,input+16,32776);
        if !n {return 1;}
        if n<0 {return 0;}
        let kind=sctl_frame(input+16,n);
        if kind==5 {store64(q+24,1);return 1;}
        if kind!=4 || !sht_fill(input,n-8) {return 0;}
    }
    return 1;
}
// Return local poll interests plus bit 3 for another nonblocking turn.
// The input slot may need several remote window grants before refilling.
fn sctl_interest(eof,closed,left,credit,out) {
    let mask=0;
    if !closed && !eof {
        if !left {mask=1;}
        else if credit>0 {mask=8;}
    }
    if out {mask=mask|4;}
    return mask;
}
fn sctl_prepare(s,q) {
    if !ssh_channel_select(s,load64(q+8)) {return -1;}
    let input=q+48;let out=sctl_record(q);
    let closed=ssh_channel_closed(s);
    if !closed && load64(q+24)!=2 {
        if load64(q+24) || (ssh_channel_eof(s) && ssh_exit_status(s)>=0) {
            if !ssh_channel_send_eof(s) {return -1;}
            store64(q+24,2);
        }else if load64(input+8) {
            let n=ssh_channel_try_write(s,input+24+load64(input),load64(input+8));
            if n<0 || (n && !sht_advance(input,n)) {return -1;}
        }
    }
    if !load64(q+32) {
        let n=ssh_channel_take(s,out+8,32768,q+40);
        if n<0 {return -1;}
        if n {
            if load64(q+40)!=0 && load64(q+40)!=1 {return -1;}
            store64(q+32,sctl_header(out,6+load64(q+40),n));
        }else if closed {
            let status=ssh_exit_status(s);if status<0 || status>0xffffffff {return -1;}
            cr_store32be(out+8,status);store64(q+32,sctl_header(out,8,4));
        }
    }
    return sctl_interest(load64(q+24),closed,load64(input+8),ssh_channel_capacity(s),load64(q+32));
}
// Bound each pass to one send and one receive per client. A stalled local
// reader withholds its channel's window credit, never another client's.
fn sctl_watch(s,w) {
    let now=sn_clock(w+992);if now<0 {return -2;}
    let wait= -1;let active=0;let i=0;
    while i<sctl_limit() {
        let q=sctl_row(w,i);let interest=0;
        if load64(q) {
            if load64(q+8) {
                interest=sctl_prepare(s,q);
                if interest<0 {sctl_drop(s,q);}
                else {
                    if interest&8 {wait=0;}
                    active=active+1;
                }
            }else {
                let left=sn_left(now,load64(q+16));
                if !left || load64(w+512)<0 {sctl_drop(s,q);}
                else {
                    interest=1;
                    if wait<0 || left<wait {wait=left;}
                }
            }
        }
        // Even a zero event mask must observe POLLHUP on an active fd.
        sht_poll(sctl_poll(w,i),load64(q)-1,interest&5,load64(q));
        i=i+1;
    }
    if !ssh_channel_select(s,0) {return -2;}
    if !active && load64(w+512)<0 {return -3;}
    if ssh_channel_queued(s) {return 0;}
    return ssh_keepalive_wait(s,wait);
}
fn sctl_dispatch(s,w,user) {
    let i=0;
    while i<sctl_limit() {
        let q=sctl_row(w,i);let events=sht_ready(sctl_poll(w,i));
        if events && load64(q) {
            let ok=0;
            if !(events&56) {
                if load64(q+8) {ok=sctl_local(q,events);}
                else if events&1 {
                    ok=sctl_hello(s,w,q,user);
                    crypto_wipe(w+1024,32+sctl_max()+1);
                }
            }
            if !ok {sctl_drop(s,q);}
            if !ssh_authenticated(s) {return 0;}
        }
        i=i+1;
    }
    return 1;
}
fn sctl_loop(s,w,user,sig) {
    let p=w+528;
    while ssh_keepalive_tick(s) {
        let wait=sctl_watch(s,w);
        if wait== -3 {return 1;}
        if wait< -1 {return 0;}
        let listener=load64(w+512);
        sht_poll(p,sig,1,1);sht_poll(p+8,listener,1,listener>=0);
        sht_poll(p+16,ssh_fd(s),1,1);
        let ready=syscall(7,p,3+sctl_limit(),wait,0,0,0);
        if ready!= -4 {
            if ready<0 {return 0;}
            if sht_ready(p) {sht_signals(w+832,sig);return 1;}
            let remote=sht_ready(p+16);
            if remote&32 {return 0;}
            if ssh_channel_queued(s) || (remote&17) {
                if !ssh_channel_pump(s) {return 0;}
            }else if remote&8 {return 0;}
            if !sctl_dispatch(s,w,user) {return 0;}
            if load64(w+512)>=0 && sht_ready(p+8) {
                if (sht_ready(p+8)&56) || !sctl_accept(w) {return 0;}
            }
        }
    }
    return 0;
}
fn sctl_eligible(s) {
    return ssh_authenticated(s) && !st_server(s) && !sc_get(s) && sn_fd(ssh_fd(s));
}
fn sctl_ready(s,user) {
    if !sctl_eligible(s) || !sg_idle(s) {return 0;}
    let n=sw_len(user);
    return sctl_shape(2,sw_len(s+640),load64(s+96),n,0) && sw_eq(user,n,ssh_authenticated_user(s));
}
fn ssh_control_master(s,path,user) {
    if !sctl_ready(s,user) {return 0;}
    let size=34816+sctl_limit()*sctl_row_size();
    let w=cr_alloc(size);if !w {return 0;}
    let sig=sht_guard(w+832,0);let ok=0;
    if sig>=0 {
        let listener=sctl_listen(w,path);
        if listener>=0 {
            store64(w+512,listener);
            ok=sctl_loop(s,w,ssh_authenticated_user(s),sig);
            sctl_retire(w);
            let i=0;
            while i<sctl_limit() {sctl_drop(s,sctl_row(w,i));i=i+1;}
            ssh_channel_select(s,0);
        }
        if !sht_unguard(w+832,sig) {ok=0;}
    }
    cr_free(w,size);return ok;
}
