// An unprivileged, one-connection service on 127.0.0.1. The peer can
// choose only two application operations. Never execute a peer string.
import "ssh";
import "io.flex";

fn echo_stream(s) {
    let p=cr_alloc(32768);if !p {return 0;}
    let ok=1;
    let n=ssh_channel_read(s,p,32768,0);
    while ok && n>0 {
        ok=ssh_channel_write(s,p,n);
        if ok {n=ssh_channel_read(s,p,32768,0);}
    }
    cr_free(p,32768);return ok && n==0;
}
fn echo_request(s) {
    let kind=ssh_server_request(s,0);
    if !kind {return 0;}
    let command=ssh_server_command(s);
    let ping=kind==1 && demo_match(command,"ping");
    let echo=kind==1 && demo_match(command,"echo");
    if !ping && !echo {return ssh_server_reply(s,0);}
    if !ssh_server_reply(s,1) {return 0;}
    if ping {
        return ssh_channel_write(s,"pong\n",5) && ssh_server_stderr(s,"flexscript\n",11)
            && ssh_server_exit(s,0);
    }
    return echo_stream(s) && ssh_server_exit(s,0);
}
fn echo_serve(port,user,keys) {
    let listener=ssh_tcp_listen(port,1);
    if listener<0 {return 0;}
    let fd= -1;
    if demo_print_port(ssh_tcp_port(listener)) {fd=ssh_tcp_accept(listener,30000);}
    sn_close(listener);
    if fd<0 {return 0;}
    let s=ssh_server_fd(fd,keys,15000);
    crypto_wipe(keys,32);
    if !s {return 0;}
    let ok=ssh_server_auth(s,user,keys+32) && echo_request(s);
    if !ok {demo_error(s,"SSH service failed");}
    ssh_close(s);return ok;
}
fn main(argc,argv) {
    if argc!=5 {
        demo_text(2,"Usage: echo-server PORT HOST_KEY USER AUTHORIZED_PUBKEY\n");
        return 2;
    }
    let keys=cr_alloc(64);if !keys {return 1;}
    let ok=ssh_key_load(load64(argv+16),0,0,keys)
        && ssh_public_key(load64(argv+32),keys+32)
        && echo_serve(demo_port(load64(argv+8)),load64(argv+24),keys);
    cr_free(keys,64);
    return !ok;
}
