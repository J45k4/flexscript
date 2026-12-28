// One process per operation. Only the foreground master has host trust
// material and a private key. All destinations come from the loopback test.
import "../../libs/ssh/control.flex";
import "../../libs/ssh/examples/io.flex";

fn control_master_test(path,host,port,user,args) {
    let s=ssh_connect_known(host,port,load64(args),15000);
    if !s {return 10;}
    let ok=ssh_auth_key(s,user,load64(args+8),0,0) && ssh_set_keepalive(s,250,5)
        && ssh_control_master(s,path,load64(args+16));
    if !ok {demo_error(s,"Control master failed");}
    ssh_close(s);
    if !ok {return 11;}
    return 0;
}
fn main(argc,argv) {
    if argc<6 {return 2;}
    let path=load64(argv+8);let host=load64(argv+16);
    let port=demo_port(load64(argv+24));let user=load64(argv+32);let op=load64(argv+40);
    if argc==9 && demo_match(op,"master") {return control_master_test(path,host,port,user,argv+48);}
    if argc==6 && demo_match(op,"check") {return !ssh_control_check(path,host,port,user);}
    if argc==6 && demo_match(op,"stop") {return !ssh_control_stop(path,host,port,user);}
    if argc==7 && demo_match(op,"exec") {
        let code=ssh_control_exec(path,host,port,user,load64(argv+48));
        if code<0 || code>255 {return 255;}
        return code;
    }
    if argc==6 && demo_match(op,"listen") {
        let w=cr_alloc(512);if !w {return 2;}
        let fd=sctl_listen(w,path);
        if fd<0 {cr_free(w,512);return 1;}
        sctl_release(w,1);sn_close(fd);
        return cr_free(w,512);
    }
    return 2;
}
