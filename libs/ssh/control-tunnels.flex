// A forwarding group is one live control connection. The same socket
// can become a terminal, tying every listener to that session's lifetime.
// For -N, release all listeners on a signal or a client disconnect.
import "control-client.flex";

// fd, rule count, destination port, host[256], user[256], then scratch
// for poll, signal state and the largest (279 byte) ADD record.
fn ssh_control_tunnels_new(path,host,port,user) {
    let t=cr_alloc(1088);if !t {return 0;}
    let fd=sctl_open(path,13,host,port,user);
    if fd<3 {
        if fd>=0 {sn_close(fd);}
        return cr_free(t,1088);
    }
    store64(t,fd);store64(t+16,port);
    cr_copy(t+24,host,sw_len(host)+1);cr_copy(t+280,user,sw_len(user)+1);
    return t;
}
fn ssh_control_tunnels_add(t,kind,port,host,target_port) {
    if t<=0 || load64(t)<3 || load64(t+8)>=stu_listeners() {return 0;}
    let w=t+768;
    let n=sctl_rule(w,kind,port,host,target_port);if !n {return 0;}
    let assigned=sctl_ack(t+536,load64(t),-1,14,w+32,n);
    if !assigned || (port && assigned!=port) {
        sn_close(load64(t));store64(t,-1);return 0;
    }
    store64(t+8,load64(t+8)+1);
    return assigned;
}
fn ssh_control_tunnels_terminal(t,command,term) {
    if t<=0 || load64(t)<3 || !load64(t+8) {return -1;}
    return sctl_terminal(0,t+24,load64(t+16),t+280,command,term,t);
}
fn ssh_control_tunnels_run(t) {
    if t<=0 || load64(t)<3 || !load64(t+8) {return 0;}
    let p=t+536;let g=p+64;
    let sig=sht_guard(g,0);if sig<0 {return 0;}
    sht_poll(p,sig,1,1);sht_poll(p+8,load64(t),1,1);
    let r=syscall(7,p,2,-1,0,0,0);
    while r== -4 {r=syscall(7,p,2,-1,0,0,0);}
    let ok=r>0 && (sht_ready(p)&1) && !sht_ready(p+8);
    // A user interruption is normal for a forwarding-only operation.
    if ok {sht_signals(g,sig);}
    return sht_unguard(g,sig) && ok;
}
fn ssh_control_tunnels_free(t) {
    if t<=0 {return 0;}
    let ok=1;
    if load64(t)>=0 {
        ok=sctl_ack(t+536,load64(t),-1,15,t+768,sctl_header(t+768,15,0));
        sn_close(load64(t));
    }
    cr_free(t,1088);return ok;
}
