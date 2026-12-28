// Start the future owner *before* opening SSH or creating jump helpers.
// The short-lived intermediate process leaves no child to reap in a
// long-running caller. Keep the controlling terminal through login, then
// detach and publish before reporting success on a private socketpair.
import "control-wire.flex";

fn sctl_pair(a,b) {return a>=3 && b>=3 && sn_fd(a) && sn_fd(b) && a!=b;}
fn sctl_message(fd,p,value,sending,end) {
    store8(p,0);
    if sending {store8(p,value);}
    let event=1;if sending {event=4;}
    while sn_poll(fd,event,end,p+8) {
        let n=0;
        if sending {n=sctl_send(fd,p,1);}
        else {n=sctl_recv(fd,p,1);}
        if n {return n==1 && load8(p)==value;}
    }
    return 0;
}
// The startup caller must still be present when the listener is ready.
// A closed socket, an invalid reply or a timeout retires the listener.
fn sctl_confirm(fd,p) {
    let end=sn_deadline(sn_clock(p+8),15000);
    return sctl_message(fd,p,1,1,end) && sctl_message(fd,p,2,0,end);
}
fn sctl_wait(pid,fd,p) {
    store64(p,0);
    let r=syscall(61,pid,p,0,0,0,0);
    while r== -4 {r=syscall(61,pid,p,0,0,0,0);}
    if r!=pid || load64(p) {return 0;}
    let end=sn_deadline(sn_clock(p+8),600000);
    if !sctl_message(fd,p,1,0,end) {return 0;}
    end=sn_deadline(sn_clock(p+8),15000);
    return sctl_message(fd,p,2,1,end) && sctl_message(fd,p,3,0,end);
}
fn sctl_spawn(p) {
    // Default SIGCHLD disposition, no SA_NOCLDWAIT. The caller must be
    // single threaded with no competing waiters, like ssh_jump_open.
    if syscall(13,17,0,p,8,0,0) || load64(p) || (load64(p+8)&2)
        || syscall(53,1,0x80805,0,p,0,0) {return -1;}
    let fd=cr_load32le(p);let notify=cr_load32le(p+4);
    let pid= -1;
    if sctl_pair(fd,notify) {pid=syscall(57,0,0,0,0,0,0);}
    if !pid {
        sn_close(fd);
        let child=syscall(57,0,0,0,0,0,0);
        if !child {return notify;}
        syscall(60,child<0,0,0,0,0,0);return -1;
    }
    sn_close(notify);
    let ok=pid>0 && sctl_wait(pid,fd,p);
    sn_close(fd);
    if ok {return 0;}
    return -1;
}
// -1 startup failed, 0 parent (master ready), >=3 child notification fd.
// The child must either call ssh_control_serve or exit on login failure.
fn ssh_control_fork() {
    let p=cr_alloc(32);if !p {return -1;}
    let r=sctl_spawn(p);
    cr_free(p,32);return r;
}

fn sctl_keep(a,b) {
    if !sctl_pair(a,b) {return 0;}
    if a>b {let swap=a;a=b;b=swap;}
    return (a==3 || !syscall(436,3,a-1,0,0,0,0))
        && (a+1==b || !syscall(436,a+1,b-1,0,0,0,0))
        && !syscall(436,b+1,0xffffffff,0,0,0,0);
}
fn sctl_detach(fd,notify,w) {
    store64(w+16,syscall(107,0,0,0,0,0,0));
    if !sctl_pair(fd,notify) || !sfr_socket_is(notify,3,5,w+32)
        || !sctl_peer(w,notify) || syscall(112,0,0,0,0,0,0)<0 {return 0;}
    let null=syscall(257,-100,"/dev/null",0xa0002,0,0,0);
    if null<0 {return 0;}
    let ok=syscall(33,null,0,0,0,0,0)==0 && syscall(33,null,1,0,0,0,0)==1
        && syscall(33,null,2,0,0,0,0)==2;
    if null>=3 {sn_close(null);}
    return ok && sctl_keep(fd,notify);
}
