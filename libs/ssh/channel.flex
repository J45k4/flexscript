import "channel-events.flex";

// Keep one deadline while waiting for a particular state transition.
// IGNORE, unrelated requests and rekeys cannot extend it indefinitely.
// A nonzero stop word ends the wait, e.g. EOF while waiting for data.
fn sc_wait_while(s,slot,value,stop) {
    if load64(slot)!=value || (stop && load64(stop)) {return 1;}
    let saved=load64(s+56);store64(s+56,st_deadline(s));
    let ok=1;
    while ok && load64(slot)==value && (!stop || !load64(stop)) {
        ok=ssh_channel_pump(s);
    }
    store64(s+56,saved);
    return ok;
}
// Only one listener operation is outstanding. Any probes already on the
// wire are acknowledged first. Cancelling also rejects outstanding offers
// for this listener before its port can be registered again.
fn sg_register(s,kind,port) {
    if !ssh_authenticated(s) || st_server(s) || port<0 || port>65535 {return 0;}
    let op=sg_operation(s);
    if load64(op) {return 0;}
    let name="tcpip-forward";
    if kind==1 {
        if !sg_port_slot(s,0) || (port && sg_port_slot(s,port)) {return 0;}
    }else {
        if kind!=2 || !port || !sg_port_slot(s,port) {return 0;}
        name="cancel-tcpip-forward";
    }
    let c=st_writer(s,80);
    sw_text(c,name);sw_byte(c,1);sw_text(c,"127.0.0.1");sw_word(c,port);
    store64(op,kind);store64(op+8,port);store64(op+16,0);
    if !st_message(s,c) || !sc_wait_while(s,op+16,0,0) {return 0;}
    let result=load64(op+16);store64(op,0);
    if result<1 {return 0;}
    if kind==2 {
        let i=0;
        while i<sc_limit() {
            let q=load64(sc_table(s)+8*i);
            if q && load64(q+16)==3 && load64(q+224)==port {
                if !sg_reject(s,load64(q+8)) || !sc_drop(s,q) {return 0;}
            }
            i=i+1;
        }
    }
    return result;
}
fn ssh_remote_listen(s,port) {return sg_register(s,1,port);}
fn ssh_remote_cancel(s,port) {return sg_register(s,2,port)>0;}

// Reads preserve the peer's stdout/stderr order. EOF only becomes visible
// once the queue has drained. A TCP hangup without CLOSE is a failure.
fn ssh_channel_read(s,out,capacity,stream) {
    let q=sc_get(s);
    if !q || load64(q+16)!=1 || capacity<=0 || !cr_span(out,capacity)
        || (stream && !cr_span(stream,8)) {return -1;}
    if !sc_wait_while(s,q+64,0,q+80) {return -1;}
    return ssh_channel_take(s,out,capacity,stream);
}
// KEX may have picked up channel events before the peer's KEXINIT.
// Process them before spending credit, even when the window was large.
// In particular, a deferred CLOSE must stop the write immediately.
fn sc_prepare_write(s,q) {
    if load64(q+72) || load64(q+88) || load64(q+96) || !st_maintain(s) {return 0;}
    while ssh_channel_queued(s) {
        if !ssh_channel_pump(s) || load64(q+96) {return 0;}
    }
    return 1;
}
fn sc_send_part(s,q,p,n,stream) {
    let c=sc_writer(s,q,94+stream);
    if stream {sw_word(c,1);}
    if !sw_string(c,p,n) || !st_send(s,st_out(s),sw_size(c)) {return 0;}
    store64(q+24,load64(q+24)-n);
    return 1;
}
// Send at most one packet without waiting for window credit or consuming
// another channel's events. Socket writes and KEX keep the session timeout.
fn ssh_channel_try_write(s,p,n) {
    let q=sc_get(s);
    if !q || load64(q+16)!=1 || load64(q+72) || load64(q+88) || load64(q+96)
        || load64(q+176) || !cr_span(p,n) {return -1;}
    if !n {return 0;}
    if !st_maintain(s) {return -1;}
    if ssh_channel_queued(s) {return 0;}
    let count=ssh_channel_capacity(s);
    if count>n {count=n;}
    if count && !sc_send_part(s,q,p,count,0) {return -1;}
    return count;
}
fn sc_write(s,p,n,stream) {
    let q=sc_get(s);
    if !q || load64(q+16)!=1 || load64(q+176) || !cr_span(p,n) {return 0;}
    while n>0 {
        if !sc_prepare_write(s,q) {return 0;}
        let count=ssh_channel_capacity(s);
        if !count {
            if !sc_wait_while(s,q+24,0,q+96) {return 0;}
        }else {
            if count>n {count=n;}
            if !sc_send_part(s,q,p,count,stream) {return 0;}
            p=p+count;n=n-count;
        }
    }
    return 1;
}
fn ssh_channel_write(s,buf,n) {return sc_write(s,buf,n,0);}
fn sc_finish(s,discard) {
    let q=sc_get(s);
    if !q {return ssh_authenticated(s);}
    // Synchronous callers retain ownership until OPEN is resolved. Only
    // ssh_channel_abort may leave an abandoned channel in the table.
    if !load64(q+16) && !sc_wait_while(s,q+16,0,0) {return 0;}
    if load64(q+16)!=1 {return sc_release(s);}
    if discard && !sc_close(s,q) {return 0;}
    let stop=0;if !discard {stop=q+64;}
    if !sc_wait_while(s,q+96,0,stop) {return 0;}
    if !discard && load64(q+64) {return 0;}
    return sc_release(s);
}
fn ssh_channel_finish(s) {return sc_finish(s,0);}
fn ssh_channel_close(s) {return sc_finish(s,1);}

fn sc_start(s,host,port,origin,origin_port) {
    let q=sc_allocate(s,0);if !q {return 0;}
    let c=st_writer(s,90);
    if host {sw_text(c,"direct-tcpip");store64(q+120,1);}
    else {sw_text(c,"session");}
    sw_word(c,load64(q));sw_word(c,sc_window());sw_word(c,sc_packet());
    if host {
        sw_text(c,host);sw_word(c,port);sw_text(c,origin);sw_word(c,origin_port);
    }
    if !st_message(s,c) {return 0;}
    return q;
}
fn sc_open(s,host,port,origin,origin_port) {
    let q=sc_start(s,host,port,origin,origin_port);if !q {return 0;}
    if !sc_wait_while(s,q+16,0,0) {return 0;}
    if load64(q+16)!=1 {sc_release(s);return 0;}
    return q;
}
fn sc_direct_ok(host,port,origin,origin_port) {
    if port<1 || port>65535 || origin_port<0 || origin_port>65535 || sw_len(host)<1
        || sw_len(host)>255 || sw_len(origin)<1 || sw_len(origin)>255 {return 0;}
    return 1;
}
fn ssh_channel_direct_start(s,host,port,origin,origin_port) {
    return sc_direct_ok(host,port,origin,origin_port) && sc_start(s,host,port,origin,origin_port)!=0;
}
fn ssh_channel_direct(s,host,port,origin,origin_port) {
    return sc_direct_ok(host,port,origin,origin_port) && sc_open(s,host,port,origin,origin_port)!=0;
}
fn sc_request_start(s,q,name,reply) {
    let c=sc_writer(s,q,98);
    sw_text(c,name);sw_byte(c,reply);
    return c;
}
fn sc_wait_request(s,q,c) {
    store64(q+104,1);
    if !st_message(s,c) {return 0;}
    if !sc_wait_while(s,q+104,1,q+96) {return 0;}
    let accepted=load64(q+104)==2;
    store64(q+104,0);
    if !accepted {ssh_channel_close(s);}
    return accepted;
}
fn sc_run(s,name,value) {
    let size=sw_len(value);
    if size<=0 || size>32768 {return 0;}
    let q=sc_open(s,0,0,0,0);if !q {return 0;}
    let c=sc_request_start(s,q,name,1);
    sw_string(c,value,size);
    return sc_wait_request(s,q,c);
}
fn ssh_channel_exec(s,command) {return sc_run(s,"exec",command);}
fn ssh_channel_subsystem(s,name) {return sc_run(s,"subsystem",name);}
fn sc_size_ok(cols,rows) {return cols>=1 && cols<=65535 && rows>=1 && rows<=65535;}
fn sc_put_size(c,cols,rows) {
    return sw_word(c,cols) && sw_word(c,rows) && sw_word(c,0) && sw_word(c,0);
}
// Either an exec request or a shell may be used with or without a PTY.
fn ssh_channel_session(s,command,term,cols,rows) {
    if command && (sw_len(command)<1 || sw_len(command)>32768) {return 0;}
    if term && (sw_len(term)<1 || sw_len(term)>255 || !sc_size_ok(cols,rows)) {return 0;}
    let q=sc_open(s,0,0,0,0);if !q {return 0;}
    if term {
        let c=sc_request_start(s,q,"pty-req",1);
        sw_text(c,term);sc_put_size(c,cols,rows);
        sw_word(c,1);sw_byte(c,0); // TTY_OP_END, use server defaults.
        if !sc_wait_request(s,q,c) {return 0;}
        store64(q+168,1);
    }
    if command {
        let c=sc_request_start(s,q,"exec",1);
        sw_text(c,command);
        return sc_wait_request(s,q,c);
    }
    return sc_wait_request(s,q,sc_request_start(s,q,"shell",1));
}
fn ssh_channel_shell(s,term,cols,rows) {
    return term>0 && ssh_channel_session(s,0,term,cols,rows);
}
fn ssh_channel_resize(s,cols,rows) {
    let q=sc_get(s);
    if !q || st_server(s) || !load64(q+168) || load64(q+88) || !sc_size_ok(cols,rows) {return 0;}
    let c=sc_request_start(s,q,"window-change",0);
    return sc_put_size(c,cols,rows) && st_message(s,c);
}
