// One process per operation. Only the master receives host trust material
// and a private key. All destinations come from the loopback test.
import "../../libs/ssh/control.flex";
import "../../libs/ssh/examples/io.flex";

fn control_master_test(path,host,port,user,args,background,idle) {
    let notify= -1;
    if background==2 {
        notify=demo_port(load64(args+32));
        if notify<3 {return 2;}
    }else if background {
        notify=ssh_control_fork();
        if notify<0 {return 12;}
        if !notify {return 0;}
    }
    let s=ssh_connect_known(host,port,load64(args),15000);
    if !s {return 10;}
    let ok=ssh_auth_key(s,user,load64(args+8),0,0) && ssh_set_keepalive(s,250,5)
        && ssh_control_serve(s,path,load64(args+16),idle,notify);
    if !ok {demo_error(s,"Control master failed");}
    ssh_close(s);
    if !ok {return 11;}
    return 0;
}
fn control_file_test(path,host,port,user,args,upload) {
    let f=ssh_control_sftp_open(path,host,port,user);
    if !f {return 255;}
    let local=load64(args);let remote=load64(args+8);
    let recursive=demo_port(load64(args+16));let resume=demo_port(load64(args+24));
    let depth=demo_port(load64(args+32));let ok=0;
    if upload {ok=ssh_sftp_upload(f,local,remote,recursive,resume,depth);}
    else {ok=ssh_sftp_download(f,remote,local,recursive,resume,depth);}
    if !ssh_sftp_close(f) {return 255;}
    return !ok;
}
fn control_tunnel_test(path,host,port,user,target,cmd) {
    let t=ssh_control_tunnels_new(path,host,port,user);
    if !t {return 255;}
    let local=ssh_control_tunnels_add(t,1,0,"127.0.0.1",target);
    let dynamic=ssh_control_tunnels_add(t,3,0,0,0);
    let remote=ssh_control_tunnels_add(t,2,0,"127.0.0.1",target);
    let code=255;
    if local && dynamic && remote && demo_print_port(local) && demo_print_port(dynamic)
        && demo_print_port(remote) {
        if cmd {code=ssh_control_tunnels_terminal(t,cmd,0);}
        else if ssh_control_tunnels_run(t) {code=0;}
    }
    if !ssh_control_tunnels_free(t) || code<0 || code>255 {return 255;}
    return code;
}
fn main(argc,argv) {
    if argc<6 {return 2;}
    let path=load64(argv+8);let host=load64(argv+16);
    let port=demo_port(load64(argv+24));let user=load64(argv+32);let op=load64(argv+40);
    if argc==9 && demo_match(op,"master") {return control_master_test(path,host,port,user,argv+48,0,0);}
    if (argc==10 && (demo_match(op,"daemon") || demo_match(op,"idle")))
        || (argc==11 && demo_match(op,"notify")) {
        let ms=demo_port(load64(argv+72));
        if ms<0 && !demo_match(load64(argv+72),"-1") {return 2;}
        let mode=demo_match(op,"daemon");if argc==11 {mode=2;}
        return control_master_test(path,host,port,user,argv+48,mode,ms);
    }
    if argc==6 && demo_match(op,"check") {return !ssh_control_check(path,host,port,user);}
    if argc==6 && demo_match(op,"stop") {return !ssh_control_stop(path,host,port,user);}
    if argc==6 && demo_match(op,"absent") {return !ssh_control_absent(path);}
    if argc==11 && (demo_match(op,"upload") || demo_match(op,"download")) {
        return control_file_test(path,host,port,user,argv+48,demo_match(op,"upload"));
    }
    if (argc==7 || argc==8) && demo_match(op,"forward") {
        let command=0;if argc==8 {command=load64(argv+56);}
        return control_tunnel_test(path,host,port,user,demo_port(load64(argv+48)),command);
    }
    if (argc==6 && demo_match(op,"shell")) || ((argc==6 || argc==7) && demo_match(op,"pty")) {
        let cmd=0;let term=0;
        if argc==7 {cmd=load64(argv+48);}
        if demo_match(op,"pty") {term="xterm-256color";}
        let result=ssh_control_terminal(path,host,port,user,cmd,term);
        if result<0 || result>255 {return 255;}
        return result;
    }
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
