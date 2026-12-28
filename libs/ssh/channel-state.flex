// RFC 4254. One selected channel, up to 32 live on a transport. Never size a
// buffer using the peer's advertised window. Every byte consumes one unit
// of local receive credit until the application actually consumes it.
import "auth.flex";

// q+0 local id, 8 remote id, 16 state (0 opening, 1 open, 2 refused, 3 offered),
// 24 send credit, 32 peer packet limit, 40 local credit, 48 credit owed,
// 56 ring head, 64 ring size, 72/80 sent/received EOF, 88/96 sent/received
// close, 104 request state (1 waiting, 2 success, 3 failure), 112 exit seen,
// 120 direct-tcpip, 128 server request type, 136 command length,
// 144/152 columns/rows, 160 term length, 168 PTY accepted, 176 pending
// authorization, 184 want reply, 192 permit PTY, 200 exit signal, 208 status,
// 216 abandoned (release on close), 224 remote listener port,
// 256 term (256), 512 command (32769), 36864 data, 299008 stream tags.
// A byte-tagged ring bounds metadata even for alternating one-byte writes.
fn sc_window() {return 262144;}
fn sc_packet() {return 32768;}
fn sc_get(s) {
    if !ssh_authenticated(s) {return 0;}
    return load64(s+112);
}
// s+112 is a borrowed selection. The table owns the allocations, including
// closing channels that a caller has abandoned. IDs never wrap or get
// recycled, so stale handles cannot address a later occupant of a slot.
fn sc_handle(id) {
    if id<0 || id>0xffffffff {return 0;}
    return id+1;
}
fn sc_slot(s,id) {
    let i=0;
    while i<sc_limit() {
        let slot=sc_table(s)+8*i;let q=load64(slot);
        if id== -1 {
            if !q {return slot;}
        }else if q && load64(q)==id {return slot;}
        i=i+1;
    }
    return 0;
}
fn sc_lookup(s,id) {
    if !sc_handle(id) {return 0;}
    let slot=sc_slot(s,id);
    if !slot {return 0;}
    return load64(slot);
}
fn sc_peer_available(s,peer) {
    let i=0;
    while i<sc_limit() {
        let q=load64(sc_table(s)+8*i);
        if q && (load64(q+16)==1 || load64(q+16)==3)
            && !load64(q+96) && load64(q+8)==peer {return 0;}
        i=i+1;
    }
    return 1;
}
fn sc_select(s,q) {
    store64(s+112,q);
    if q {store64(s+128,load64(q+208));}
    else {store64(s+128,-1);}
    return 1;
}
fn ssh_channel_current(s) {
    let q=sc_get(s);
    if !q {return 0;}
    return sc_handle(load64(q));
}
fn ssh_channel_select(s,handle) {
    if !ssh_authenticated(s) || handle<0 || handle>0x100000000 {return 0;}
    if !handle {return sc_select(s,0);}
    let q=sc_lookup(s,handle-1);
    if !q || load64(q+216) || load64(q+16)==3 {return 0;}
    return sc_select(s,q);
}
fn ssh_channel_open_state(s) {
    let q=sc_get(s);if !q {return -1;}
    return load64(q+16);
}
fn sc_reserve(s) {
    if !sc_handle(load64(s+120)) {return 0;}
    let slot=sc_slot(s,-1);if !slot {return 0;}
    let q=cr_alloc(sc_size());if !q {return 0;}
    store64(slot,q);
    store64(q,load64(s+120));store64(s+120,load64(s+120)+1);
    store64(q+40,sc_window());store64(q+208,-1);
    return q;
}
fn sc_allocate(s,server) {
    if !ssh_authenticated(s) || st_server(s)!=server || load64(s+112) {return 0;}
    let q=sc_reserve(s);
    if q {sc_select(s,q);}
    return q;
}
fn sc_drop(s,q) {
    let slot=sc_slot(s,load64(q));
    if !slot || load64(slot)!=q {return 0;}
    if load64(s+112)==q {store64(s+112,0);}
    store64(slot,0);cr_free(q,sc_size());
    return 1;
}
fn sc_release(s) {
    let q=sc_get(s);
    return q && sc_drop(s,q);
}
fn sc_establish(q,peer,window,packet) {
    if load64(q+16) || !packet {return 0;}
    store64(q+8,peer);store64(q+16,1);
    store64(q+24,window);store64(q+32,packet);return 1;
}
fn sc_writer(s,q,type) {
    let c=st_writer(s,type);sw_word(c,load64(q+8));return c;
}
fn sc_empty(s,q,type) {return st_message(s,sc_writer(s,q,type));}
fn ssh_exit_status(s) {if !ssh_authenticated(s) {return -1;}return load64(s+128);}
fn ssh_channel_closed(s) {
    let q=sc_get(s);
    return !q || load64(q+96)!=0;
}
fn ssh_channel_pending(s) {
    let q=sc_get(s);if !q {return -1;}
    return load64(q+64);
}
fn ssh_channel_eof(s) {
    let q=sc_get(s);
    return q && load64(q+80) && !load64(q+64);
}
fn sc_credit(window,increment) {
    if window<0 || window>0xffffffff || increment<0 || increment>0xffffffff-window {return -1;}
    return window+increment;
}
// Checked summary used by the session-level send policy.
reads nothing;
modifies nothing;
ensures result>=0 && result<=32768;
ensures (result>0)==(old(credit)>0 && packet>0);
ensures !result || (result<=old(credit) && result<=packet);
ensures !result || result==old(credit) || result==packet || result==32768;
fn sc_capacity(credit,packet) {
    if credit<=0 || packet<=0 {return 0;}
    if credit>packet {credit=packet;}
    if credit>sc_packet() {return sc_packet();}
    return credit;
}
fn ssh_channel_capacity(s) {
    if !ssh_authenticated(s) {return 0;}
    let q=load64(s+112);
    if !q || load64(q+16)!=1 || load64(q+72) || load64(q+88) || load64(q+96) || load64(q+176) {return 0;}
    return sc_capacity(load64(q+24),load64(q+32));
}
fn sc_can_receive(window,used,n) {
    return window>=0 && window<=sc_window() && used>=0 && used<=sc_window()-window
        && n>=0 && n<=sc_packet() && n<=window;
}
fn sc_index(head,used) {return (head+used)&262143;}
fn sc_part(at,n) {
    if n>sc_window()-at {return sc_window()-at;}
    return n;
}
fn sc_enqueue(q,stream,p,n) {
    let used=load64(q+64);let window=load64(q+40);
    if load64(q+80) || !sc_can_receive(window,used,n) {return 0;}
    let at=sc_index(load64(q+56),used);let first=sc_part(at,n);
    cr_copy(q+36864+at,p,first);cr_fill(q+299008+at,stream,first);
    if n>first {
        cr_copy(q+36864,p+first,n-first);cr_fill(q+299008,stream,n-first);
    }
    store64(q+40,window-n);store64(q+64,used+n);
    return 1;
}
fn sc_dequeue(q,out,capacity,stream) {
    let used=load64(q+64);if !used {return 0;}
    let at=load64(q+56);let n=sc_part(at,used);
    if n>capacity {n=capacity;}
    let tags=q+299008+at;let kind=load8(tags);
    let count=1;
    while count<n && load8(tags+count)==kind {count=count+1;}
    if stream {store64(stream,kind);}
    cr_copy(out,q+36864+at,count);
    store64(q+56,sc_index(at,count));store64(q+64,used-count);
    store64(q+48,load64(q+48)+count);
    return count;
}
fn sc_ack(s,q) {
    let owed=load64(q+48);
    if owed<131072 || load64(q+80) || load64(q+88) {return 1;}
    let c=sc_writer(s,q,93);sw_word(c,owed);
    if !st_message(s,c) {return 0;}
    store64(q+40,load64(q+40)+owed);store64(q+48,0);
    return 1;
}
fn ssh_channel_take(s,out,capacity,stream) {
    let q=sc_get(s);
    if !q || capacity<=0 || !cr_span(out,capacity) || (stream && !cr_span(stream,8)) {return -1;}
    let n=sc_dequeue(q,out,capacity,stream);
    if n && !sc_ack(s,q) {return -1;}
    return n;
}
fn sc_eof(s,q) {
    if load64(q+72) || load64(q+88) {return 1;}
    if !sc_empty(s,q,96) {return 0;}
    store64(q+72,1);return 1;
}
fn ssh_channel_send_eof(s) {
    let q=sc_get(s);
    return q && load64(q+16)==1 && !load64(q+176) && sc_eof(s,q);
}
fn sc_close(s,q) {
    if load64(q+88) {return 1;}
    store64(q+88,1);
    return sc_empty(s,q,97);
}
// Asynchronous teardown keeps an in-flight OPEN or CLOSE routable while
// other channels make progress. Late data still consumes bounded credit.
fn sc_retire(s,q) {
    if load64(q+16)==2 || load64(q+96) {return sc_drop(s,q);}
    if load64(q+16)==1 {return sc_close(s,q);}
    return load64(q+16)==0;
}
fn ssh_channel_abort(s) {
    let q=sc_get(s);if !q {return 0;}
    store64(q+216,1);sc_select(s,0);
    return sc_retire(s,q);
}
