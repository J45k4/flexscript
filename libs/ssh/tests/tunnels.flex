import "../tunnels.flex";

fn stu_test_ipv6(w) {
    let text=w+16;let parsed=w+56;
    let mask=0;
    // Every combination of zero and nonzero groups, including ties,
    // leading and trailing runs, and the full 39-byte representation.
    while mask<256 {
        let i=0;
        while i<8 {
            let v=0;if mask&(1<<i) {v=0x1000+i;}
            snd_put16(w+2*i,v);i=i+1;
        }
        store8(w+56,170);
        let n=stu_ipv6(w,text);
        if n<2 || n>39 || load8(text+n) || load8(w+56)!=170
            || !snd_ipv6(text,n,parsed) || !crypto_equal(parsed,w,16) {return 2;}
        mask=mask+1;
    }
    cr_clear16(w);store8(w+15,1);
    if stu_ipv6(w,text)!=3 || !sw_eq(text,3,"::1") {return 3;}
    let addr="2001:db8:0:0:1:0:0:4";
    if !snd_ipv6(addr,sw_len(addr),w) || !sw_eq(text,stu_ipv6(w,text),"2001:db8::1:0:0:4") {return 4;}
    return 0;
}

fn stu_test_socks(w) {
    let out=w+272;
    store8(w,5);store8(w+1,255);cr_fill(w+2,1,255);
    if stu_need(1,w,0)!=2 || stu_need(1,w,2)!=257 || stu_no_auth(w,257) {return 5;}
    store8(w+256,0);
    if stu_no_auth(w,256) || !stu_no_auth(w,257) {return 6;}
    store8(w+1,1);store8(w+2,0);store8(w+3,1);
    cr_store32be(w+4,0x7f000001);snd_put16(w+8,65535);
    if stu_target(w,10,out)!=65535 || !sw_eq(out,9,"127.0.0.1")
        || stu_target(w,9,out) || stu_target(w,11,out) {return 7;}
    store8(w+3,4);cr_clear16(w+4);store8(w+19,1);snd_put16(w+20,1);
    if stu_target(w,22,out)!=1 || !sw_eq(out,3,"::1") {return 8;}
    store8(w+3,3);store8(w+4,254);
    cr_fill(w+5,97,254);store8(w+68,46);store8(w+132,46);
    store8(w+196,46);store8(w+258,46);snd_put16(w+259,0x1234);
    store8(out+255,170);
    if stu_target(w,261,out)!=4660 || !crypto_equal(w+5,out,254)
        || load8(out+254) || load8(out+255)!=170 {return 9;}
    store8(w+4,255);snd_put16(w+260,65535);
    if stu_need(0,w,5)!=262 || stu_target(w,262,out) {return 10;}
    // Every truncated prefix ends immediately before an inaccessible page.
    let page=cr_alloc(8192);
    if !page || syscall(10,page+4096,4096,0,0,0,0)!=0 {return 11;}
    let i=0;
    while i<262 {
        let p=page+4096-i;cr_copy(p,w,i);
        if stu_need(0,p,i)<=i || stu_target(p,i,out) {return 12;}
        i=i+1;
    }
    if syscall(11,page,8192,0,0,0,0)!=0 {return 13;}
    return 0;
}

fn stu_test_dial(w) {
    let rule=w+128;let rows=rule+32;let scratch=w+768;
    if stu_resolve("localhost",22,rows,500)!=2 || cr_load32be(rows+4)!=0x7f000001
        || load8(rows+32)!=10 || load8(rows+55)!=1 || snd_u16(rows+34)!=22
        || stu_resolve("[::1]",443,rows,500)!=1 || snd_u16(rows+2)!=443
        || stu_resolve("[bad]",22,rows,500) || stu_resolve("01.2.3.4",22,rows,500) {return 14;}
    // Leave the first target bound without listening. The second address
    // must still be tried after POLLOUT on the first reports SO_ERROR.
    let refused=syscall(41,2,0x80801,0,0,0,0);
    let listener=ssh_tcp_listen(0,3);
    if refused<0 || listener<0 || syscall(49,refused,sn_loopback(rows,0),16,0,0,0) {return 15;}
    let rejected=ssh_tcp_port(refused);let port=ssh_tcp_port(listener);
    if rejected<1 || port<1 {return 16;}
    sn_loopback(rows,rejected);sn_loopback(rows+32,port);
    let end=sn_now()+2000;
    store64(w,-1);store64(w+16,rule);store64(w+32,end);store64(w+64,0);store64(rule+24,2);
    if stu_dial(w,end,scratch)!= -1 || load64(w)!= -1 {return 17;}
    let state=stu_dial(w,sn_now(),scratch);
    while !state {
        if !sn_wait(load64(w),4,end) {return 18;}
        state=stu_dial(w,sn_now(),scratch);
    }
    if state!=1 || load64(w+64)!=2 || sfr_endpoint(load64(w),1,scratch)!=port {return 19;}
    let fd=ssh_tcp_accept(listener,2000);
    if fd<0 {return 20;}
    sn_close(fd);sn_close(load64(w));sn_close(listener);sn_close(refused);
    return 0;
}

// Model an already authenticated session on a private socketpair. All
// clients here stop before a channel OPEN. A byte on the SSH fd proves
// that an idle step leaves packet consumption to the embedding loop.
fn stu_test_step(s,peer,w) {
    if ssh_tunnels_new(s) {return 22;}
    store64(s+32,3);store64(s+8,1);
    if ssh_tunnels_new(s) {return 23;}
    store64(s+8,0);
    let selected=sc_allocate(s,0);
    if !selected || !sc_establish(selected,88,1024,1024) || !sc_status(s,selected,37,0) {return 24;}
    let h=ssh_channel_current(s);
    let t=ssh_tunnels_new(s);if !t {return 25;}
    if ssh_tunnels_run(t) || ssh_tunnels_add(t,0,0,0,0) || ssh_tunnels_add(t,3,-1,0,0)
        || ssh_tunnels_add(t,1,0,"bad host",1) || ssh_tunnels_add(t,2,0,"localhost",0)
        || ssh_tunnels_add(t,3,0,"bad",0) || ssh_tunnels_add(t,3,0,0,1)
        || ssh_tunnels_add(t,1,65536,"localhost",22) {return 26;}
    let port=ssh_tunnels_add(t,3,0,"",0);
    if !port || ssh_tunnels_add(t,3,port,0,0) {return 27;}
    let i=1;
    while i<16 {
        if !ssh_tunnels_add(t,1,0,"localhost",65535) {return 28;}
        i=i+1;
    }
    if ssh_tunnels_add(t,3,0,0,0) || !sn_write(peer,"x",1,sn_now()+1000) {return 29;}
    store8(w+192,5);i=0;
    while i<24 {
        let client=ssh_tcp_connect("127.0.0.1",port,1000);
        if client<0 || !sn_write(client,w+192,1,sn_now()+1000) || !ssh_tunnels_step(t) {return 30;}
        store64(w+8*i,client);i=i+1;
    }
    let pfds=w+256;store64(pfds+320,0x12345);
    if ssh_tunnels_wait(t,-1)>10 || ssh_tunnels_pollfds(t,pfds)!=40 || load64(pfds+320)!=0x12345
        || ssh_tunnels_wait(t,-1)<=10 || ssh_tunnels_wait(t,1)!=1
        || ssh_channel_current(s)!=h || ssh_exit_status(s)!=37 {return 31;}
    if !ssh_tunnels_step(t) || sn_read(ssh_fd(s),w+192,1,sn_now()+1000)!=1
        || load8(w+192)!=120 {return 32;}
    // Expire only incomplete connections and retain every listener.
    if !stu_step(t,sn_now()+30000) || ssh_tunnels_pollfds(t,pfds)!=16 {return 33;}
    i=0;
    while i<24 {
        let client=load64(w+8*i);
        if sn_read(client,w+192,1,sn_now()+1000)!=0 || load64(stu_slot(t,i)) {return 34;}
        sn_close(client);i=i+1;
    }
    if !ssh_tunnels_free(t) || ssh_channel_current(s)!=h || ssh_exit_status(s)!=37 {return 35;}
    // Rebind a just-freed listener port while the session is still live.
    t=ssh_tunnels_new(s);
    if !t || ssh_tunnels_add(t,3,port,0,0)!=port || !ssh_tunnels_free(t) {return 36;}
    return 0;
}

// Zero send credit must apply backpressure in the upload direction only.
// Queue two complete packets followed by wire EOF, then force short local
// writes. The second upload must remain untouched in the socket throughout.
fn stu_test_relay(s,peer,w) {
    let h=ssh_channel_current(s);
    let t=ssh_tunnels_new(s);
    if !t || !ssh_tunnels_add(t,1,0,"localhost",22)
        || syscall(53,1,0x80801,0,w,0,0)!=0 {return 38;}
    let fd=cr_load32le(w);let client=cr_load32le(w+4);
    store64(w,4096);if syscall(54,fd,1,7,w,4,0)!=0 {return 39;}
    let ch=sc_reserve(s);
    let q=stu_client(t,stu_rule(t,0),fd,5,sn_now());
    if !ch || !q || !sc_establish(ch,89,0,32768) {return 40;}
    store64(ch+120,1);store64(q+8,sc_handle(load64(ch)));
    let i=0;
    while i<32768 {store8(w+i,i);i=i+1;}
    if !sc_enqueue(ch,0,w,32768) || !sc_enqueue(ch,0,w,32768) {return 41;}
    store64(ch+80,1);
    let end=sn_now()+3000;
    if !sn_write(peer,"x",1,end) || !sn_write(client,"first",5,end)
        || !ssh_tunnels_step(t) || load64(q+48) || !load64(stu_down(q)+8)
        || !sn_write(client,"second",6,end) {return 42;}
    let up=stu_up(q);let used=0;
    while used<65536 {
        let n=sn_read(client,w,32768,end);
        if n<=0 || n>65536-used {return 43;}
        i=0;
        while i<n {
            if load8(w+i)!=((used+i)&255) {return 44;}
            i=i+1;
        }
        used=used+n;
        if !ssh_tunnels_step(t) || ssh_channel_current(s)!=h || ssh_exit_status(s)!=37
            || load64(up+8)!=5 || !crypto_equal(up+16,"first",5) {return 45;}
    }
    if !load64(q+48) || sn_read(client,w,1,end)!=0
        || syscall(45,fd,w,8,66,0,0)!=6 || !crypto_equal(w,"second",6)
        || sn_read(ssh_fd(s),w,1,end)!=1 || load8(w)!=120 {return 46;}
    // Model the completed CLOSE exchange. No SSH I/O is needed to retire it.
    store64(ch+88,1);store64(ch+96,1);
    if !ssh_tunnels_step(t) || load64(stu_slot(t,0)) || !ssh_tunnels_free(t)
        || ssh_channel_current(s)!=h {return 47;}
    sn_close(client);
    return 0;
}

fn stu_test_session(w) {
    if syscall(53,1,0x80801,0,w,0,0)!=0 {return 21;}
    let peer=cr_load32le(w+4);let s=st_new(cr_load32le(w),0,10000);
    if !s {return 37;}
    let code=stu_test_step(s,peer,w);
    if !code {code=stu_test_relay(s,peer,w);}
    sn_close(peer);ssh_close(s);
    return code;
}
fn main() {
    if ssh_tunnels_new(0) || ssh_tunnels_free(0) || ssh_tunnels_step(0)
        || ssh_tunnels_run(0) || ssh_tunnels_wait(0,-1)!= -1 || ssh_tunnels_pollfds(0,0) {return 1;}
    let w=cr_alloc(32768);
    if !w {return 1;}
    let rc=stu_test_ipv6(w);
    if !rc {rc=stu_test_socks(w);}
    if !rc {rc=stu_test_dial(w);}
    if !rc {rc=stu_test_session(w);}
    cr_free(w,32768);return rc;
}
