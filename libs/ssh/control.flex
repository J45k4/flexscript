// One event loop owns the authenticated transport. Local processes exchange
// bounded data records, never the SSH descriptor or a local file path.
import "control-tunnels.flex";
import "control-daemon.flex";

// 512 listener (-1 once draining), 520 extra pollfd count, 528 idle ms,
// 536 idle deadline, 832 signal guard, 992 clock, 1024 request scratch,
// 34816 client rows. Leave room for a check even with 32 SSH sessions.
fn sctl_limit() {return 33;}
// 0 fd+1 (zero unused), 8 channel handle (zero awaiting request),
// 16 handshake deadline, 24 input EOF (1 received, 2 sent), 32 outbound
// record size, 40 stream, 48 PTY, 56 tunnel group, 64 input, then output.
fn sctl_row_size() {return 64+2*sht_slot();}
fn sctl_row(w,i) {return w+34816+i*sctl_row_size();}
fn sctl_record(q) {return q+64+sht_slot();}
fn sctl_polls(w) {return sctl_row(w,sctl_limit());}
fn sctl_poll(w,i) {return sctl_polls(w)+24+8*i;}
fn sctl_extra(w,n) {return sctl_poll(w,sctl_limit()+n);}
fn sctl_bytes() {return sctl_extra(0,sctl_limit()*(stu_listeners()+stu_clients()));}

fn sctl_retire(w) {
    let fd=load64(w+512);
    if fd>=0 {
        store64(w+512,-1);sctl_release(w,1);sn_close(fd);
    }
    return 0;
}
fn sctl_release_tunnels(s,q) {
    let t=load64(q+56);
    if !t {return 1;}
    store64(q+56,0);
    // A refused remote cancellation must not leave a listener with no
    // owner on a reusable transport.
    if !ssh_tunnels_free(t) {return st_fail(s,"SSH tunnel cleanup failed");}
    return 1;
}
fn sctl_drop(s,q) {
    if !load64(q) {return 0;}
    let h=load64(q+8);
    if h && ssh_channel_select(s,h) {ssh_channel_abort(s);}
    // On partial registration failure, close previously added listeners
    // before the client observes the failed acknowledgement as EOF.
    sctl_release_tunnels(s,q);
    sn_close(load64(q)-1);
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
fn sctl_session(s,q,scratch,op) {
    if !ssh_channel_select(s,0) {return 0;}
    let ok=0;
    if op==11 {ok=ssh_channel_subsystem(s,"sftp");}
    else {
        ok=ssh_channel_session(s,load64(scratch),load64(scratch+8),
            load64(scratch+16),load64(scratch+24));
    }
    if !ok {
        if ssh_channel_current(s) {ssh_channel_abort(s);}
        return 0;
    }
    let h=ssh_channel_current(s);if !h {return 0;}
    store64(q+8,h);store64(q+48,op==10);
    return 1;
}
fn sctl_live_group(q) {
    let t=load64(q+56);
    return t && load64(t+8)>0;
}
fn sctl_group_op(op) {return op==1 || op==9 || op==10;}
// One matching destination is required for every new client. A group can
// then add listeners, finish, or become one session at that destination.
// A failed or lost acknowledgement is never a reason to run a command twice.
fn sctl_hello(s,w,q,user) {
    let scratch=w+1024;let frame=scratch+32;let fd=load64(q)-1;
    let t=load64(q+56);
    if !sctl_live_group(q) && !sn_left(sn_clock(w+992),load64(q+16)) {return 0;}
    let n=sctl_recv(fd,frame,sctl_max());
    if !n {return 1;}
    if n<0 {return 0;}
    if t && sctl_frame(frame,n)==15 {
        if sctl_release_tunnels(s,q) {sctl_send(fd,frame,sctl_header(frame,143,0));}
        return 0;
    }
    if load64(w+512)<0 {return 0;}
    if t && sctl_frame(frame,n)==14 {
        let port=sctl_add_rule(scratch,n,t);if !port {return 0;}
        cr_store32be(frame+8,port);store64(w+536,0);
        return sctl_send(fd,frame,sctl_header(frame,142,4))==1;
    }
    let op=sctl_parse(scratch,n,s+640,load64(s+96),user);
    if !op || (t && (!sctl_live_group(q) || !sctl_group_op(op))) {return 0;}
    if op==13 {
        let group=ssh_tunnels_new(s);if !group {return 0;}
        store64(q+56,group);
    }else if op==3 {sctl_retire(w);}
    else if op!=2 {
        if !sctl_session(s,q,scratch,op) {return 0;}
        store64(w+536,0);
    }
    return sctl_send(fd,frame,sctl_header(frame,128+op,0))==1 && op!=2 && op!=3;
}
fn sctl_input_ok(kind,pty,eof) {
    if kind==12 {return pty==1;}
    return !eof && (kind==4 || kind==5);
}
fn sctl_local(s,q,events) {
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
        let input=q+64;
        let n=sctl_recv(fd,input+16,32776);
        if !n {return 1;}
        if n<0 {return 0;}
        let kind=sctl_frame(input+16,n);
        if !sctl_input_ok(kind,load64(q+48),load64(q+24)) {return 0;}
        if kind==12 {
            let cols=cr_load32be(input+24);let rows=cr_load32be(input+28);
            if !sc_size_ok(cols,rows) || !ssh_channel_select(s,load64(q+8)) {return 0;}
            // A CLOSE may have been pumped after poll reported readable.
            return ssh_channel_closed(s) || ssh_channel_resize(s,cols,rows);
        }
        if kind==5 {store64(q+24,1);return 1;}
        if !sht_fill(input,n-8) {return 0;}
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
    let input=q+64;let out=sctl_record(q);
    let closed=ssh_channel_closed(s);
    let exited=ssh_channel_eof(s) && ssh_exit_status(s)>=0;
    if !closed && load64(q+24)!=2 {
        if load64(q+24) || exited {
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
            if !sctl_release_tunnels(s,q) {return -1;}
            cr_store32be(out+8,status);store64(q+32,sctl_header(out,8,4));
        }
    }
    let mask=sctl_interest(load64(q+24),closed,load64(input+8),ssh_channel_capacity(s),load64(q+32));
    // Keep resize alive after local EOF. When the server exited first,
    // ignore any remaining stdin and drain its final status.
    if load64(q+48) && load64(q+24) && !closed && !exited && !load64(input+8) {mask=mask|1;}
    return mask;
}

// Zero waits indefinitely. A positive duration begins after the last
// operation drains. -1 grants 30 seconds to the first client only.
// Pending sockets, empty groups, checks and SSH keepalives never reset it.
fn sctl_start_idle(now,ms) {
    if !ms {return 0;}
    if ms== -1 {return sn_deadline(now,30000);}
    return sn_deadline(now,ms);
}
fn sctl_remaining(now,end,wait) {
    if now>=end {return -3;}
    return sg_wait(wait,now,end);
}
fn sctl_idle(w,now,active,wait) {
    let ms=load64(w+528);
    if active || !ms {return wait;}
    let end=load64(w+536);
    if end {return sctl_remaining(now,end,wait);}
    if ms== -1 {return -3;}
    let next=sn_deadline(now,ms);
    if next<0 {return -2;}
    store64(w+536,next);
    return sctl_remaining(now,next,wait);
}
// Bound each pass to one send and one receive per client. A stalled local
// reader withholds its channel's window credit, never another client's.
fn sctl_watch(s,w) {
    let now=sn_clock(w+992);if now<0 {return -2;}
    let wait= -1;let active=0;let i=0;let extra=0;
    while i<sctl_limit() {
        let q=sctl_row(w,i);let interest=0;
        if load64(q) {
            let group=sctl_live_group(q);
            if load64(q+8) {
                interest=sctl_prepare(s,q);
                if interest<0 {sctl_drop(s,q);}
                else {
                    if interest&8 {wait=0;}
                    active=active+1;
                }
            }else if group {
                interest=1;active=active+1;
            }else {
                let left=sn_left(now,load64(q+16));
                if !left || load64(w+512)<0 {sctl_drop(s,q);}
                else {
                    interest=1;
                    if wait<0 || left<wait {wait=left;}
                }
            }
            if group {
                let t=load64(q+56);
                if t && ssh_tunnels_step(t) {
                    extra=extra+ssh_tunnels_pollfds(t,sctl_extra(w,extra));
                    wait=ssh_tunnels_wait(t,wait);
                }else {
                    if t {sctl_drop(s,q);active=active-1;}
                    // Listener cancellation can pump events belonging to
                    // earlier rows. Rescan them before a blocking poll.
                    wait=0;
                }
            }
        }
        // Even a zero event mask must observe POLLHUP on an active fd.
        sht_poll(sctl_poll(w,i),load64(q)-1,interest&5,load64(q));
        i=i+1;
    }
    store64(w+520,extra);
    if !ssh_channel_select(s,0) {return -2;}
    if !active && load64(w+512)<0 {return -3;}
    if !active && load64(w+528) {
        now=sn_clock(w+992);if now<0 {return -2;}
    }
    wait=sctl_idle(w,now,active,wait);if wait< -1 {return wait;}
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
                if load64(q+8) {ok=sctl_local(s,q,events);}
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
    let p=sctl_polls(w);
    while ssh_keepalive_tick(s) {
        let wait=sctl_watch(s,w);
        if wait== -3 {return 1;}
        if wait< -1 {return 0;}
        let listener=load64(w+512);
        sht_poll(p,sig,1,1);sht_poll(p+8,listener,1,listener>=0);
        sht_poll(p+16,ssh_fd(s),1,1);
        let ready=syscall(7,p,3+sctl_limit()+load64(w+520),wait,0,0,0);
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
// A delayed startup caller must not consume a short idle period. Recheck
// the published endpoint and begin timing at the final readiness reply.
fn sctl_announce(w,sig,notify,idle_ms) {
    let p=w+544;
    if notify>=0 && (!sctl_confirm(notify,p) || !sctl_current(w)) {return 0;}
    if !sht_signals(w+832,sig) {return 0;}
    let now=sn_clock(w+992);
    let end=sctl_start_idle(now,idle_ms);
    if now<0 || end<0 {return 0;}
    store64(w+536,end);
    return notify<0 || sctl_message(notify,p,3,1,sn_deadline(now,15000));
}
fn sctl_serve(s,w,path,idle_ms,notify) {
    let sig=sht_guard(w+832,0);let ok=0;
    if sig>=0 {
        let listener=sctl_listen(w,path);
        if listener>=0 {
            store64(w+512,listener);store64(w+528,idle_ms);
            if sctl_announce(w,sig,notify,idle_ms) {
                if notify>=0 {sn_close(notify);notify= -1;}
                ok=sctl_loop(s,w,ssh_authenticated_user(s),sig);
            }
            sctl_retire(w);
            let i=0;
            while i<sctl_limit() {sctl_drop(s,sctl_row(w,i));i=i+1;}
            if !ssh_channel_select(s,0) {ok=0;}
        }
        if !sht_unguard(w+832,sig) {ok=0;}
    }
    if notify>=0 {sn_close(notify);}
    return ok;
}
// notify=-1 for foreground use. A child notification descriptor is consumed
// on every outcome. The caller retains ownership of s and any jump helpers.
fn ssh_control_serve(s,path,user,idle_ms,notify) {
    if notify!= -1 && (!sn_fd(notify) || notify<3 || notify==ssh_fd(s)) {return 0;}
    let w=0;
    if idle_ms>= -1 && sctl_ready(s,user) {w=cr_alloc(sctl_bytes());}
    let ok=0;
    if w && (notify<0 || sctl_detach(ssh_fd(s),notify,w)) {
        ok=sctl_serve(s,w,path,idle_ms,notify);
    }else if notify>=0 {sn_close(notify);}
    cr_free(w,sctl_bytes());return ok;
}
fn ssh_control_master(s,path,user) {
    return ssh_control_serve(s,path,user,0,-1);
}
