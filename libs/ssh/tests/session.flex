// End-to-end native peers over a private Unix socketpair. These deliberately
// public deterministic seeds are test fixtures. Each handshake still uses
// fresh getrandom output for X25519, cookies and packet padding.
import "ssh";

// Fill both SSH windows at once over socket buffers much smaller than a
// single encrypted packet. Neither application starts reading until its
// entire write has returned. Both peers also initiate rekeys in mode 9.
fn pair_duplex(s,b,mode) {
    if mode==9 && !ssh_set_rekey_limit(s,65536) {return 0;}
    let data=b+16384;
    if !ssh_channel_write(s,data,262144) || !ssh_channel_send_eof(s) {return 0;}
    let at=0;
    while at<262144 {
        let n=ssh_channel_read(s,b+256,8192,b+128);
        if n<=0 || n>262144-at || load64(b+128) || !crypto_equal(b+256,data+at,n) {return 0;}
        at=at+n;
    }
    return ssh_channel_read(s,b+256,1,0)==0 && (mode!=9 || ssh_epoch(s)>1);
}
fn pair_flow_server(s,b,mode) {
    if ssh_server_request(s,0)!=1 || !ssh_server_reply(s,1) {return 51;}
    if mode==4 {
        if !ssh_channel_write(s,"hello",5) {return 52;}
        let at=0;
        while at<196608 {
            let n=ssh_channel_read(s,b+256,8192,0);
            if n<=0 || n>196608-at || !crypto_equal(b+256,b+16384+at,n) {return 53;}
            at=at+n;
        }
        if ssh_channel_read(s,b+256,1,0)!=0 {return 54;}
    }
    if mode==7 && !ssh_channel_write(s,b+16384,16384) {return 55;}
    if mode>=8 && !pair_duplex(s,b,mode) {return 56;}
    if !ssh_server_exit(s,12) {return 57;}
    return ssh_close(s);
}
fn pair_flow_client(s,b,mode) {
    if !ssh_channel_exec(s,"flow") {return 60;}
    if mode>=8 {
        if !pair_duplex(s,b,mode) {return 61;}
    }else {
        if !ssh_set_rekey_limit(s,16384) {return 62;}
        if mode==7 {
            // A final packet crosses our threshold while awaiting CLOSE.
            if !ssh_channel_close(s) || ssh_epoch(s)!=1 {return 63;}
            return ssh_close(s);
        }
        // Explicit KEX sees the peer's greeting or CLOSE in flight.
        // The automatic case runs KEX after the first packet of DATA.
        if mode<=5 && (!ssh_rekey(s) || !ssh_channel_queued(s)) {return 64;}
        let sent=ssh_channel_write(s,b+16384,196608);
        if mode==4 {
            if !sent || ssh_epoch(s)<7 || !ssh_channel_send_eof(s)
                || ssh_channel_read(s,b+256,8192,0)!=5 || !crypto_equal(b+256,"hello",5)
                || ssh_channel_read(s,b+256,8192,0)!=0 {return 65;}
        }else if sent || !ssh_channel_closed(s) || ssh_epoch(s)!=2 {return 66;}
    }
    if !ssh_channel_finish(s) || ssh_exit_status(s)!=12 {return 67;}
    return ssh_close(s);
}
fn pair_server(fd,b,mode) {
    let s=ssh_server_fd(fd,b,5000);
    if !s {return 31;}
    let auth=ssh_server_auth(s,"fixture",b+96);
    if mode>=1 && mode<=3 {
        ssh_close(s);
        if auth {return 32;}
        return 0;
    }
    if !auth || !ssh_authenticated(s) || ssh_epoch(s)!=1 {return 33;}
    if mode==10 {
        // Use another well-formed Ed25519 host identity for the next
        // exchange. A valid signature under a different key cannot renew
        // this authenticated connection.
        cr_copy(st_seed(s),b+32,32);cr_copy(st_pub(s),b+96,32);
        if ssh_rekey(s) || ssh_authenticated(s) {return 58;}
        return ssh_close(s);
    }
    if mode>=4 {return pair_flow_server(s,b,mode);}
    if ssh_server_request(s,0)!=1 || !sw_eq(ssh_server_command(s),5,"first")
        || ssh_channel_write(s,"x",1) || !ssh_server_reply(s,1) {return 34;}
    if !ssh_channel_write(s,"out",3) || !ssh_server_stderr(s,"err",3)
        || !ssh_channel_write(s,"put",3) || !ssh_server_exit(s,23) {return 35;}
    if ssh_server_request(s,1)!=2 || !sw_eq(ssh_server_terminal(s),5,"xterm")
        || ssh_server_columns(s)!=80 || ssh_server_rows(s)!=25 || !ssh_server_reply(s,1) {return 36;}
    if ssh_channel_read(s,b+256,8192,b+128)!=3 || !crypto_equal(b+256,"abc",3)
        || ssh_server_columns(s)!=100 || ssh_server_rows(s)!=42 {return 37;}
    if ssh_channel_read(s,b+256,8192,b+128)!=0 || !ssh_server_exit(s,0) {return 38;}
    if ssh_server_request(s,0)!=3 || !sw_eq(ssh_server_command(s),4,"test")
        || !ssh_server_reply(s,1) {return 39;}
    let at=0;
    while at<300123 {
        let n=ssh_channel_read(s,b+256,8192,b+128);
        if n<=0 || load64(b+128) {return 40;}
        let i=0;
        while i<n {if load8(b+256+i)!=((at+i)&255) {return 41;}i=i+1;}
        at=at+n;
    }
    if ssh_channel_read(s,b+256,1,0)!=0 {return 42;}
    if !ssh_channel_write(s,b+16384,300123) || !ssh_server_exit(s,7) {return 43;}
    if ssh_server_request(s,0)!=1 || !ssh_server_reply(s,0) || !ssh_channel_close(s) {return 44;}
    if ssh_server_request(s,0)!=1 || !ssh_server_reply(s,1) || !ssh_server_exit(s,18) {return 46;}
    if ssh_epoch(s)<3 {return 45;}
    return ssh_close(s);
}
fn pair_client(fd,b,mode) {
    let s=ssh_client_fd(fd,"fixture",22,5000);
    if !s {return 1;}
    // No API may sign, request a session, or rekey without verified trust.
    if ssh_authenticated(s) || ssh_auth_seed(s,"fixture",b+32) || ssh_channel_exec(s,"x")
        || ssh_server_auth(s,"fixture",b+96) || ssh_rekey(s) {return 2;}
    if mode==1 {
        if ssh_verify_key(s,b+96) || ssh_verify_key(s,b+64) || ssh_fd(s)>=0 || ssh_auth_seed(s,"fixture",b+32) {return 3;}
        return ssh_close(s);
    }
    if !ssh_verify_key(s,b+64) || ssh_verify_key(s,b+64) {return 4;}
    if mode==2 {
        if ssh_auth_seed(s,"fixture",b) || ssh_authenticated(s) {return 5;}
        return ssh_close(s);
    }
    if mode==3 {
        if ssh_auth_seed(s,"different",b+32) || ssh_authenticated(s) {return 14;}
        return ssh_close(s);
    }
    if !ssh_auth_seed(s,"fixture",b+32) || !ssh_authenticated(s) {return 6;}
    if mode==10 {
        if ssh_rekey(s) || ssh_authenticated(s) || ssh_fd(s)>=0 {return 68;}
        return ssh_close(s);
    }
    if mode>=4 {return pair_flow_client(s,b,mode);}
    if !ssh_rekey(s) || ssh_epoch(s)!=2 {return 6;}
    if ssh_exec_capture(s,"first",b+160,6,b+192,3,b+128)!=23 || load64(b+128)!=6
        || load64(b+136)!=3 || !crypto_equal(b+160,"output",6) || !crypto_equal(b+192,"err",3) {return 7;}
    if !ssh_channel_shell(s,"xterm",80,25) || !ssh_channel_resize(s,100,42)
        || ssh_channel_shell(s,"second",80,42) || !ssh_channel_write(s,"abc",3)
        || !ssh_channel_send_eof(s) || !ssh_channel_send_eof(s) || ssh_channel_write(s,"x",1) {return 8;}
    if ssh_channel_read(s,b+256,1,0)!=0 || !ssh_channel_finish(s) || ssh_exit_status(s)!=0 {return 9;}
    if !ssh_set_rekey_limit(s,65536) || !ssh_channel_subsystem(s,"test")
        || !ssh_channel_write(s,b+16384,300123) || !ssh_channel_send_eof(s) {return 10;}
    let at=0;
    while at<300123 {
        let n=ssh_channel_read(s,b+256,7777,b+128);
        if n<=0 || load64(b+128) || n>300123-at || !crypto_equal(b+256,b+16384+at,n) {return 11;}
        at=at+n;
    }
    if ssh_channel_read(s,b+256,1,0)!=0 || !ssh_channel_finish(s) || ssh_exit_status(s)!=7 {return 12;}
    if ssh_channel_exec(s,"refused") || !ssh_authenticated(s) || ssh_epoch(s)<3 {return 13;}
    if ssh_exec_capture(s,"after refusal",0,0,0,0,b+128)!=18 {return 15;}
    return ssh_close(s);
}
fn pair_run(b,mode) {
    let pair=b+144;
    if syscall(53,1,0x80001,0,pair,0,0)!=0 {return 20;}
    let a=cr_load32le(pair);let z=cr_load32le(pair+4);
    if mode==8 || mode==9 {
        store64(pair,4096);
        if syscall(54,a,1,7,pair,4,0) || syscall(54,z,1,7,pair,4,0) {return 25;}
    }
    let pid=syscall(57,0,0,0,0,0,0);if pid<0 {return 21;}
    if !pid {
        sn_close(a);
        let status=pair_server(z,b,mode);
        syscall(60,status,0,0,0,0,0);return 22;
    }
    sn_close(z);
    let result=pair_client(a,b,mode);
    if result {sn_close(a);}
    if syscall(61,pid,pair,0,0,0,0)!=pid {return 23;}
    let code=cr_load32le(pair);
    if code&127 {return 24;}
    if result {return result;}
    return code>>8;
}
fn main() {
    let b=cr_alloc(320000);if !b {return 90;}
    let i=0;while i<320000 {store8(b+i,i);i=i+1;}
    if !crypto_ed25519_public(b,b+64) || !crypto_ed25519_public(b+32,b+96) {return 91;}
    i=0;
    while i<11 {
        let code=pair_run(b,i);if code {return code;}
        i=i+1;
    }
    return cr_free(b,320000);
}
