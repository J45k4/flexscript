// OpenSSH integration driver. All credentials, ports and target listeners
// are disposable and supplied by tunnels.py. Keep an unrelated subsystem
// selected throughout forwarding to exercise selection restoration.
import "ssh/tunnels.flex";
import "../../libs/ssh/examples/io.flex";

fn tunnel_test_run(s,t,target,refused,allow) {
    let h=ssh_channel_current(s);
    if !h || !ssh_set_keepalive(s,500,5) || !ssh_set_rekey_limit(s,262144) {return 10;}
    let local=ssh_tunnels_add(t,1,0,"127.0.0.1",target);
    let socks=ssh_tunnels_add(t,3,0,0,0);
    if !local || !socks || ssh_tunnels_add(t,3,local,0,0) {return 11;}
    // Force short writes on a slow client without large test transfers.
    let opt=t+256;store64(opt,8192);
    if syscall(54,load64(stu_rule(t,0)+16),1,7,opt,4,0)!=0 {return 12;}
    let remote=ssh_tunnels_add(t,2,0,"localhost",target);
    if (remote!=0)!=allow {return 13;}
    let unavailable=0;
    if allow {
        unavailable=ssh_tunnels_add(t,2,0,"127.0.0.1",refused);
        if !unavailable || ssh_tunnels_add(t,2,remote,"127.0.0.1",target) {return 14;}
    }
    if !demo_print_port(local) || !demo_print_port(socks) {return 15;}
    if allow && (!demo_print_port(remote) || !demo_print_port(unavailable)) {return 16;}
    if !ssh_tunnels_run(t) || ssh_channel_current(s)!=h {return 17;}
    if allow && ssh_epoch(s)<2 {return 21;}
    return 0;
}
fn tunnel_test(s,target,refused,allow) {
    if !ssh_channel_subsystem(s,"sftp") {return 3;}
    let h=ssh_channel_current(s);
    let t=ssh_tunnels_new(s);if !t {return 4;}
    let rc=tunnel_test_run(s,t,target,refused,allow);
    let remote=load64(stu_rule(t,2)+8);
    let ok=ssh_tunnels_free(t);
    if rc {return rc;}
    if !ok || ssh_channel_current(s)!=h {return 18;}
    // Both endpoints must have retired the ephemeral listener. Re-register
    // its actual port on the same connection, then cancel the fixed port.
    if allow && (ssh_remote_listen(s,remote)!=remote || !ssh_remote_cancel(s,remote)) {return 22;}
    if !ssh_channel_send_eof(s) || !ssh_channel_finish(s) {return 19;}
    // A successful close still leaves a usable authenticated transport.
    if !ssh_channel_subsystem(s,"sftp") || !ssh_channel_send_eof(s)
        || !ssh_channel_finish(s) {return 20;}
    return 0;
}
fn main(argc,argv) {
    if argc!=8 {return 1;}
    let s=ssh_connect_known("127.0.0.1",demo_port(load64(argv+8)),load64(argv+16),10000);
    if !s || ssh_tunnels_new(s) || !ssh_auth_key(s,load64(argv+24),load64(argv+32),0,0) {
        demo_error(s,"Tunnel fixture authentication");ssh_close(s);return 2;
    }
    let rc=tunnel_test(s,demo_port(load64(argv+40)),demo_port(load64(argv+48)),
        demo_match(load64(argv+56),"allow"));
    if rc {demo_error(s,"SSH tunnel test");}
    ssh_close(s);return rc;
}
