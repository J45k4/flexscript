// Private streams for identification, input ordering, cleanup and malformed
// packet tests. Keys here are deterministic byte patterns, never user keys.
import "../server.flex";

fn test_stream(w,server) {
    if syscall(53,1,0x80801,0,w,0,0) {return 0;}
    return st_new(cr_load32le(w),server,2000);
}
fn test_close(s,w) {
    let fd=cr_load32le(w);
    ssh_close(s);
    sn_close(cr_load32le(w+4));
    return syscall(72,fd,1,0,0,0,0)== -9;
}
fn test_banner(w,server,text,expected) {
    let s=test_stream(w,server);if !s {return 0;}
    let peer=cr_load32le(w+4);
    if !sn_write(peer,text,sw_len(text),sn_now()+1000) || syscall(48,peer,1,0,0,0,0) {return 0;}
    let ok=st_identify(s)==expected;
    if expected {ok=ok && sw_eq(s+384,load64(s+104),"SSH-2.0-test");}
    return test_close(s,w) && ok;
}
fn test_identification(w) {
    if !test_banner(w,0,"Welcome\nSSH-2.0-test\r\n",1)
        || !test_banner(w,1,"SSH-2.0-test\n",1)
        || !test_banner(w,1,"Welcome\nSSH-2.0-test\r\n",0)
        || !test_banner(w,0,"SSH-1.5-test\r\n",0)
        || !test_banner(w,0,"SSH-2.0- test\n",0)
        || !test_banner(w,0,"SSH-2.0-test",0) {return 1;}
    cr_fill(w+32,97,255);store8(w+287,10);store8(w+288,0);
    if !test_banner(w,0,w+32,0) {return 2;}
    return 0;
}
fn test_deferred(w) {
    let s=test_stream(w,0);if !s {return 3;}
    if st_queue_end(2097148,1)>=0 || st_queue_end(-1,1)>=0 || st_queue_end(0,262140)>=0 {return 4;}
    // Eight maximum-size inputs plus the last eight bytes fill the queue.
    let i=0;
    while i<8 {
        cr_fill(st_in(s),i+1,262139);
        if !st_defer(s,262139) {return 5;}
        i=i+1;
    }
    cr_copy(st_in(s),"tail",4);
    if !st_defer(s,4) || load64(s+88)!=2097152 {return 6;}
    i=0;
    while i<8 {
        if !ssh_channel_queued(s) || st_pop(s)!=262139 || load8(st_in(s))!=i+1
            || load8(st_in(s)+262138)!=i+1 {return 7;}
        i=i+1;
    }
    if st_pop(s)!=4 || !crypto_equal(st_in(s),"tail",4) || ssh_channel_queued(s)
        || load64(s+144) || st_pop(s) {return 8;}
    if !test_close(s,w) {return 9;}
    return 0;
}
fn test_fragments(w,cipher) {
    let s=test_stream(w,0);if !s {return 10;}
    let peer=cr_load32le(w+4);
    let tx=w+32;let key=w+160;let p=w+256;let wire=w+320;
    let i=0;
    while i<80 {store8(key+i,i+1);i=i+1;}
    i=0;while i<32 {store8(p+i,94+i);i=i+1;}
    if !sp_install_cipher(tx,key,key+64,1,cipher)
        || !sp_install_cipher(st_rx(s),key,key+64,1,cipher) {return 10;}
    // Split every header, body and tag boundary between the read-ahead
    // path and an ordinary socket read. Defer a message ahead of both.
    let split=1;let total=68;if cipher==3 {total=60;}
    while split<total {
        if sp_pack(tx,wire,p,32)!=total || !sn_write(peer,wire,split,sn_now()+1000)
            || !st_prefetch(s) || !ssh_channel_queued(s) {return 11;}
        store8(st_in(s),80);
        if !st_defer(s,1) || st_event(s)!=1 || load8(st_in(s))!=80 || !st_buffered(s) {return 12;}
        if !sn_write(peer,wire+split,total-split,sn_now()+1000) || st_event(s)!=32
            || !crypto_equal(st_in(s),p,32) || !crypto_equal(tx,st_rx(s),128)
            || ssh_channel_queued(s) {return 13;}
        split=split+1;
    }
    if sp_pack(tx,wire,p,32)!=total {return 14;}
    store8(wire+total-1,load8(wire+total-1)^1);
    cr_fill(s+160,0xa5,224);cr_fill(st_tx(s),0xa5,128);
    cr_fill(st_pending(s,0),0xa5,80);store64(s+40,1);
    if !sn_write(peer,wire,total,sn_now()+1000) || st_event(s)
        || ssh_fd(s)>=0 || !load8(ssh_error(s)) || st_event(s)
        || ssh_cipher_tx(s) || ssh_cipher_rx(s) {return 15;}
    i=160;
    while i<384 {if load8(s+i) {return 16;}i=i+1;}
    i=0;
    while i<336 {if load8(st_tx(s)+i) {return 16;}i=i+1;}
    if !test_close(s,w) {return 17;}
    return 0;
}
fn test_bad_length(w,cipher,body) {
    let s=test_stream(w,0);if !s {return 26;}
    let peer=cr_load32le(w+4);
    let d=st_rx(s);let header=w+16;
    if !sp_install_cipher(d,w+32,w+96,1,cipher) {return 27;}
    cr_store32be(header,body);
    if cipher==3 {cr_store32be(header,sp_chacha_peek(d,header));}
    // Send no body. A length error has to win over an early EOF.
    if !sn_write(peer,header,4,sn_now()+1000) || syscall(48,peer,1,0,0,0,0)
        || st_read(s) || ssh_fd(s)>=0
        || !sw_eq(ssh_error(s),sw_len(ssh_error(s)),"Invalid SSH packet length") {return 28;}
    if !test_close(s,w) {return 29;}
    return 0;
}
fn test_due(w,cipher) {
    let d=w+32;
    if !sp_install_cipher(d,w+160,w+224,1,cipher) {return 30;}
    if cipher==3 {store64(d+48,0xfffeffff);}
    else {cr_store64be(d+20,-65537);}
    if st_due(d,16384) {return 31;}
    sp_advance(d,36);
    if !st_due(d,16384) || !sp_available(d) {return 32;}
    return 0;
}
fn test_closing(w) {
    let s=test_stream(w,1);if !s {return 33;}
    store64(s+32,3);
    let first=sc_allocate(s,1);
    if !first || st_closing(s) {return 34;}
    store64(first+88,1);
    if !st_closing(s) {return 35;}
    let other=sc_reserve(s);
    if !other || st_closing(s) {return 36;}
    if !sc_drop(s,other) || !st_closing(s) {return 37;}
    if !sc_reserve(s) || !test_close(s,w) {return 38;}
    return 0;
}
fn test_resize(w) {
    let s=test_stream(w,1);if !s {return 18;}
    store64(s+32,3);
    let q=sc_allocate(s,1);if !q {return 19;}
    let c=sw_begin(w+8,w+64,128);sc_put_size(c,80,24);
    if !sc_dimensions(q,sw_begin(c,w+64,16),0) {return 20;}
    sc_put_size(sw_begin(c,w+64,128),0,42);
    if !sc_dimensions(q,sw_begin(c,w+64,16),0) || load64(q+144)!=80 || load64(q+152)!=42 {return 21;}
    sc_put_size(sw_begin(c,w+64,128),120,30);
    let n=0;
    while n<=17 {
        if n!=16 && sc_dimensions(q,sw_begin(c,w+64,n),0) {return 22;}
        if load64(q+144)!=80 || load64(q+152)!=42 {return 23;}
        n=n+1;
    }
    if !test_close(s,w) {return 24;}
    return 0;
}
fn main() {
    let w=cr_alloc(512);if !w {return 25;}
    let result=test_identification(w);
    if !result {result=test_deferred(w);}
    let cipher=1;
    while !result && cipher<=3 {
        result=test_fragments(w,cipher);
        if !result {result=test_due(w,cipher);}
        if !result {result=test_bad_length(w,cipher,0);}
        if !result {result=test_bad_length(w,cipher,17);}
        if !result {result=test_bad_length(w,cipher,262160);}
        if !result {result=test_bad_length(w,cipher,0xffffffff);}
        cipher=cipher+1;
    }
    if !result {result=test_closing(w);}
    if !result {result=test_resize(w);}
    cr_free(w,512);return result;
}
