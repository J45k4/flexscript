// RFC 4254 connection-wide requests. Replies carry no ID. Serialize the
// listener operations and consume earlier probe replies in their wire order.
// Never turn an unsolicited server OPEN into a connection to a peer-chosen
// destination. Only an exact, previously registered loopback port is offered.
import "channel-state.flex";

// s+595200 eight remote ports, +595264 operation (1 listen, 2 cancel),
// +595272 requested port, +595280 result (0 pending, -1 refused, else port).
// s+595968 interval ms, +8 max outstanding, +16 deadline, +24 outstanding.
fn sg_ports(s) {return s+595200;}
fn sg_operation(s) {return s+595264;}
fn sg_clock(s) {return s+595968;}
// A selected channel is only a borrowed view. Deselecting a channel
// cannot make its session available for an exclusive relay or master.
fn sg_empty8(p) {
    let a=load64(p)|load64(p+8)|load64(p+16)|load64(p+24);
    let b=load64(p+32)|load64(p+40)|load64(p+48)|load64(p+56);
    return !(a|b);
}
fn sg_idle(s) {
    let i=0;
    while i<sc_limit() {
        if !sg_empty8(sc_table(s)+8*i) {return 0;}
        i=i+8;
    }
    return sg_empty8(sg_ports(s)) && !load64(sg_operation(s));
}
fn sg_port_slot(s,port) {
    let i=0;
    while i<8 {
        let slot=sg_ports(s)+i*8;
        if load64(slot)==port {return slot;}
        i=i+1;
    }
    return 0;
}
fn sg_port_ok(port) {return port>0 && port<=65535;}
fn sg_options(interval,count) {
    return interval>=0 && interval<=2147483647 && count>=1 && count<=1000;
}
fn sg_next(now,interval) {
    if !interval {return 0;}
    return sn_deadline(now,interval);
}
fn ssh_set_keepalive(s,interval_ms,count_max) {
    if !ssh_authenticated(s) || st_server(s) || !sg_options(interval_ms,count_max) {return 0;}
    let p=sg_clock(s);
    if load64(p+24) {return 0;}
    let next=sg_next(sn_now(),interval_ms);
    if next<0 {return 0;}
    store64(p,interval_ms);store64(p+8,count_max);store64(p+16,next);
    return 1;
}
fn sg_wait(ms,now,deadline) {
    if !deadline {return ms;}
    let left=sn_left(now,deadline);
    if ms<0 || left<ms {return left;}
    return ms;
}
fn ssh_keepalive_wait(s,ms) {
    if !ssh_authenticated(s) {return 0;}
    let when=load64(sg_clock(s)+16);
    if !when {return ms;}
    return sg_wait(ms,sn_now(),when);
}
// New authenticated inbound traffic postpones the next probe. Only an
// actual reply retires a probe, so acknowledgements cannot be misattributed.
fn sg_activity(s) {
    let p=sg_clock(s);let interval=load64(p);
    if !interval {return 1;}
    let next=sg_next(sn_now(),interval);
    if next<0 {return st_fail(s,"SSH keepalive clock failed");}
    store64(p+16,next);return 1;
}
fn sg_tick(now,deadline,outstanding,maximum) {
    if !deadline {return 0;}
    if now<0 {return -1;}
    if now<deadline {return 0;}
    if outstanding>=maximum {return -1;}
    return 1;
}
fn ssh_keepalive_tick(s) {
    if !ssh_authenticated(s) {return 0;}
    let p=sg_clock(s);
    if !load64(p) || load64(sg_operation(s)) || ssh_channel_queued(s) {return 1;}
    let decision=sg_tick(sn_now(),load64(p+16),load64(p+24),load64(p+8));
    if decision<0 {return st_fail(s,"SSH keepalive timed out");}
    if !decision {return 1;}
    let c=st_writer(s,80);
    sw_text(c,"keepalive@openssh.com");sw_byte(c,1);
    if !st_message(s,c) {return 0;}
    store64(p+24,load64(p+24)+1);
    return sg_activity(s);
}
fn sg_result(s,c,success) {
    let p=sg_clock(s);
    if load64(p+24) {
        if sw_left(c)!=0 {return 0;}
        store64(p+24,load64(p+24)-1);return 1;
    }
    let op=sg_operation(s);let kind=load64(op);
    if !kind || load64(op+16) {return 0;}
    if !success {
        if sw_left(c)!=0 {return 0;}
        store64(op+16,-1);return 1;
    }
    let port=load64(op+8);
    if kind==1 && !port {port=sw_get32(c);}
    if !sg_port_ok(port) || sw_left(c)!=0 {return 0;}
    // Publish before reading the next packet. A server may send the first
    // forwarded connection immediately after acknowledging registration.
    let slot=sg_port_slot(s,port);
    if kind==1 {
        if slot {return 0;}
        slot=sg_port_slot(s,0);if !slot {return 0;}
        store64(slot,port);
    }else {
        if !slot {return 0;}
        store64(slot,0);
    }
    store64(op+16,port);
    return 1;
}
fn sg_reject(s,peer) {
    let c=st_writer(s,92);sw_word(c,peer);sw_word(c,1);
    sw_text(c,"Channel not available");sw_text(c,"");
    return st_message(s,c);
}
fn sg_confirm(s,q) {
    let c=sc_writer(s,q,91);
    sw_word(c,load64(q));sw_word(c,sc_window());sw_word(c,sc_packet());
    return st_message(s,c);
}
fn sg_offer(s,c,peer,window,max) {
    let match=sw_match(c,"127.0.0.1");let port=sw_get32(c);
    let origin=sw_field(c);let size=sw_length(c);let origin_port=sw_get32(c);
    if !origin || size<1 || size>255 || origin_port>65535 || sw_left(c)!=0 || !max {return 0;}
    if !match || !sg_port_ok(port) || !sg_port_slot(s,port) {return sg_reject(s,peer);}
    let q=sc_reserve(s);
    if !q {return sg_reject(s,peer);}
    if !sc_establish(q,peer,window,max) {return 0;}
    store64(q+16,3);store64(q+120,1);store64(q+224,port);
    return 1;
}
fn sg_pending(s) {
    if !ssh_authenticated(s) || st_server(s) {return 0;}
    let i=0;let first=0;
    while i<sc_limit() {
        let q=load64(sc_table(s)+i*8);
        if q && load64(q+16)==3 && (!first || load64(q)<load64(first)) {first=q;}
        i=i+1;
    }
    return first;
}
fn ssh_remote_pending(s) {
    let q=sg_pending(s);
    if !q {return 0;}
    return load64(q+224);
}
fn ssh_remote_reply_handle(s,handle,accept) {
    if !ssh_authenticated(s) || st_server(s) || handle<1 || handle>0x100000000 {return 0;}
    let q=sc_lookup(s,handle-1);
    if !q || load64(q+16)!=3 {return 0;}
    if !accept {return sg_reject(s,load64(q+8)) && sc_drop(s,q);}
    if accept!=1 || sc_get(s) || !sg_port_slot(s,load64(q+224)) {return 0;}
    store64(q+16,1);
    return sg_confirm(s,q) && sc_select(s,q);
}
fn ssh_remote_reply(s,accept) {
    let q=sg_pending(s);
    return q && ssh_remote_reply_handle(s,sc_handle(load64(q)),accept);
}
