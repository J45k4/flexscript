// One authenticated jump host. The helper is a fork of this native
// process. It owns only the first transport and a private socket endpoint.
// The parent runs a fresh signed SSH exchange *through* that endpoint.
// No helper executable, local shell, command string or forwarded agent.
import "forward.flex";
import "connection.flex";

fn sj_endpoints(a,b) {return a>=3 && a<=2147483647 && b>=3 && b<=2147483647 && a!=b;}
fn sj_ranges(a,b,w) {
    store64(w,a-1);store64(w+8,a+1);
    store64(w+16,b-1);store64(w+24,b+1);
    return 1;
}
fn sj_isolate(a,b,parent,w) {
    if !sj_endpoints(a,b) || parent<=0 || syscall(157,1,9,0,0,0,0)
        || syscall(110,0,0,0,0,0,0)!=parent || syscall(112,0,0,0,0,0,0)<0 {return 0;}
    if a>b {sj_ranges(b,a,w);}else {sj_ranges(a,b,w);}
    // Gaps between descriptors may be empty. close_range is inclusive.
    return !syscall(436,0,load64(w),0,0,0,0)
        && (load64(w+8)>load64(w+16) || !syscall(436,load64(w+8),load64(w+16),0,0,0,0))
        && !syscall(436,load64(w+24),0xffffffff,0,0,0,0);
}
fn sj_child(s,fd,parent,scratch) {
    if !sj_isolate(ssh_fd(s),fd,parent,scratch) {return 1;}
    let size=32+2*sfr_slot();let w=cr_alloc(size);
    let ok=w && sfr_relay(s,fd,0,w);
    sn_close(fd);cr_free(w,size);
    ssh_close(s);
    return !ok;
}
// The caller must be single-threaded, with the default SIGCHLD disposition
// and no competing waiters. Never signal after ECHILD or a successful wait.
fn sj_wait(pid,p,flags) {
    let r=syscall(61,pid,p,flags,0,0,0);
    while r== -4 {r=syscall(61,pid,p,flags,0,0,0);}
    return r;
}
fn sj_reap(pid,p) {
    let end=sn_deadline(sn_clock(p),1000);
    let r=sj_wait(pid,p,1);
    while !r && sn_left(sn_clock(p),end) {
        syscall(7,0,0,10,0,0,0);
        r=sj_wait(pid,p,1);
    }
    if !r {
        // wait4 confirmed the child is still ours and has not been reaped.
        if syscall(62,pid,9,0,0,0,0) {return 0;}
        r=sj_wait(pid,p,0);
    }
    return r==pid;
}
fn ssh_jump_session(j) {if j<=0 {return 0;}return load64(j);}
fn ssh_jump_close(j) {
    if j<=0 {return 0;}
    ssh_close(load64(j));
    let ok=sj_reap(load64(j+8),j+16);
    cr_free(j,304);return ok;
}
fn sj_disposition(handler,flags) {return !handler && !(flags&2);}
fn sj_fork(s,j) {
    let parent=syscall(39,0,0,0,0,0,0);
    let w=j+16;
    if parent<=0 || syscall(13,17,0,w,8,0,0) || !sj_disposition(load64(w),load64(w+8))
        || syscall(53,1,0x80801,0,w,0,0) {return -1;}
    let fd=cr_load32le(w);let other=cr_load32le(w+4);
    let pid= -1;
    if sj_endpoints(fd,other) {pid=syscall(57,0,0,0,0,0,0);}
    if !pid {
        let status=sj_child(s,other,parent,w);
        syscall(60,status,0,0,0,0,0);return -1;
    }
    sn_close(other);
    if pid<0 {sn_close(fd);return -1;}
    store64(j+8,pid);return fd;
}
// Consume the exclusive authenticated first hop on every outcome. The
// returned object owns the destination session and the helper until close.
// A successful constructor still requires destination trust and login.
fn sj_connect(s,host,port,timeout_ms,c) {
    if !sfr_ready(s) || ssh_fd(s)<3 || !sfr_host(host) || !sfr_options(ssh_fd(s),port,timeout_ms)
        || !ssh_channel_direct(s,host,port,"127.0.0.1",0) {return ssh_close(s);}
    let j=cr_alloc(304);if !j {return ssh_close(s);}
    cr_copy(j+48,host,sw_len(host)+1);
    let fd=sj_fork(s,j);
    if fd<0 {ssh_close(s);return cr_free(j,304);}
    // The child now owns this connection. Close the parent's duplicate
    // without sending a DISCONNECT through the child's socket.
    store64(s+40,0);ssh_close(s);
    let dest=0;
    if c {dest=ssh_client_fd_config(fd,c);}
    else {dest=ssh_client_fd(fd,j+48,port,timeout_ms);}
    if !dest {ssh_jump_close(j);return 0;}
    store64(j,dest);return j;
}
fn ssh_jump_open(s,host,port,timeout_ms) {return sj_connect(s,host,port,timeout_ms,0);}
fn ssh_jump_open_config(s,c) {
    return sj_connect(s,ssh_config_host(c),ssh_config_port(c),ssh_config_timeout(c),c);
}
