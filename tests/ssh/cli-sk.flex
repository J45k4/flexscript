// Test-only adapter for the command client's offer and signing code.
// The installed client opens a validated hidraw device instead of using
// this inherited socket. The PIN is the virtual fixture's public test PIN.
import "ssh/cli-auth.flex";
import "ssh/examples/io.flex";

fn csk_session(c,s,fd,mode) {
    let user=ssh_config_user(c);
    if !scl_trusted(s) || !su_ready(s,user,0) {return 10;}
    store64(s+56,st_deadline(s));
    let key=scl_security_key(s,c);if !key {return 11;}
    let dev=fido_hid_fd(fd,5000);
    let pin=0;let n=0;
    if demo_match(mode,"pin") {pin="417269";n=6;}
    let reply=scl_sk_submit(s,user,key,dev,pin,n);
    fido_close(dev);ssh_sk_free(key);
    if !sm_continue(s,user,reply,0,-1,-1) || !ssh_authenticated(s) {return 12;}
    return ssh_exec(s,"printf signed");
}
fn main(argc,argv) {
    if argc!=9 || !demo_match(load64(argv+32),"ssh") {return 1;}
    let c=ssh_config_new("/tmp",load64(argv+64));
    if !c || !ssh_config_set(c,"IdentityFile",load64(argv+40))
        || !ssh_config_set(c,"Port",load64(argv+48)) || !ssh_config_set(c,"UserKnownHostsFile",load64(argv+56))
        || !ssh_config_resolve(c,"127.0.0.1","none") {return 2;}
    let s=ssh_connect_known(ssh_config_host(c),ssh_config_port(c),ssh_config_known(c),10000);
    let status=csk_session(c,s,demo_port(load64(argv+8)),load64(argv+16));
    ssh_close(s);ssh_config_free(c);
    return status;
}
