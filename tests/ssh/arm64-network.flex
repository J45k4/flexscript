// Runs as a child of the private initramfs init. All syscall operands here
// use the same x86-64 convention as ordinary Flexscript Linux applications.
import "ssh";
import "ssh/examples/io.flex";
import "ssh/control-socket.flex";
import "arm64-dns.flex";

fn ag_wait(pid,code,p) {
    if pid<=0 {return 0;}
    store64(p,0);
    let r=syscall(61,pid,p,0,0,0,0);
    while r== -4 {r=syscall(61,pid,p,0,0,0,0);}
    if r==pid && load64(p)==code<<8 {return 1;}
    demo_text(2,"unexpected child wait status ");
    demo_text(2,scfg_decimal(p+8,load64(p)));demo_text(2,"\n");
    return 0;
}

// Permissions must still refer to the correct fields when loading a real
// OpenSSH key. Test both a symlink and a readable but non-private copy.
fn ag_files(w) {
    let dir=syscall(257,-100,"/private",0x2b0000,0,0,0);
    if dir<0 || syscall(257,dir,"user",0x290000,0,0,0)!= -20 {return 10;}
    let fd=syscall(257,dir,"user",0xa0900,0,0,0);
    if fd<0 || syscall(72,fd,1,0,0,0,0)!=1 || !(syscall(72,fd,3,0,0,0,0)&2048) {return 11;}
    if syscall(33,fd,fd,0,0,0,0)!=fd || syscall(72,fd,1,0,0,0,0)!=1 {return 11;}
    let st=w+16;
    store64(st-8,123);store64(st+144,456);
    if syscall(5,fd,st,0,0,0,0) || load64(st-8)!=123 || load64(st+144)!=456
        || !skey_file_meta(st,syscall(107,0,0,0,0,0,0)) || cr_load32le(st+24)!=0x8180
        || load64(st+56)<=0 || load64(st+120) || load64(st+128) || load64(st+136) {return 12;}
    if syscall(262,dir,"user",w+168,256,0,0) || !crypto_equal(st,w+168,144) {return 13;}
    // statx is identical on both architectures. Compare fields against an
    // independent kernel view instead of relying on two translated calls.
    let sx=w+320;
    if syscall(332,dir,"user",256,0x7ff,sx,0) || load64(sx+32)!=load64(st+8)
        || cr_load32le(sx+16)!=load64(st+16) || (cr_load32le(sx+28)&65535)!=cr_load32le(st+24)
        || cr_load32le(sx+20)!=cr_load32le(st+28) || cr_load32le(sx+24)!=cr_load32le(st+32)
        || load64(sx+40)!=load64(st+48) || cr_load32le(sx+4)!=load64(st+56)
        || load64(sx+48)!=load64(st+64) || !crypto_equal(sx+112,st+88,16)
        || !crypto_equal(sx+96,st+104,16) {return 13;}
    if syscall(6,"/private/link",st,0,0,0,0) || (load64(st+24)&0xf000)!=0xa000
        || syscall(4,"/private/link",st,0,0,0,0) || (load64(st+24)&0xf000)!=0x8000 {return 14;}
    // O_NOFOLLOW + RESOLVE_NO_SYMLINKS must survive openat2 translation
    // without modifying the caller's open_how or following the link.
    store64(w,0xa0900);store64(w+8,0);store64(w+16,4);
    let copy=syscall(437,dir,"user",w,24,0,0);
    if copy<0 || sn_close(copy) || syscall(437,dir,"link",w,24,0,0)!= -40
        || load64(w)!=0xa0900 || load64(w+8) || load64(w+16)!=4 {return 15;}
    if sn_close(fd) || sn_close(dir) || !ssh_key_load("/private/user",0,0,w)
        || ssh_key_load("/private/link",0,0,w) || ssh_key_load("/private/public",0,0,w) {return 16;}
    return 0;
}
fn ag_control(w) {
    let path="/private/control";
    let listener=sctl_listen(w,path);
    if listener<0 {return 17;}
    let client=sctl_connect(w+512,path);let peer=ssh_tcp_accept(listener,2000);
    if client<0 || peer<0 || !sctl_peer(w,peer) || !sctl_current(w) {return 18;}
    sn_close(peer);sn_close(client);sn_close(listener);sctl_release(w,1);
    if syscall(6,path,w,0,0,0,0)!= -2 {return 19;}
    return 0;
}
fn ag_ipv6(w) {
    let fd=syscall(41,10,0x80801,0,0,0,0);
    let ip=snd_address(w,10,0);store8(ip+15,1);
    if fd<0 || syscall(49,fd,w,28,0,0,0) || syscall(50,fd,1,0,0,0,0) {return 20;}
    let port=ssh_tcp_port(fd);
    let a=ssh_tcp_connect("[::1]",port,2000);
    let b=ssh_tcp_accept(fd,2000);
    if a<0 || b<0 || ssh_tcp_port(b)!=port || sn_close(a) || sn_close(b) || sn_close(fd) {return 21;}
    return 0;
}
// Exercise the real terminal's mask, signalfd and restoration path with a
// delivered signal. This guest has no external PTY or window manager.
fn ag_signals(w) {
    let fd=sht_guard(w,1);
    if fd<0 || syscall(62,syscall(39,0,0,0,0,0,0),28,0,0,0,0)
        || !sn_wait(fd,1,sn_now()+1000) || !sht_signals(w,fd) || cr_load32le(w+16)!=28
        || !sht_unguard(w,fd) || syscall(14,0,0,w+16,8,0,0) || load64(w+16)!=load64(w+8) {return 50;}
    return 0;
}
// Leave open descriptors below, between and above the two ends selected
// for the jump helper. All three ranges must close in the child only.
fn ag_isolate(w) {
    let parent=syscall(39,0,0,0,0,0,0);
    if syscall(13,17,0,w,8,0,0) || !sj_disposition(load64(w),load64(w+8))
        || syscall(53,1,0x80801,0,w,0,0) {return 51;}
    let a=cr_load32le(w);let b=cr_load32le(w+4);
    let keep=syscall(72,b,1030,10,0,0,0);
    let extra=syscall(72,b,1030,11,0,0,0);
    if a<3 || b<=a || keep<=b || extra<=keep {return 52;}
    let pid=syscall(57,0,0,0,0,0,0);
    if !pid {
        let ok=sj_isolate(keep,a,parent,w) && syscall(72,1,1,0,0,0,0)== -9
            && syscall(72,b,1,0,0,0,0)== -9 && syscall(72,extra,1,0,0,0,0)== -9
            && sn_write(a,"x",1,sn_now()+1000) && sn_write(keep,"y",1,sn_now()+1000);
        syscall(60,!ok,0,0,0,0,0);return 53;
    }
    if pid<0 || !sj_reap(pid,w) || cr_load32le(w) || sj_wait(pid,w,1)!= -10
        || sn_read(a,w,1,sn_now()+1000)!=1 || load8(w)!=121
        || sn_read(b,w,1,sn_now()+1000)!=1 || load8(w)!=120
        || sn_close(a) || sn_close(b) || sn_close(keep) || sn_close(extra) {return 54;}
    return 0;
}
fn ag_checked_child(fd,role,w) {
    let pid=syscall(57,0,0,0,0,0,0);
    if pid {return pid;}
    let ok=0;
    if fd==5 {ok=!syscall(72,fd,2,0,0,0,0);}
    else {ok=syscall(292,fd,5,0,0,0,0)==5;}
    if ok {
        store64(w,"/checked");store64(w+8,role);store64(w+16,"5");store64(w+24,0);
        syscall(59,load64(w),w,w+24,0,0,0);
    }
    syscall(60,127,0,0,0,0,0);return -1;
}
fn ag_checked(w) {
    let listener=ssh_tcp_listen(0,1);let port=ssh_tcp_port(listener);
    if listener<0 || port<=0 || ssh_tcp_accept(listener,5)!= -1 {return 22;}
    let a=ag_lookup(port,w);if a<0 {return 23;}
    let b=ssh_tcp_accept(listener,2000);
    if b<0 || sn_close(listener) || !sfr_endpoint(a,1,w) || ssh_tcp_port(b)!=port {return 24;}
    if syscall(72,a,1,0,0,0,0)!=1 || syscall(72,b,1,0,0,0,0)!=1
        || sn_read(b,w,1,sn_now()+5)!= -1 {return 25;}
    let server=ag_checked_child(b,"server",w);let client=ag_checked_child(a,"client",w);
    sn_close(a);sn_close(b);
    if !ag_wait(server,0,w) || !ag_wait(client,0,w) {return 26;}
    if ssh_tcp_connect("127.0.0.1",port,2000)!= -1 {return 27;}
    return 0;
}

// Exercise the real CLI and launcher, including the latter's sibling
// worker lookup and execveat. Check stdout, stderr and remote exit separately.
fn ag_client(path,w) {
    let input=syscall(2,"/empty",0x80000,0,0,0,0);
    if input<0 || syscall(293,w,0x80000,0,0,0,0) || syscall(293,w+8,0x80000,0,0,0,0) {return -1;}
    let out=cr_load32le(w+4);let err=cr_load32le(w+12);
    let pid=syscall(57,0,0,0,0,0,0);
    if !pid {
        if !syscall(292,input,0,0,0,0,0) && syscall(292,out,1,0,0,0,0)==1 && syscall(292,err,2,0,0,0,0)==2 {
            store64(w,path);
            if demo_match(path,"/client") {
                store64(w+8,"-F");store64(w+16,"none");store64(w+24,"-oUserKnownHostsFile=/private/known");
                store64(w+32,"-i");store64(w+40,"/private/user");store64(w+48,"-p");store64(w+56,"2222");
                store64(w+64,"fixture@hosts.test");store64(w+72,"probe");
            }else {
                store64(w+8,"hosts.test");store64(w+16,"2222");store64(w+24,"/private/known");
                store64(w+32,"fixture");store64(w+40,"key");store64(w+48,"/private/user");
                store64(w+56,"exec");store64(w+64,"probe");store64(w+72,0);
            }
            store64(w+80,0);syscall(59,path,w,w+80,0,0,0);
        }
        syscall(60,127,0,0,0,0,0);return -1;
    }
    sn_close(input);sn_close(out);sn_close(err);return pid;
}
fn ag_server(fd,w) {
    if !ssh_key_load("/private/host",0,0,w) || !ssh_public_key("/authorized",w+32) {return 32;}
    let s=ssh_server_fd(fd,w,15000);
    if !s || !ssh_server_auth(s,"fixture",w+32) {return 33;}
    if ssh_server_request(s,0)!=1 || !sw_eq(ssh_server_command(s),5,"probe")
        || !ssh_server_reply(s,1) || !ssh_channel_write(s,"hello",5)
        || !ssh_server_stderr(s,"log",3) || !ssh_server_exit(s,21) {return 34;}
    return ssh_close(s);
}
fn ag_command(path,w) {
    let listener=ssh_tcp_listen(2222,1);if listener<0 {return 30;}
    let pid=ag_client(path,w);if pid<0 {return 31;}
    let fd=ssh_tcp_accept(listener,10000);sn_close(listener);
    let result=ag_server(fd,w+16);
    let ok=ag_wait(pid,21,w+16);
    let out=cr_load32le(w);let err=cr_load32le(w+8);
    let n=syscall(0,out,w+16,64,0,0,0);let m=syscall(0,err,w+80,512,0,0,0);
    sn_close(out);sn_close(err);
    if !ok && m>0 {demo_write(2,w+80,m);}
    if result {return result;}
    if !ok || !sw_eq(w+16,n,"hello") || !sw_eq(w+80,m,"log") {return 35;}
    return 0;
}
fn main() {
    if syscall(110,0,0,0,0,0,0)!=1 || syscall(107,0,0,0,0,0,0)!=0 {return 99;}
    let w=cr_alloc(4096);if !w {return 98;}
    let r=ag_files(w);if r {return r;}
    r=ag_control(w);if r {return r;}
    r=ag_ipv6(w);if r {return r;}
    r=ag_signals(w);if r {return r;}
    r=ag_isolate(w);if r {return r;}
    r=ag_checked(w);if r {return r;}
    r=ag_command("/client",w);if r {return r;}
    r=ag_command("/flexssh-sandbox",w);if r {return r+10;}
    return cr_free(w,4096);
}
