// Persistent local, remote and dynamic forwarding on one authenticated
// connection. The owner serializes all access to the SSH session.
import "tunnels-socks.flex";
import "tunnels-target.flex";

// Context: session, listener count, immediate work, next deadline, poll
// count, attached flag. At 64: 24 client pointers. At 256: scratch. At
// 320: signal, transport and up to 40 local pollfds. At 672: signal state.
// Each rule holds kind, assigned port, local fd (-1 for remote), target
// port and name for -L or address count and 16 pinned addresses for -R.
fn stu_listeners() {return 16;}
fn stu_clients() {return 24;}
fn stu_rule(t,i) {return t+1024+i*544;}
fn stu_size() {return 1024+stu_listeners()*544;}
fn stu_slot(t,i) {return t+64+i*8;}
fn stu_eligible(s) {
    return ssh_authenticated(s) && !st_server(s) && sn_fd(ssh_fd(s));
}
fn ssh_tunnels_new(s) {
    if !stu_eligible(s) {return 0;}
    let t=cr_alloc(stu_size());
    if t {store64(t,s);}
    return t;
}
fn stu_options(kind,port,target) {
    if port<0 || port>65535 {return 0;}
    if kind==3 {return target==0;}
    return (kind==1 || kind==2) && target>=1 && target<=65535;
}
fn ssh_tunnels_add(t,kind,port,host,target_port) {
    if t<=0 || !stu_options(kind,port,target_port) {return 0;}
    let s=load64(t);let count=load64(t+8);
    if count>=stu_listeners() || !stu_eligible(s) {return 0;}
    let rule=stu_rule(t,count);let fd=-1;
    if kind==3 {
        if host && (!cr_span(host,1) || load8(host)) {return 0;}
    }else if !sfr_host(host) {return 0;}
    if kind==2 {
        let rows=stu_resolve(host,target_port,rule+32,load64(s+16));
        if !rows {return 0;}
        store64(rule+24,rows);
        port=ssh_remote_listen(s,port);
        if !port {return 0;}
    }else {
        if kind==1 {
            cr_copy(rule+32,host,sw_len(host)+1);
            store64(rule+24,target_port);
        }
        fd=ssh_tcp_listen(port,stu_clients());
        if fd<0 {return 0;}
        port=sfr_endpoint(fd,0,t+256);
        if !port {sn_close(fd);return 0;}
    }
    store64(rule,kind);store64(rule+8,port);store64(rule+16,fd);
    store64(t+8,count+1);store64(t+16,1);
    return port;
}

// Client: fd, selected-channel handle, rule, phase, setup deadline,
// sent EOF, sent FIN, stream, origin port (or next address), origin text
// (16), SOCKS prefix length, dial deadline, pending remote offer handle.
// Phases: 1 greeting, 2 request, 3 opening, 4 dialing, 5 relay, 6 reject.
// Two independent forward.flex slots start at 112.
fn stu_bytes() {return 112+2*sfr_slot();}
fn stu_up(q) {return q+112;}
fn stu_down(q) {return stu_up(q)+sfr_slot();}
fn stu_client(t,rule,fd,phase,now) {
    let end=sn_deadline(now,load64(load64(t)+16));
    if end<0 {return 0;}
    let i=0;
    while i<stu_clients() {
        let slot=stu_slot(t,i);
        if !load64(slot) {
            let q=cr_alloc(stu_bytes());if !q {return 0;}
            store64(q,fd);store64(q+16,rule);store64(q+24,phase);store64(q+32,end);
            store64(slot,q);return q;
        }
        i=i+1;
    }
    return 0;
}
fn stu_abort(s,q) {
    let h=load64(q+8);
    if !h {return 1;}
    store64(q+8,0);
    return ssh_channel_select(s,h) && ssh_channel_abort(s);
}
fn stu_drop(s,slot) {
    let q=load64(slot);if !q {return 1;}
    if load64(q)>=0 {sn_close(load64(q));}
    let ok=stu_abort(s,q);
    if load64(q+104) && !ssh_remote_reply_handle(s,load64(q+104),0) {ok=0;}
    store64(slot,0);cr_free(q,stu_bytes());
    return ok;
}
fn ssh_tunnels_free(t) {
    if t<=0 {return 0;}
    let s=load64(t);let saved=ssh_channel_current(s);
    let i=0;let ok=1;
    // Stop taking new local connections before SSH cancellation can wait.
    while i<load64(t+8) {
        let rule=stu_rule(t,i);
        if load64(rule)!=2 {sn_close(load64(rule+16));}
        i=i+1;
    }
    i=0;
    while i<stu_clients() {
        if !stu_drop(s,stu_slot(t,i)) {ok=0;}
        i=i+1;
    }
    i=0;
    while i<load64(t+8) {
        let rule=stu_rule(t,i);
        if load64(rule)==2 && !ssh_remote_cancel(s,load64(rule+8)) {ok=0;}
        i=i+1;
    }
    cr_free(t,stu_size());
    return ssh_channel_select(s,saved) && ok;
}

// Queue a method or CONNECT reply behind which no SSH data may overtake.
fn stu_answer(q,greeting,code,next) {
    let down=stu_down(q);
    if load64(down+8) {return 0;}
    let size=stu_reply(down+16,greeting,code);
    store64(q+24,next);store64(q+88,0);
    return sfr_stage(down,size)==1;
}
fn stu_denied(q) {
    if load64(load64(q+16))!=3 {return 0;}
    return stu_answer(q,0,5,6);
}
fn stu_start(s,q,host,port) {
    if !ssh_channel_select(s,0) {return -1;}
    if !ssh_channel_direct_start(s,host,port,q+72,load64(q+64)) {
        if !ssh_authenticated(s) {return -1;}
        return stu_denied(q);
    }
    store64(q+8,ssh_channel_current(s));store64(q+24,3);
    return 1;
}
fn stu_socks(s,q) {
    let fd=load64(q);let down=stu_down(q);
    if load64(down+8) {
        if sfr_send(fd,down)<0 {return 0;}
        if load64(down+8) {return 1;}
    }
    if load64(q+24)==6 {return 0;}
    let greeting=load64(q+24)==1;
    let p=stu_up(q)+16;let n=load64(q+88);
    let need=stu_need(greeting,p,n);
    if need>n {
        let got=syscall(45,fd,p+n,need-n,64,0,0);
        if got== -4 || got== -11 {return 1;}
        if got<=0 || got>need-n {return 0;}
        n=n+got;store64(q+88,n);
        need=stu_need(greeting,p,n);
        if need>n {return 1;}
    }
    if need<0 {return stu_answer(q,greeting,-need,6);}
    if greeting {
        if !stu_no_auth(p,n) {return stu_answer(q,1,255,6);}
        return stu_answer(q,1,0,2);
    }
    let host=p+272;let port=stu_target(p,n,host);
    if !port {return stu_answer(q,0,8,6);}
    return stu_start(s,q,host,port);
}

// One accept per listener per turn. Reject overload without allocating a
// channel. Check both endpoints before forwarding the actual peer address.
fn stu_accept(t,rule,now) {
    let fd=syscall(288,load64(rule+16),0,0,0x80800,0,0);
    if fd<0 {return fd== -11 || fd== -4 || fd== -103;}
    let w=t+256;
    if sfr_endpoint(fd,0,w)!=load64(rule+8) || cr_load32be(w+4)!=0x7f000001 {
        sn_close(fd);return 1;
    }
    let port=sfr_endpoint(fd,1,w);
    if !port {sn_close(fd);return 1;}
    let phase=1;if load64(rule)==1 {phase=3;}
    let q=stu_client(t,rule,fd,phase,now);
    if !q {sn_close(fd);return 1;}
    store64(q+64,port);sfr_origin(w,q+72);
    return 1;
}

// Track each remote offer by its stable channel handle. A slow connect
// must not tie up other remote listeners, local clients or a terminal.
fn stu_remote_match(rule,port) {
    return load64(rule)==2 && load64(rule+8)==port;
}
fn stu_remote_rule(t,port) {
    let i=0;
    while i<load64(t+8) {
        let rule=stu_rule(t,i);
        if stu_remote_match(rule,port) {return rule;}
        i=i+1;
    }
    return 0;
}
fn stu_dialing(t,handle) {
    let i=0;
    while i<stu_clients() {
        let q=load64(stu_slot(t,i));
        if q && load64(q+104)==handle {return 1;}
        i=i+1;
    }
    return 0;
}
fn stu_offers(t,now) {
    let s=load64(t);let i=0;
    while i<sc_limit() {
        let ch=load64(sc_table(s)+8*i);
        if ch && load64(ch+16)==3 {
            let rule=stu_remote_rule(t,load64(ch+224));
            let h=sc_handle(load64(ch));
            if rule && !stu_dialing(t,h) {
                let q=stu_client(t,rule,-1,4,now);
                if q {store64(q+104,h);}
                else if !ssh_remote_reply_handle(s,h,0) {return 0;}
            }
        }
        i=i+1;
    }
    return 1;
}

// Keep the directions independent. A local FIN can be observed only with
// an empty upload slot. A remote EOF becomes visible after the channel
// ring drains, and is propagated only after the download slot drains too.
fn stu_fin(sent,down,eof) {return !sent && !down && eof!=0;}
fn stu_relay(t,q) {
    let s=load64(t);let fd=load64(q);let up=stu_up(q);let down=stu_down(q);
    if !load64(down+8) && ssh_channel_pending(s)>0 {
        let n=ssh_channel_take(s,down+16,32768,q+56);
        if sfr_stage(down,n)!=1 || load64(q+56)!=0 {return -1;}
    }
    if load64(down+8) && sfr_send(fd,down)<0 {return 0;}
    if stu_fin(load64(q+48),load64(down+8),ssh_channel_eof(s)) {
        if syscall(48,fd,1,0,0,0,0)!=0 {return 0;}
        store64(q+48,1);
    }
    let closed=ssh_channel_closed(s);
    if !closed && !load64(q+40) {
        if !load64(up+8) {
            let got=sfr_recv(fd,up);
            if got<0 {return 0;}
            if got==2 {
                if !ssh_channel_send_eof(s) {return -1;}
                store64(q+40,1);
            }
        }
        if load64(up+8) && ssh_channel_capacity(s)>0 {
            let sent=ssh_channel_try_write(s,up+16+load64(up),load64(up+8));
            if sent<0 || (sent && sfr_advance(up,sent)!=1) {return -1;}
        }
    }
    if load64(q+48) && (closed || load64(q+40)) {return 0;}
    // Data in memory needs another turn even if neither fd is readable.
    if (!load64(down+8) && ssh_channel_pending(s)>0)
        || (load64(up+8) && ssh_channel_capacity(s)>0) {store64(t+16,1);}
    return 1;
}

// -1 session failure, 0 retire only this client, 1 still active.
fn stu_drive(t,q,now) {
    let s=load64(t);let phase=load64(q+24);
    if phase!=5 && now>=load64(q+32) {return 0;}
    if phase==1 || phase==2 || phase==6 {return stu_socks(s,q);}
    if phase==4 {
        let state=stu_dial(q,now,t+256);
        if state<0 {return 0;}
        if !state {return 1;}
        let h=load64(q+104);
        if !ssh_channel_select(s,0) || !ssh_remote_reply_handle(s,h,1) {return -1;}
        store64(q+104,0);store64(q+8,h);store64(q+24,5);
    }else {
        let rule=load64(q+16);let handle=load64(q+8);
        if !handle {return stu_start(s,q,rule+32,load64(rule+24));}
        if !ssh_channel_select(s,handle) {return -1;}
        if phase==3 {
            let state=ssh_channel_open_state(s);
            if !state {return 1;}
            if state!=1 {
                if !stu_abort(s,q) {return -1;}
                return stu_denied(q);
            }
            if load64(rule)==3 {
                if !stu_answer(q,0,0,5) {return -1;}
            }else {store64(q+24,5);}
        }
    }
    return stu_relay(t,q);
}

fn stu_events(phase,eof,closed,up,down) {
    if phase==5 {return sfr_events(eof,closed,up,down);}
    if phase==3 {return 0;}
    if phase==4 || down {return 4;}
    return 1;
}
fn stu_watch(t,fd,events) {
    if !events {return 1;}
    let n=load64(t+32);
    if n<0 || n>=stu_listeners()+stu_clients() || !sn_fd(fd) {return 0;}
    store64(t+336+n*8,fd|(events<<32));store64(t+32,n+1);
    return 1;
}
fn stu_schedule(t,q) {
    let phase=load64(q+24);
    if phase!=5 {
        let end=load64(q+32);
        if phase==4 {end=load64(q+96);}
        if !load64(t+24) || end<load64(t+24) {store64(t+24,end);}
    }
    let events=stu_events(phase,load64(q+40),ssh_channel_closed(load64(t)),
        load64(stu_up(q)+8),load64(stu_down(q)+8));
    return stu_watch(t,load64(q),events);
}
fn stu_step(t,now) {
    if now<0 {return 0;}
    cr_clear32(t+16);
    if !stu_offers(t,now) {return 0;}
    let i=0;
    while i<load64(t+8) {
        let rule=stu_rule(t,i);
        if load64(rule)!=2 {
            if !stu_accept(t,rule,now) || !stu_watch(t,load64(rule+16),1) {return 0;}
        }
        i=i+1;
    }
    i=0;
    while i<stu_clients() {
        let slot=stu_slot(t,i);let q=load64(slot);
        if q {
            let state=stu_drive(t,q,now);
            if state<0 {return 0;}
            if state {
                if !stu_schedule(t,q) {return 0;}
            }else if !stu_drop(load64(t),slot) {return 0;}
        }
        i=i+1;
    }
    return 1;
}
// No explicit SSH pump, OPEN wait or blocking local poll. Packet sends
// retain the shared transport's synchronous flush and rekey behavior.
fn ssh_tunnels_step(t) {
    if t<=0 || !stu_eligible(load64(t)) {return 0;}
    let s=load64(t);let saved=ssh_channel_current(s);
    let ok=stu_step(t,sn_clock(t+256));
    return ssh_channel_select(s,saved) && ok;
}

// Optionally append these local pollfds to the owner's vector after step.
// Provide 320 writable bytes and call wait after appending. The next step
// uses nonblocking I/O so no revents have to be copied back.
fn ssh_tunnels_pollfds(t,p) {
    if t<=0 || !cr_span(p,320) {return 0;}
    let n=load64(t+32);
    cr_copy(p,t+336,n*8);store64(t+40,1);
    return n;
}
fn stu_clip(ms,immediate,unwatched) {
    if immediate {return 0;}
    if unwatched && (ms<0 || ms>10) {return 10;}
    return ms;
}
fn ssh_tunnels_wait(t,ms) {
    if t<=0 {return ms;}
    let immediate=load64(t+16) || ssh_channel_queued(load64(t));
    let wait=sg_wait(ms,sn_clock(t+256),load64(t+24));
    return stu_clip(wait,immediate,load64(t+32) && !load64(t+40));
}

// Standalone -N loop. Wait on SSH, all active local endpoints, and a
// signalfd for HUP/INT/QUIT/TERM. Leave previously blocked signals alone.
fn stu_loop(t,s,sig) {
    let p=t+320;
    while 1 {
        if !ssh_tunnels_step(t) || !ssh_keepalive_tick(s) {return 0;}
        store64(p,sig|(1<<32));store64(p+8,ssh_fd(s)|(1<<32));
        store64(t+40,1);
        let ms=ssh_keepalive_wait(s,ssh_tunnels_wait(t,-1));
        let ready=syscall(7,p,2+load64(t+32),ms,0,0,0);
        if ready<0 && ready!= -4 {return 0;}
        if ready>=0 {
            if load8(p+6) {
                let r=syscall(0,sig,t+688,128,0,0,0);
                if r==128 {return 1;}
                if r!= -4 && r!= -11 {return 0;}
            }
            let events=load8(p+14);
            if events&32 {return 0;}
            if ssh_channel_queued(s) || (events&17) {
                if !ssh_channel_pump(s) {return 0;}
            }else if events&8 {return 0;}
        }
    }
    return 0;
}
fn stu_mask(blocked) {return 0x4007&(~blocked);}
fn ssh_tunnels_run(t) {
    if t<=0 || !load64(t+8) || !stu_eligible(load64(t)) {return 0;}
    let g=t+672;store64(g,stu_mask(0));
    if syscall(14,0,g,g+8,8,0,0)!=0 {return 0;}
    store64(g,stu_mask(load64(g+8)));
    let sig=syscall(289,-1,g,8,0x80800,0,0);
    let ok=0;
    if sig>=0 {
        ok=stu_loop(t,load64(t),sig);
        sn_close(sig);
    }
    return syscall(14,2,g+8,0,8,0,0)==0 && ok;
}
