// Model authenticated channel traffic using only private socketpairs. The
// transfer queues are the same ones filled by a rekey. No real credentials,
// executable commands, or external network access participate in this test.
import "../control.flex";

fn lc_pair(w) {return !syscall(53,1,0x80801,0,w,0,0);}
fn lc_session(w) {
    if !lc_pair(w) {return 0;}
    let s=st_new(cr_load32le(w),0,3000);
    if s {store64(s+32,3);store64(s+72,sn_now());}
    return s;
}
fn lc_close(s,w) {ssh_close(s);sn_close(cr_load32le(w+4));return 0;}
fn lc_event(s,kind,id) {
    let c=sw_begin(s+928,st_in(s),256);
    sw_byte(c,kind);sw_word(c,id);return c;
}
fn lc_queue(s,c) {return sw_ok(c) && st_defer(s,sw_size(c));}
fn lc_confirm(s,id) {
    let c=lc_event(s,91,id);
    sw_word(c,40+id);sw_word(c,262144);sw_word(c,32768);
    return lc_queue(s,c);
}
fn lc_wait(pid,w) {
    store64(w,0);
    let status=syscall(61,pid,w,0,0,0,0);
    while status== -4 {status=syscall(61,pid,w,0,0,0,0);}
    return status==pid && !load64(w);
}

// Cover both transitions out of OPENING. A synchronous close cannot
// silently leave its table entry behind on a successful return.
fn lc_open(w) {
    let s=lc_session(w);if !s {return 1;}
    let i=0;
    while i<2*sc_limit()+2 {
        if !ssh_channel_direct_start(s,"localhost",22,"127.0.0.1",1) {return 2;}
        let h=ssh_channel_current(s);
        if !ssh_channel_select(s,0) || sfr_ready(s) || !ssh_channel_select(s,h) {return 3;}
        if i%3 {
            let c=lc_event(s,92,i);sw_word(c,1);sw_text(c,"refused");sw_text(c,"");
            if !lc_queue(s,c) {return 4;}
        }else if !lc_confirm(s,i) || !lc_queue(s,lc_event(s,97,i)) {return 5;}
        let ok=0;
        if i&1 {ok=ssh_channel_close(s);}else {ok=ssh_channel_finish(s);}
        if !ok || !sg_idle(s) || ssh_channel_queued(s) || ssh_channel_select(s,h) {return 6;}
        i=i+1;
    }
    return lc_close(s,w);
}

// Both the one-shot forwarder and jump helper use this relay. A racing
// CLOSE makes the unsent upload fail, but the download must drain first.
fn lc_relay(w) {
    let s=lc_session(w);if !s || !lc_pair(w+8) {return 7;}
    let fd=cr_load32le(w+8);let local=cr_load32le(w+12);
    let q=sc_allocate(s,0);
    if !q || !sc_establish(q,40,262144,32768) {return 8;}
    store64(q+120,1);
    let c=lc_event(s,94,0);sw_text(c,"final payload");
    if !lc_queue(s,c) || !lc_queue(s,lc_event(s,96,0)) || !lc_queue(s,lc_event(s,97,0))
        || !sn_write(local,"input",5,sn_now()+1000) {return 9;}
    if sfr_relay(s,fd,2000,w+128) || !ssh_channel_closed(s) || ssh_channel_pending(s) {return 10;}
    if !sn_exact(local,w+16,13,sn_now()+1000,w+32) || !crypto_equal(w+16,"final payload",13)
        || sn_read(local,w+16,1,sn_now()+1000)!=0 {return 11;}
    sn_close(fd);sn_close(local);
    return lc_close(s,w);
}

// Give this test process its own stdin/stdout pair and a separate stderr.
// Prefill input so that it is readable on the first turn of the bridge.
fn lc_streams(w) {
    if !lc_pair(w+8) || !lc_pair(w+16) {return 0;}
    let io=cr_load32le(w+8);let err=cr_load32le(w+16);
    let peer=cr_load32le(w+12);
    if !sn_write(peer,"input",5,sn_now()+1000) || syscall(48,peer,1,0,0,0,0)
        || syscall(33,io,0,0,0,0,0)!=0 || syscall(33,io,1,0,0,0,0)!=1
        || syscall(33,err,2,0,0,0,0)!=2 {return 0;}
    sn_close(io);sn_close(err);return 1;
}
fn lc_terminal(w) {
    let s=lc_session(w);if !s || !lc_streams(w) {return 12;}
    if !lc_confirm(s,0) || !lc_queue(s,lc_event(s,99,0)) {return 13;}
    let c=lc_event(s,94,0);sw_text(c,"stdout");
    if !lc_queue(s,c) {return 14;}
    c=lc_event(s,95,0);sw_word(c,1);sw_text(c,"stderr");
    if !lc_queue(s,c) {return 15;}
    c=lc_event(s,98,0);sw_text(c,"exit-status");sw_byte(c,0);sw_word(c,37);
    if !lc_queue(s,c) || !lc_queue(s,lc_event(s,96,0)) || !lc_queue(s,lc_event(s,97,0)) {return 16;}
    if ssh_terminal(s,"synthetic",0,0)!=37 || !sg_idle(s) {return 17;}
    let out=cr_load32le(w+12);let err=cr_load32le(w+20);let end=sn_now()+1000;
    if !sn_exact(out,w+24,6,end,w+64) || !crypto_equal(w+24,"stdout",6)
        || !sn_exact(err,w+24,6,end,w+64) || !crypto_equal(w+24,"stderr",6) {return 18;}
    sn_close(out);sn_close(err);
    return lc_close(s,w);
}

// The peer waits for the forwarded data and a keepalive *after* both
// session EOFs before sending the exit status and closing the session.
fn lc_peer(fd,local,w) {
    let s=st_new(fd,1,3000);if !s {return 1;}
    if !st_receive(s) || load8(st_in(s))!=90 || !st_receive(s) || load8(st_in(s))!=98
        || st_receive(s)!=5 || load8(st_in(s))!=96 || cr_load32be(st_in(s)+1)!=41 {return 2;}
    if !sn_exact(local,w+48,9,sn_now()+2000,w+64) || !crypto_equal(w+48,"forwarded",9) {return 3;}
    let n=st_receive(s);
    if !n || load8(st_in(s))!=80 {return 4;}
    let c=st_reader(s,n);
    if !sw_match(c,"keepalive@openssh.com") || sw_get8(c)!=1 || sw_left(c)!=0
        || !st_message(s,st_writer(s,82)) {return 5;}
    c=st_writer(s,98);sw_word(c,1);sw_text(c,"exit-status");sw_byte(c,0);sw_word(c,37);
    if !st_message(s,c) {return 6;}
    c=st_writer(s,97);sw_word(c,1);
    if !st_message(s,c) {return 7;}
    return 0;
}
fn lc_late(w) {
    // Supply EOF independently of the stdin contents in the earlier case.
    if syscall(293,w+16,0x80000,0,0,0,0) || syscall(33,cr_load32le(w+16),0,0,0,0,0)!=0 {return 19;}
    sn_close(cr_load32le(w+16));sn_close(cr_load32le(w+20));
    let s=lc_session(w);if !s || !lc_pair(w+8) {return 19;}
    let t=ssh_tunnels_new(s);let q=sc_reserve(s);
    if !t || !q || !sc_establish(q,40,262144,32768) {return 20;}
    store64(q+120,1);
    let client=stu_client(t,stu_rule(t,0),cr_load32le(w+8),5,sn_now());
    if !client {return 21;}
    store64(client+8,sc_handle(load64(q)));
    if !lc_confirm(s,1) || !lc_queue(s,lc_event(s,99,1))
        || !lc_queue(s,lc_event(s,96,1)) {return 22;}
    let c=lc_event(s,94,0);sw_text(c,"forwarded");
    if !lc_queue(s,c) || !ssh_set_keepalive(s,50,5) {return 23;}
    // Keep a duplicate of the modeled peer open until the client has
    // sent the terminal and forwarding CLOSE messages.
    let pid=syscall(57,0,0,0,0,0,0);if pid<0 {return 24;}
    if !pid {
        let rc=lc_peer(cr_load32le(w+4),cr_load32le(w+12),w);
        syscall(60,rc,0,0,0,0,0);return 25;
    }
    let status=ssh_terminal(s,"synthetic",0,t);
    let ok=lc_wait(pid,w+32) && status==37 && !load64(s+56);
    if !ssh_tunnels_free(t) || !ok {return 26;}
    sn_close(cr_load32le(w+12));
    return lc_close(s,w);
}

// A 32 KiB final record has to cross a 4 KiB pipe even if there is no
// numeric exit status. Missing status must still be reported as failure.
fn lc_control(w) {
    if syscall(53,1,0x80805,0,w,0,0) || syscall(293,w+8,0x80000,0,0,0,0) {return 27;}
    let fd=cr_load32le(w);let peer=cr_load32le(w+4);
    let read=cr_load32le(w+8);let write=cr_load32le(w+12);
    let p=w+128;
    cr_fill(p+8,165,32768);
    if syscall(72,write,1031,4096,0,0,0)!=4096
        || sctl_send(peer,p,sctl_header(p,6,32768))!=1 {return 28;}
    sn_close(peer);
    let pid=syscall(57,0,0,0,0,0,0);if pid<0 {return 29;}
    if !pid {
        sn_close(read);
        let sig=sht_guard(p+64,0);
        let ok=sig>=3 && syscall(33,write,1,0,0,0,0)==1 && sctl_bridge(p,fd,sig)== -1
            && sht_unguard(p+64,sig);
        syscall(60,!ok,0,0,0,0,0);return 30;
    }
    sn_close(write);sn_close(fd);
    let end=sn_now()+3000;let at=0;let ok=1;
    while ok && at<32768 && sn_wait(read,1,end) {
        let n=syscall(0,read,p+32776+at,32768-at,0,0,0);
        if n<=0 {ok=0;}else {at=at+n;}
    }
    sn_close(read);
    if !lc_wait(pid,w+32) || !ok {return 31;}
    if at!=32768 || !crypto_equal(p+8,p+32776,32768) {return 32;}
    return 0;
}
fn main() {
    let bytes=128+256+3*sht_slot();
    let w=cr_alloc(bytes);if !w {return 33;}
    let rc=lc_open(w);
    if !rc {rc=lc_relay(w);}
    if !rc {rc=lc_terminal(w);}
    if !rc {rc=lc_late(w);}
    if !rc {rc=lc_control(w);}
    cr_free(w,bytes);return rc;
}
