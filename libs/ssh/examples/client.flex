// Native flexssh. Keep the explicit positional interface for existing
// scripts, including its non-interactive trust and passphrase-fd rules.
import "../cli.flex";

fn client_usage() {
    demo_text(2,"Usage: flexssh HOST PORT KNOWN_HOSTS USER IDENTITY ACTION\n");
    demo_text(2,"  IDENTITY   key FILE | protected FILE | agent SOCKET PUBLIC_KEY\n");
    demo_text(2,"  ACTION     exec COMMAND | shell [TERM] | get REMOTE LOCAL | put LOCAL REMOTE\n");
    demo_text(2,"             forward LOCAL_PORT TARGET PORT\n");
    demo_text(2,"  protected reads the passphrase from descriptor 3, ending at EOF or LF.\n");
    return 2;
}
// A separate inherited pipe lets the caller supply a passphrase without
// exposing it in argv or taking stdin away from the session.
fn client_passphrase(buf) {
    let n=0;
    while n<=1024 {
        let got=syscall(0,3,buf+n,1,0,0,0);
        if !got || (got==1 && load8(buf+n)==10) {return n;}
        if got==1 {n=n+1;}
        else if got!= -4 {return -1;}
    }
    return -1;
}
fn client_login(s,user,mode,identity,pubfile) {
    if demo_match(mode,"key") {return ssh_auth_key(s,user,identity,0,0);}
    let w=cr_alloc(1025);if !w {return 0;}
    let ok=0;
    if demo_match(mode,"protected") && ssh_fd(s)!=3 {
        let n=client_passphrase(w);
        ok=n>0 && ssh_auth_key(s,user,identity,w,n);
    }else if demo_match(mode,"agent") {
        ok=ssh_public_key(pubfile,w) && ssh_auth_agent(s,user,identity,w);
    }
    cr_free(w,1025);return ok;
}
fn client_file(s,action,a,b) {
    let f=ssh_sftp_open(s);if !f {return 0;}
    let ok=0;
    if demo_match(action,"get") {ok=ssh_sftp_get(f,a,b);}
    else {ok=ssh_sftp_put(f,a,b);}
    return ssh_sftp_close(f) && ok;
}
fn client_forward(s,args) {
    let port=demo_port(load64(args+8));let dest=demo_port(load64(args+24));
    if port<0 || dest<1 {return 0;}
    let listener=ssh_tcp_listen(port,1);
    if listener<0 {return 0;}
    let ok=demo_print_port(ssh_tcp_port(listener))
        && ssh_forward_once(s,listener,load64(args+16),dest,60000);
    sn_close(listener);
    return ok;
}
// Reject malformed positional forms before connecting or reading a key.
// In particular, never reinterpret their paths or secrets as a command.
fn client_action_valid(argc,args) {
    if argc<1 {return 0;}
    let name=load64(args);
    if demo_match(name,"exec") {return argc==2 && load8(load64(args+8));}
    if demo_match(name,"shell") {return argc==1 || argc==2;}
    if demo_match(name,"get") || demo_match(name,"put") {
        return argc==3 && load8(load64(args+8)) && load8(load64(args+16));
    }
    return argc==4 && demo_match(name,"forward") && demo_port(load64(args+8))>=0
        && load8(load64(args+16)) && demo_port(load64(args+24))>0;
}
fn client_operation(s,argc,args) {
    let name=load64(args);
    let status= -1;
    if argc==2 && demo_match(name,"exec") {status=ssh_exec(s,load64(args+8));}
    else if argc<=2 && demo_match(name,"shell") {
        let term=0;if argc==2 {term=load64(args+8);}
        status=ssh_shell(s,term);
    }else if argc==3 && (demo_match(name,"get") || demo_match(name,"put")) {
        if client_file(s,name,load64(args+8),load64(args+16)) {return 0;}
    }else if argc==4 && demo_match(name,"forward") {
        if client_forward(s,args) {return 0;}
    }else {return client_usage();}
    if status<0 || status>255 {return demo_error(s,"SSH operation failed");}
    return status;
}
fn client_legacy(argc,argv) {
    if argc<8 {return client_usage();}
    let mode=load64(argv+40);let action=7;let pubfile=0;
    if demo_match(mode,"agent") {
        if argc<9 {return client_usage();}
        pubfile=load64(argv+56);action=8;
    }else if !demo_match(mode,"key") && !demo_match(mode,"protected") {return client_usage();}
    let port=demo_port(load64(argv+16));
    if port<=0 || !load8(load64(argv+24)) || !load8(load64(argv+32)) || !load8(load64(argv+48))
        || (pubfile && !load8(pubfile)) || !client_action_valid(argc-action,argv+action*8) {
        return client_usage();
    }
    if demo_match(mode,"protected") && syscall(72,3,1,0,0,0,0)<0 {return 255;}
    let s=ssh_connect(load64(argv+8),port,15000);
    if !s {return demo_error(0,"SSH connection or key exchange failed");}
    let code=255;
    if !ssh_verify_host(s,load64(argv+24)) {demo_error(s,"Untrusted host");}
    else if !client_login(s,load64(argv+32),mode,load64(argv+48),pubfile) {demo_error(s,"Login failed");}
    else {code=client_operation(s,argc-action,argv+action*8);}
    ssh_close(s);return code;
}

// A numeric second word or an identity selector in the legacy position
// reserves this syntax. A leading option (including --) is unambiguous.
fn client_positional(argc,argv) {
    if argc<3 || load8(load64(argv+8))==45 {return 0;}
    if argc>=6 {
        let mode=load64(argv+40);
        if demo_match(mode,"agent") || demo_match(mode,"key") || demo_match(mode,"protected") {return 1;}
    }
    let p=load64(argv+16);
    if load8(p)==45 || load8(p)==43 {p=p+1;}
    if !load8(p) {return 0;}
    while load8(p)>=48 && load8(p)<=57 {p=p+1;}
    return !load8(p);
}
fn main(argc,argv) {
    if !scl_prepare() {return 255;}
    if client_positional(argc,argv) {return client_legacy(argc,argv);}
    return scl_main(argc,argv);
}
