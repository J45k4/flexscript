// Feed authenticated payloads directly into the connection dispatcher.
// No socket is needed for events which do not demand a reply.
import "../channel.flex";

fn mx_message(s,kind,id) {
    let c=sw_begin(s+896,st_in(s),256);
    sw_byte(c,kind);sw_word(c,id);return c;
}
fn mx_data(s,id,stream,data) {
    let c=mx_message(s,94+stream,id);
    if stream {sw_word(c,1);}
    return sw_text(c,data) && sc_dispatch(s,sw_size(c));
}
fn mx_status(s,id,status) {
    let c=mx_message(s,98,id);
    sw_text(c,"exit-status");sw_byte(c,0);sw_word(c,status);
    return sc_dispatch(s,sw_size(c));
}
fn mx_pair(s,p) {
    let a=sc_allocate(s,0);
    if !a || !sc_establish(a,45,117,512) || ssh_channel_current(s)!=1
        || sc_allocate(s,0) || !ssh_channel_select(s,0) {return 1;}
    let b=sc_allocate(s,0);if !b || ssh_channel_current(s)!=2 {return 2;}
    let c=mx_message(s,91,1);sw_word(c,45);sw_word(c,600);sw_word(c,100);
    if sc_dispatch(s,sw_size(c)) || load64(b+16) {return 3;}
    cr_store32be(st_in(s)+5,46);
    if !sc_dispatch(s,sw_size(c)) || ssh_channel_open_state(s)!=1 {return 4;}
    if !mx_data(s,0,1,"failure") || !mx_data(s,1,0,"output")
        || !mx_data(s,0,0,"next") || mx_data(s,2,0,"bad") {return 5;}
    if !mx_status(s,0,29) || ssh_exit_status(s)!= -1 || mx_status(s,0,11)
        || !mx_status(s,1,7) || ssh_exit_status(s)!=7 {return 6;}
    if ssh_channel_select(s,3) || ssh_channel_select(s,-1) || ssh_channel_select(s,0x100000001)
        || ssh_channel_current(s)!=2 || ssh_channel_pending(s)!=6
        || ssh_channel_capacity(s)!=100 || ssh_channel_take(s,p,256,p+256)!=6
        || load64(p+256) || !crypto_equal(p,"output",6) {return 7;}
    if !ssh_channel_select(s,1) || ssh_exit_status(s)!=29 || ssh_channel_pending(s)!=11
        || ssh_channel_capacity(s)!=117 || ssh_channel_take(s,p,256,p+256)!=7
        || load64(p+256)!=1 || !crypto_equal(p,"failure",7) {return 8;}
    c=mx_message(s,96,0);
    if !sc_dispatch(s,sw_size(c)) || sc_dispatch(s,sw_size(c)) || mx_data(s,0,0,"late")
        || ssh_channel_eof(s) || ssh_channel_take(s,p,256,p+256)!=4
        || load64(p+256) || !crypto_equal(p,"next",4) || !ssh_channel_eof(s) {return 9;}
    // An old ID cannot name the next channel occupying its storage slot.
    if !sc_release(s) || ssh_channel_select(s,1) || !sc_allocate(s,0)
        || ssh_channel_current(s)!=3 || mx_status(s,0,42) || ssh_exit_status(s)!= -1 {return 10;}
    if !ssh_channel_abort(s) || ssh_channel_select(s,3) {return 11;}
    c=mx_message(s,92,2);sw_word(c,1);sw_text(c,"rejected");sw_text(c,"");
    if !sc_dispatch(s,sw_size(c)) || sc_lookup(s,2) || !ssh_channel_select(s,2)
        || ssh_exit_status(s)!=7 || !sc_release(s) {return 12;}
    return 0;
}
fn mx_limits(s) {
    let i=0;
    while i<sc_limit() {
        let q=sc_reserve(s);
        if !q || sc_lookup(s,3+i)!=q {return 13;}
        i=i+1;
    }
    if sc_reserve(s) {return 14;}
    i=0;
    while i<sc_limit() {
        if !ssh_channel_select(s,i+4) || !sc_release(s) {return 15;}
        i=i+1;
    }
    store64(s+120,0xffffffff);
    if !sc_allocate(s,0) || ssh_channel_current(s)!=0x100000000
        || !ssh_channel_select(s,0x100000000) || !sc_release(s) || sc_reserve(s) {return 16;}
    return 0;
}
fn mx_global(s) {
    if ssh_set_keepalive(s,-1,1) || ssh_set_keepalive(s,100,0)
        || !ssh_set_keepalive(s,100,2) || ssh_keepalive_wait(s,10)>10 {return 17;}
    let clock=sg_clock(s);let op=sg_operation(s);
    store64(clock+24,2);store64(op,1);
    // Two probes followed by an ephemeral remote listen operation. A
    // malformed reply cannot publish its port or consume a pending reply.
    store8(st_in(s),81);cr_store32be(st_in(s)+1,34567);
    if sc_dispatch(s,5) || load64(clock+24)!=2 || sg_port_slot(s,34567) {return 18;}
    if !sc_dispatch(s,1) || load64(clock+24)!=1 || load64(op+16) {return 19;}
    store8(st_in(s),82);
    if !sc_dispatch(s,1) || load64(clock+24) || load64(op+16) {return 20;}
    store8(st_in(s),81);
    if sc_dispatch(s,1) || !sc_dispatch(s,5) || !sg_port_slot(s,34567)
        || load64(op+16)!=34567 || sc_dispatch(s,5) {return 21;}
    let c=sw_begin(s+896,st_in(s),256);
    sw_byte(c,90);sw_text(c,"forwarded-tcpip");sw_word(c,1234);sw_word(c,8192);
    sw_word(c,2048);sw_text(c,"127.0.0.1");sw_word(c,34567);
    sw_text(c,"127.0.0.1");sw_word(c,34568);
    if sc_dispatch(s,sw_size(c)-1) || ssh_remote_pending(s) || !sc_dispatch(s,sw_size(c))
        || ssh_remote_pending(s)!=34567 || ssh_channel_select(s,1)
        || ssh_remote_reply_handle(s,2,1) || sc_dispatch(s,sw_size(c)) {return 22;}
    let q=sg_pending(s);
    if !q || !sc_drop(s,q) || ssh_remote_pending(s) {return 23;}
    store64(op,2);store64(op+8,34567);store64(op+16,0);
    store8(st_in(s),81);
    if !sc_dispatch(s,1) || sg_port_slot(s,34567) || sc_dispatch(s,1) {return 24;}
    // At the first elapsed deadline beyond the unanswered limit, stop the
    // transport and retire traffic keys without trying another write.
    store64(op,0);store64(clock+16,1);store64(clock+24,2);
    store64(st_tx(s),1234);store64(st_rx(s),5678);
    if ssh_set_keepalive(s,0,1) || ssh_keepalive_wait(s,-1)!=0 || ssh_keepalive_tick(s)
        || st_live(s) || ssh_authenticated(s) || load64(st_tx(s)) || load64(st_rx(s))
        || !sw_eq(ssh_error(s),sw_len(ssh_error(s)),"SSH keepalive timed out") {return 26;}
    return 0;
}
fn main() {
    let s=cr_alloc(st_size());let p=cr_alloc(264);
    if !s || !p {return 25;}
    store64(s,-1);store64(s+32,3);
    let code=mx_pair(s,p);
    if !code {code=mx_limits(s);}
    store64(s+120,0);
    if !code {code=mx_global(s);}
    cr_free(p,264);ssh_close(s);
    return code;
}
