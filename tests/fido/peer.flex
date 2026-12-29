// Test-only adapter selecting an inherited virtual CTAPHID device.
// Secrets below are disposable test data. Shipping tools accept no PIN
// on the command line and open only validated USB devices.
import "fido";
import "fido/identity.flex";
import "fido/authorize.flex";
import "fido/git.flex";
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
fn peer_assert(dev,alg,uv,pin,pn,resident) {
    let c=fido_make_credential_ex(dev,"app:test","account",7,"alice",alg,resident,uv,pin,pn,"exclude",7);
    if !c {return 10;}
    let w=cr_alloc(104);if !w {return 11;}
    let checked=fido_cred_parse("app:test",fido_cred_data(c),fido_cred_size(c),uv);
    if !checked || fido_cred_parse("other",fido_cred_data(c),fido_cred_size(c),uv) {return 12;}
    fido_cred_free(c);
    cr_fill(w+32,0xa5,72);
    if !crypto_sha256("challenge",9,w) {return 13;}
    if fido_assert(dev,checked,w,uv,pin,pn,0,w+32)!= -1 {return 15;}
    let count=fido_assert(dev,checked,w,uv,pin,pn,fido_cred_counter(checked),w+32);
    fido_cred_free(checked);
    if count<0 {
        let i=32;
        while i<104 {if load8(w+i)!=0xa5 {return 14;}i=i+1;}
        return 20;
    }
    if count!=2 || !demo_write(1,w+32,72) {return 21;}
    return cr_free(w,104);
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
    if demo_match(op,"assert") {code=peer_assert(dev,alg,uv,pin,pn,demo_match(path,"rk"));}
    if demo_match(op,"ssh") && argc==9 {code=peer_ssh(dev,pin,pn,path,argv+48);}
    if demo_match(op,"enroll") && argc==7 {
        code=40;
        if fcl_create(dev,alg,1+uv,path,"alice",load64(argv+48)) {code=0;}
    }
    if demo_match(op,"git") {
        code=41;
        if fgit_run(dev,argc-5,argv+40) {code=0;}
    }
    if demo_match(op,"approve") && (argc==8 || argc==9) {
        let file=0;if argc==9 {file=load64(argv+64);}
        code=42;
        if fido_authorize(dev,1+uv,path,load64(argv+48),load64(argv+56),file) {code=0;}
    }
    fido_close(dev);
    return code;
}
