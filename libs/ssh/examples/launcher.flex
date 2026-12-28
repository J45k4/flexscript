// Trusted launcher. Build its sibling worker.flex with the exact grants
// documented in ../sandbox.md. No PATH search, shell or agent.
import "../sandbox-broker.flex";
import "../cli-arguments.flex";
import "io.flex";

fn sb_usage() {
    demo_text(2,"Usage: flexssh-sandbox HOST PORT KNOWN_HOSTS USER key|protected FILE ACTION\n");
    demo_text(2,"       flexssh-sandbox -F CONFIG [-o OPTION] [-p PORT] [-l USER] [-i FILE] [USER@]HOST key|protected ACTION\n");
    demo_text(2,"  ACTION     exec COMMAND | shell [TERM] | get REMOTE LOCAL | put LOCAL REMOTE\n");
    demo_text(2,"  protected reads the passphrase from descriptor 3, ending at EOF or LF.\n");
    return 2;
}
fn sb_operation(job,count,args) {
    if count<1 || count>3 {return 0;}
    let name=load64(args);let action=0;let text="xterm-256color";let local=0;
    if count>1 {text=load64(args+8);}
    if count==2 && demo_match(name,"exec") {action=sb_exec();}
    else if count<=2 && demo_match(name,"shell") {action=sb_shell();}
    else if count==3 && demo_match(name,"get") {action=sb_get();local=load64(args+16);}
    else if count==3 && demo_match(name,"put") {action=sb_put();local=text;text=load64(args+16);}
    else {return 0;}
    store64(job,action);store64(job+8,text);store64(job+16,local);return 1;
}
fn sb_mode(mode) {
    if demo_match(mode,"key") {return 0;}
    if demo_match(mode,"protected") {return 1;}
    return -1;
}
fn sb_positional(job,argc,argv) {
    if argc<8 || !sb_operation(job,argc-7,argv+56) {return -6;}
    return sb_launch(load64(argv+8),demo_port(load64(argv+16)),load64(argv+24),
        load64(argv+32),load64(argv+48),sb_mode(load64(argv+40)),job);
}
// Explicit -F selects native configuration. Keep the one-key, one-session,
// noninteractive policy even if a general-purpose client could do more.
fn sb_config_policy(c,action,protected) {
    let agent=ssh_config_agent(c);let tty=ssh_config_tty(c);
    if ssh_config_jump(c) || ssh_config_control(c) || ssh_config_master(c)
        || ssh_config_persist(c) || ssh_config_certificate(c,0)
        || (agent && !demo_match(agent,"none")) || (protected && ssh_config_batch(c))
        || (tty==1 && action==sb_shell()) || (tty>1 && action!=sb_shell()) {return 0;}
    return ssh_config_identity(c,0) && !ssh_config_identity(c,1);
}
fn sb_configured(job,w,argc,argv) {
    if argc<6 || !scl_prepare() || !scl_local(w,argv+(argc+1)*8) {return -6;}
    let c=ssh_config_new(load64(w+16),load64(w+24));if !c {return -6;}
    store64(w,c);
    let i=3;
    while i<argc && load8(load64(argv+i*8))==45 {
        let key=load64(argv+i*8);
        if i+1>=argc || !load8(key+1) || load8(key+2) {return -6;}
        let b=load8(key+1);
        if (b!=111 && b!=112 && b!=108 && b!=105)
            || !scl_value(w,b,load64(argv+i*8+8)) {return -6;}
        i=i+2;
    }
    if i+2>=argc || !sb_operation(job,argc-i-2,argv+8*(i+2)) {return -6;}
    let protected=sb_mode(load64(argv+8*(i+1)));
    if protected<0 || !scl_resolve(c,load64(argv+8*i),load64(argv+16),0,w+256)
        || !sb_config_policy(c,load64(job),protected) {return -6;}
    store64(job+24,c);
    return sb_launch(ssh_config_host(c),ssh_config_port(c),ssh_config_known(c),
        ssh_config_user(c),ssh_config_identity(c,0),protected,job);
}
fn main(argc,argv) {
    if argc<2 {return sb_usage();}
    let job=cr_alloc(40);if !job {return 255;}
    let result= -1;
    if demo_match(load64(argv+8),"-F") {
        let w=cr_alloc(scl_size());
        if w {result=sb_configured(job,w,argc,argv);scl_free(w);}
    }else {result=sb_positional(job,argc,argv);}
    cr_free(job,40);
    if result>=0 {return result;}
    if result== -6 {return sb_usage();}
    if result== -2 {return demo_error(0,"SSH connection or key exchange failed");}
    if result== -3 {return demo_error(0,"Untrusted host or unsafe known_hosts");}
    if result== -4 {return demo_error(0,"Login failed");}
    if result== -5 {return demo_error(0,"SSH operation failed");}
    return demo_error(0,"SSH sandbox setup or worker failed");
}
