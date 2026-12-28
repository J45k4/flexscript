// The worker has just fd 3 (connected SSH) and fd 4 (local broker).
// It receives neither a private key nor descriptors for files or the tty.
import "sandbox.flex";

// Catch a raw build and common accidental extra grants before using either
// socket. The trusted build determines the full policy, not these probes.
fn sb_flags_ok(fd,flags) {
    if fd==3 || fd==4 {return flags>=0 && (flags&0x803)==0x802;}
    return flags== -1;
}
fn sb_policy(p) {
    if syscall(39,0,0,0,0,0,0)!= -1 || syscall(257,-100,"/",0,0,0,0)!= -1
        || syscall(41,1,1,0,0,0,0)!= -1 || syscall(16,3,0x5413,p,0,0,0)!= -1 {return 0;}
    let fd=0;
    while fd<=5 {
        if syscall(0,fd,p,0,0,0,0)!= -1 || syscall(1,fd,p,0,0,0,0)!= -1 {return 0;}
        if !sb_flags_ok(fd,syscall(72,fd,3,0,0,0,0)) {return 0;}
        fd=fd+1;
    }
    store64(p,3|(1<<32));store64(p+8,4|(1<<32));
    if syscall(7,p,2,0,0,0,0)!= -1 || syscall(72,3,0,5,0,0,0)!= -1 {return 0;}
    store64(p,5|(1<<32));
    return syscall(7,p,1,0,0,0,0)== -1;
}
fn sb_connect(p) {
    if !sb_policy(p) || !sb_send(4,p,sb_hello(),1) {return 0;}
    let n=sb_expect(4,p,sb_target());if !n {return 0;}
    let host=sb_string(p,n,5);if !host {return 0;}
    return ssh_client_fd(3,host,cr_load32le(p+1),15000);
}
fn sb_verify(s,p) {
    if !st_untrusted(s) || ssh_epoch(s)!=1 {return 0;}
    cr_copy(p+1,st_pub(s),32);cr_copy(p+33,st_sid(s),32);
    cr_copy(p+65,st_host_signature(s),64);
    return sb_send(4,p,sb_proof(),129) && sb_expect(4,p,sb_pin())
        && ssh_verify_key(s,p+1);
}
fn sb_userauth(s,user,pub,sig) {
    if !su_ready(s,user,0) || !su_start(s) {return 0;}
    let c=su_userauth(s,user,"publickey");
    if !sw_byte(c,1) || !sw_text(c,"ssh-ed25519") || !sw_ed_put(c,pub,32) {return 0;}
    let msg=su_prefix(st_out(s),st_sid(s));
    if !crypto_ed25519_verify(pub,msg,36+sw_size(c),sig) {return 0;}
    return sw_ed_put(c,sig,64) && st_message(s,c) && su_login_reply(s)==1;
}
fn sb_authenticate(s,p) {
    if !sb_verify(s,p) || !sb_send(4,p,sb_sign(),1) {return 0;}
    let n=sb_expect(4,p,sb_auth());
    let user=sb_string(p,n,97);if !user {return 0;}
    store64(s+56,st_deadline(s));
    let ok=sb_userauth(s,user,p+1,p+33);
    return su_result(s,ok) && ssh_authenticated(s) && sb_send(4,p,sb_login(),1);
}
fn sb_start(s,p) {
    let n=sb_exchange(4,p,0);if !n {return 0;}
    if load8(p)==sb_exec() {
        let command=sb_string(p,n,1);
        if command && ssh_channel_exec(s,command) {return 1;}
    }else if load8(p)==sb_shell() {
        let term=sb_string(p,n,5);let size=cr_load32le(p+1);
        if term && sb_geometry(size) && ssh_channel_shell(s,term,size>>16,size&65535) {return 2;}
    }
    return 0;
}
// One input slot preserves a partial send across window changes. Resize
// is legal only for the PTY, and a second EOF or data after EOF is fatal.
fn sb_input_ok(type,shell,sent) {
    if type==sb_resize() {return shell==1;}
    return !sent && (type==sb_input() || type==sb_eof());
}
fn sb_take_input(s,q,shell,sent) {
    let p=q+23;
    let n=sb_receive(4,p);
    if n<0 {return -1;}
    if !n {return sent;}
    let type=load8(p);
    if !sb_input_ok(type,shell,sent) {return -1;}
    if type==sb_resize() {
        let size=cr_load32le(p+1);
        if !sb_geometry(size) || !ssh_channel_resize(s,size>>16,size&65535) {return -1;}
    }else if type==sb_eof() {
        if !ssh_channel_send_eof(s) {return -1;}
        return 1;
    }else if !sht_fill(q,n-1) {return -1;}
    return sent;
}
fn sb_take_output(s,p,stream) {
    let n=ssh_channel_take(s,p+1,32768,stream);
    let kind=load64(stream);
    return n>0 && n<=32768 && (kind==0 || kind==1)
        && sb_send(4,p,sb_stdout()+kind,n+1);
}
// Checked poll accepts exactly one socket. Probe the local nonblocking
// queue, then wait at most 15 ms for TCP, or zero when already busy.
// The x86-64 pollfd is reused throughout an idle session.
fn sb_pump(s,p,q,poll,shell) {
    let sent=0;
    while 1 {
        let pending=ssh_channel_pending(s);if pending<0 {return 0;}
        if pending && !sb_take_output(s,p,poll+8) {return 0;}
        if ssh_channel_closed(s) {
            if !ssh_channel_pending(s) {return 1;}
        }else {
            if !sent && ssh_channel_eof(s) && ssh_exit_status(s)>=0 {
                if !ssh_channel_send_eof(s) {return 0;}
                sent=1;
            }
            if sent && ssh_channel_eof(s) {return 1;}
            if !load64(q+8) && (!sent || shell) {
                sent=sb_take_input(s,q,shell,sent);if sent<0 {return 0;}
            }
            let events=1;
            if !sent && load64(q+8) && ssh_channel_capacity(s)>0 {events=5;}
            let queued=ssh_channel_queued(s);let wait=15;
            if pending || queued {wait=0;}
            sht_poll(poll,3,events,1);
            let ready=syscall(7,poll,1,wait,0,0,0);
            if ready<0 && ready!= -4 {return 0;}
            if ready>=0 {
                let active=sht_ready(poll);
                if active&32 {return 0;}
                if queued || (active&17) {
                    if !ssh_channel_pump(s) {return 0;}
                }else if active&8 {return 0;}
                if (active&4) && !ssh_channel_closed(s) && !sht_send(s,q) {return 0;}
            }
        }
    }
    return 0;
}
fn sb_run(s,p,q,poll) {
    if !sb_authenticate(s,p) {return -1;}
    let mode=sb_start(s,p);
    if !mode || !sb_send(4,p,sb_opened(),1) || !sb_pump(s,p,q,poll,mode==2)
        || !ssh_channel_finish(s) {return -1;}
    return ssh_exit_status(s);
}
fn sb_worker() {
    let bytes=32776+sht_slot()+16;
    let p=cr_alloc(bytes);if !p {return 1;}
    let s=sb_connect(p);let status= -1;
    if s {
        status=sb_run(s,p,p+32776,p+32776+sht_slot());
        ssh_close(s);
    }
    // Process failure must never be confused with a remote exit code.
    let ok=status>=0 && status<=255;
    if ok {store8(p+1,status);ok=sb_send(4,p,sb_exit(),2);}
    cr_free(p,bytes);
    return !ok;
}
