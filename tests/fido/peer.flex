// Test-only adapter selecting an inherited virtual CTAPHID device.
// Secrets below are disposable test data. Shipping tools accept no PIN
// on the command line and open only validated USB devices.
import "fido/credential.flex";
import "ssh/sk.flex";
import "ssh/terminal.flex";
import "ssh/examples/io.flex";

fn peer_create(dev,alg,uv,pin,pn,path) {
    let c=fido_make_credential(dev,"ssh:","account",7,"alice",alg,0,uv,pin,pn);
    if !c {return 10;}
    let key=ssh_sk_new(fido_cred_rp(c),alg,fido_cred_pub(c),fido_cred_id(c),fido_cred_id_len(c),uv);
    fido_cred_free(c);
    if !key {return 11;}
    let w=cr_alloc(1024);
    let n=ssh_sk_line(key,w,1024);
    let ok=n>0 && ssh_sk_save(key,path) && demo_write(1,w,n);
    ssh_sk_free(key);cr_free(w,1024);
    if !ok {return 12;}
    return 0;
}
fn peer_ssh(dev,pin,pn,path,argv) {
    let port=demo_port(load64(argv));
    let s=ssh_connect_known("127.0.0.1",port,load64(argv+8),10000);
    if !s {return 30;}
    let user=load64(argv+16);
    let key=ssh_sk_load(path,0,0);
    if !key || !ssh_auth_sk(s,user,key,dev,pin,pn,0) || !ssh_authenticated(s) {return 31;}
    ssh_sk_free(key);
    let code=ssh_exec(s,"printf signed");
    ssh_close(s);
    return code;
}
fn main(argc,argv) {
    if argc<6 {return 2;}
    let fd=demo_port(load64(argv+8));let mode=load64(argv+16);
    let pin=0;let pn=0;let uv=!demo_match(mode,"touch");
    if demo_match(mode,"pin") {pin="417269";pn=6;}
    let alg= -7;if demo_match(load64(argv+24),"ed") {alg= -8;}
    let op=load64(argv+32);let path=load64(argv+40);
    let dev=fido_hid_fd(fd,5000);if !dev {return 3;}
    let code=2;
    if demo_match(op,"create") {code=peer_create(dev,alg,uv,pin,pn,path);}
    if demo_match(op,"ssh") && argc==9 {code=peer_ssh(dev,pin,pn,path,argv+48);}
    fido_close(dev);
    return code;
}
