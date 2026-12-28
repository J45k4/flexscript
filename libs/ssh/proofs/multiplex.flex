import "../channel.flex";

// Four groups of eight channel pointers precede the listener ports.
// The wait state, timers and authenticated username must stay disjoint.
ensures result==32;
fn mux_prove_layout() {
    let s=4096;
    let count=sc_limit();let channels=sc_table(s);let ports=sg_ports(s);
    let op=sg_operation(s);let clock=sg_clock(s);let end=st_size();
    let window=sc_window();let size=sc_size();
    assert count==4*8 && channels+8*count<=ports;
    assert ports+64<=op && op+24<=clock;
    assert clock+32<=s+596992 && 596992+256<=end;
    assert 512+32769<=36864 && 36864+window<=299008;
    assert 299008+window<=size;
    return count;
}

requires readable_bytes(p,64);
reads bytes(p,64);
modifies nothing;
ensures result==(!load64(p) && !load64(p+8) && !load64(p+16) && !load64(p+24)
    && !load64(p+32) && !load64(p+40) && !load64(p+48) && !load64(p+56));
fn mux_prove_empty(p) {return sg_empty8(p);}

// The zero handle is reserved for deselection. No accepted 32-bit wire id
// can become zero, negative, or collide with a distinct accepted id.
ensures (result!=0)==(id>=0 && id<=0xffffffff);
ensures !result || (result>=1 && result<=0x100000000 && result-1==id);
fn mux_prove_handle(id) {return sc_handle(id);}

requires a>=0 && a<=0xffffffff && b>=0 && b<=0xffffffff;
ensures result==(a==b);
fn mux_prove_unique(a,b) {return sc_handle(a)==sc_handle(b);}

// Two channels with distinct model addresses. A status for the inactive
// channel cannot alter the selection or the selected channel's result.
// Duplicate or malformed messages leave the complete result unchanged.
requires writable_bytes(4096,136) && writable_bytes(8192,216) && writable_bytes(12288,216);
requires status>=0 && status<=0xffffffff;
reads bytes(4096,136),bytes(8192,216),bytes(12288,216);
modifies bytes(4208,8),bytes(4224,8),bytes(12400,8),bytes(12496,8);
ensures result==(!old(load64(12400)) && left==0);
ensures load64(8304)==old(load64(8304)) && load64(8400)==old(load64(8400));
ensures !result || (load64(12400)==1 && load64(12496)==status);
ensures result || (load64(12400)==old(load64(12400)) && load64(12496)==old(load64(12496)));
ensures !selected || load64(4208)==12288;
ensures selected || (load64(4208)==8192 && load64(4224)==load64(8400));
ensures !selected || load64(4224)==load64(12496);
fn mux_prove_status(selected,status,left) {
    let q=8192;if selected {q=12288;}
    sc_select(4096,q);
    return sc_status(4096,12288,status,left);
}

// The unauthenticated state may comprise just the session prefix.
// Even arbitrary handles, ports and data cannot trigger allocation or I/O.
requires writable_bytes(4096,40);
reads bytes(4096,40);
modifies bytes(4128,8);
ensures result==0;
fn mux_prove_gate(handle,port,ms,cap,p,n) {
    store64(4128,2);
    let written=ssh_channel_try_write(4096,p,n);
    assert written== -1;
    return ssh_channel_select(4096,handle) | ssh_channel_abort(4096)
        | ssh_remote_listen(4096,port) | ssh_remote_cancel(4096,port)
        | ssh_remote_pending(4096) | ssh_remote_reply_handle(4096,handle,1)
        | ssh_set_keepalive(4096,ms,cap) | ssh_keepalive_tick(4096);
}

ensures result==(port>=1 && port<=65535);
fn mux_prove_port(port) {return sg_port_ok(port);}

ensures result==(ms>=0 && ms<=2147483647 && count>=1 && count<=1000);
fn mux_prove_options(ms,count) {return sg_options(ms,count);}

ensures result==0;
fn mux_prove_disabled(now) {return sg_next(now,0);}

// The general no-overflow and monotonicity theorem for sn_deadline is in
// net.flex. Check both branches of its keepalive call site separately.
requires now>=0 && interval>0 && interval<=0x7fffffffffffffff-now;
ensures result==now+interval;
fn mux_prove_deadline(now,interval) {return sg_next(now,interval);}

requires interval>0 && (now<0 || interval>0x7fffffffffffffff-now);
ensures result== -1;
fn mux_prove_bad_clock(now,interval) {return sg_next(now,interval);}

requires timeout>= -1 && timeout<=2147483647 && deadline>=0;
ensures !deadline || (result>=0 && result<=2147483647);
ensures deadline || result==timeout;
ensures timeout<0 || result<=timeout;
ensures !deadline || (now>=0 && now<deadline) || result==0;
ensures !deadline || now<0 || now>=deadline || result<=deadline-now;
fn mux_prove_wait(timeout,now,deadline) {return sg_wait(timeout,now,deadline);}

requires deadline>=0 && count>=0 && max>=1 && max<=1000;
ensures result>= -1 && result<=1;
ensures (result==1)==(deadline!=0 && now>=deadline && count<max);
ensures (result== -1)==(deadline!=0 && (now<0 || (now>=deadline && count>=max)));
ensures !deadline || result!=1 || count+1<=max;
fn mux_prove_tick(now,deadline,count,max) {return sg_tick(now,deadline,count,max);}
