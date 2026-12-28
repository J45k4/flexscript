// The command front end owns all descriptors and sessions it creates.
// Network connections and remote commands never run during -G or -O.
import "../ssh.flex";
import "cli-auth.flex";
import "examples/io.flex";

fn scl_help(fd) {
    if !demo_text(fd,"Usage: flexssh [options] [user@]host [command [argument ...]]\n")
        || !demo_text(fd,"       flexssh [options] --get|--put [-r] [--resume] [--pipeline 1..16] host source target\n")
        || !demo_text(fd,"  -F file|none   -o key=value   -l user   -p port   -i identity   -J [user@]jump[:port][,jump...]   -C compress\n")
        || !demo_text(fd,"  -G print config   -v show signed fingerprint and ciphers   -t request PTY   -T disable PTY\n")
        || !demo_text(fd,"  -L port:host:port   -R port:host:port   -D port   -N forward only (loopback listeners)\n")
        || !demo_text(fd,"  -M -S path -N start master   -S path reuse master   -S path -O check|exit host\n")
        || !demo_text(fd,"  --auth key|key-mfa|password|password-mfa|keyboard-interactive|agent|sk|sk-mfa\n")
        || !demo_text(fd,"  --agent socket   --device /dev/hidrawN   --pin   -- end options\n")
        || !demo_text(fd,"  Default keys id_ed25519, id_ecdsa, id_rsa. Unknown hosts require confirmation on /dev/tty.\n") {return 255;}
    if fd==1 {return 0;}
    return 2;
}
fn scl_line(name,value) {
    return demo_text(1,name) && demo_text(1," ") && demo_text(1,value) && demo_text(1,"\n");
}
fn scl_yes(value) {if value {return "yes";}return "no";}
fn scl_master(w,c) {
    if load64(w+120) {return 1;}
    return ssh_config_master(c);
}
fn scl_show_policy(w,c,buf) {
    let kex=ssh_config_kex(c);if !kex {kex=kx_default_kex();}
    let hosts=ssh_config_hostkeys(c);if !hosts {hosts=kx_default_host();}
    let mode=scl_master(w,c);let master=scl_yes(mode);if mode==2 {master="auto";}
    let tty="auto";let request=ssh_config_tty(c);
    if load64(w+48) {request=load64(w+48);}
    if request==3 {tty="force";}else if request {tty=scl_yes(request==2);}
    let ms=ssh_config_persist(c);let persist=scl_yes(ms);
    if ms>0 {persist=scfg_decimal(buf,ms/1000);}
    return scl_line("controlmaster",master) && scl_line("controlpersist",persist)
        && scl_line("requesttty",tty) && scl_line("compression",scl_yes(ssh_config_compression(c)))
        && scl_line("identitiesonly",scl_yes(ssh_config_identities_only(c)))
        && scl_line("kexalgorithms",kex) && scl_line("hostkeyalgorithms",hosts);
}
fn scl_show(w,c) {
    let buf=w+208;
    let policy="yes";if ssh_config_ask(c) {policy="ask";}
    if !scl_line("hostname",ssh_config_host(c)) || !scl_line("user",ssh_config_user(c))
        || !scl_line("port",scfg_decimal(buf,ssh_config_port(c)))
        || !scl_line("userknownhostsfile",ssh_config_known(c))
        || !scl_line("stricthostkeychecking",policy)
        || !scl_line("batchmode",scl_yes(ssh_config_batch(c)))
        || !scl_line("connecttimeout",scfg_decimal(buf,ssh_config_timeout(c)/1000))
        || !scl_line("serveraliveinterval",scfg_decimal(buf,ssh_config_interval(c)/1000))
        || !scl_line("serveralivecountmax",scfg_decimal(buf,ssh_config_count(c)))
        || !scl_show_policy(w,c,buf) {return 0;}
    let i=0;
    while ssh_config_identity(c,i) {
        if !scl_line("identityfile",ssh_config_identity(c,i)) {return 0;}
        i=i+1;
    }
    i=0;
    while ssh_config_certificate(c,i) {
        if !scl_line("certificatefile",ssh_config_certificate(c,i)) {return 0;}
        i=i+1;
    }
    let agent=load64(w+64);if !agent {agent=ssh_config_agent(c);}
    if agent && !scl_line("identityagent",agent) {return 0;}
    if ssh_config_jump(c) && !scl_line("proxyjump",ssh_config_jump(c)) {return 0;}
    if ssh_config_control(c) && !scl_line("controlpath",ssh_config_control(c)) {return 0;}
    return 1;
}
fn scl_trust_login(w,c,s,jump) {
    if !s {demo_error(0,"SSH connection or key exchange failed");return 0;}
    let timeout=ssh_config_timeout(c);
    if load64(w+136) {
        let fp=w+256;
        if ssh_host_fingerprint(s,fp,64)!=50 {demo_error(s,"Missing signed host key");return 0;}
        if jump {demo_text(2,"Jump host ");}else {demo_text(2,"Host ");}
        demo_text(2,ssh_config_host(c));demo_text(2," ");
        if st_host_id(s)==1 {demo_text(2,"ED25519");}else {demo_text(2,ssh_host_algorithm(s));}
        demo_text(2," ");demo_text(2,fp);
        demo_text(2,"\nKey exchange ");demo_text(2,ssh_kex(s));
        demo_text(2,"\nCiphers tx ");demo_text(2,ssh_cipher_tx(s));
        demo_text(2," rx ");demo_text(2,ssh_cipher_rx(s));demo_text(2,"\n");
    }
    if !ssh_verify_host_interactive(s,ssh_config_known(c),ssh_config_ask(c),timeout) {
        demo_error(s,"Untrusted host");return 0;
    }
    let agent=ssh_config_agent(c);
    let ok=0;
    if jump && agent && !scl_equal(agent,"none") {
        let socket=scl_agent_path(w,c);
        ok=socket && ssh_auth_config_agent(s,c,socket);
    }else {ok=scl_login(w,s,c,jump);}
    if !ok {
        demo_error(s,"Login failed");return 0;
    }
    if load64(w+136) {
        demo_text(2,"Compression tx ");demo_text(2,scl_yes(ssh_compression(s,1)));
        demo_text(2," rx ");demo_text(2,scl_yes(ssh_compression(s,0)));demo_text(2,"\n");
    }
    if !ssh_set_keepalive(s,ssh_config_interval(c),ssh_config_count(c)) {
        demo_error(s,"Invalid keepalive configuration");return 0;
    }
    return 1;
}
fn scl_status(status) {
    if status<0 || status>255 {return 255;}
    return status;
}
fn scl_files(w,f,action) {
    if !f {return -1;}
    let a=load64(w+160);let b=load64(w+168);let depth=load64(w+88);
    let recursive=load64(w+96);let resume=load64(w+104);let ok=0;
    if action==2 {ok=ssh_sftp_download(f,a,b,recursive,resume,depth);}
    else {ok=ssh_sftp_upload(f,a,b,recursive,resume,depth);}
    if !ssh_sftp_close(f) || !ok {return -1;}
    return 0;
}
fn scl_tunnel_rules(w,t,shared) {
    let i=0;
    while i<load64(w+112) {
        let rule=scl_rule(w,i);let kind=load64(rule);let host=rule+32;
        if kind==3 {host=0;}
        let port=0;
        if shared {port=ssh_control_tunnels_add(t,kind,load64(rule+8),host,load64(rule+16));}
        else {port=ssh_tunnels_add(t,kind,load64(rule+8),host,load64(rule+16));}
        if !port {return 0;}
        if !load64(rule+8) || load64(w+136) {
            let label="Local";if kind==2 {label="Remote";}else if kind==3 {label="SOCKS5";}
            demo_text(2,label);demo_text(2," listening on 127.0.0.1:");
            demo_text(2,scfg_decimal(w+208,port));demo_text(2,"\n");
        }
        i=i+1;
    }
    return 1;
}
fn scl_pty(mode,command,tty) {
    return mode==2 || (!mode && !command && tty);
}
fn scl_term(w) {
    if !scl_pty(load64(w+48),load64(w+152),sht_ioctl(0,0x5401,w+208)==0) {return 0;}
    let term=scl_env(load64(w+32),"TERM=");
    if !term {return "xterm-256color";}
    return term;
}
// A zero session selects a local master. No error branch can switch a
// submitted action to a different transport or repeat it after a timeout.
fn scl_action(w,c,s,action) {
    let path=ssh_config_control(c);let host=ssh_config_host(c);
    let port=ssh_config_port(c);let user=ssh_config_user(c);
    if action==5 {
        if ssh_control_check(path,host,port,user) {demo_text(2,"Master running\n");return 0;}
        return -1;
    }
    if action==6 {if ssh_control_stop(path,host,port,user) {return 0;}return -1;}
    if action==2 || action==3 {
        if s {return scl_files(w,ssh_sftp_open(s),action);}
        return scl_files(w,ssh_control_sftp_open(path,host,port,user),action);
    }
    let command=load64(w+152);let term=0;
    if !action {term=scl_term(w);}
    if !load64(w+112) {
        if action {return -1;}
        if s {return ssh_terminal(s,command,term,0);}
        return ssh_control_terminal(path,host,port,user,command,term);
    }
    let t=0;let code= -1;
    if s {t=ssh_tunnels_new(s);}else {t=ssh_control_tunnels_new(path,host,port,user);}
    if !t {return -1;}
    if scl_tunnel_rules(w,t,!s) {
        if action==1 {
            if s {if ssh_tunnels_run(t) {code=0;}}
            else if ssh_control_tunnels_run(t) {code=0;}
        }else if s {code=ssh_terminal(s,command,term,t);}
        else {code=ssh_control_tunnels_terminal(t,command,term);}
    }
    if s {if !ssh_tunnels_free(t) {return -1;}}
    else if !ssh_control_tunnels_free(t) {return -1;}
    return code;
}
fn scl_route_login(w,r) {
    let i=0;let count=ssh_route_count(r);let s=ssh_route_open(r);
    while i<count {
        if !scl_trust_login(w,ssh_route_config(r,i),s,1) {return 0;}
        s=ssh_route_next(r);i=i+1;
    }
    if !scl_trust_login(w,ssh_route_config(r,count),s,0) {return 0;}
    return s;
}
fn scl_owner(w,c,action,notify) {
    let r=load64(w+192);let s=scl_route_login(w,r);
    let code=255;
    if s {
        if action==4 || notify>=0 {
            let ms=ssh_config_persist(c);
            if ms<0 {ms=0;}else if !ms && action!=4 {ms= -1;}
            if ssh_control_serve(s,ssh_config_control(c),ssh_config_user(c),ms,notify) {code=0;}
            else {code=demo_error(s,"SSH master failed");}
        }else {
            code=scl_action(w,c,s,action);
            if code<0 {code=demo_error(s,"SSH operation failed");}
        }
    }
    store64(w+192,0);
    if !ssh_route_free(r) {return 255;}
    return scl_status(code);
}
// 0 reject, 1 use an existing master, 2 start a foreground master,
// 3 start a detached master. Never create a master for a control query
// or try a fresh login when the configured socket is already occupied.
fn scl_control_plan(action,mode,persist,absent) {
    if action==5 || action==6 {return 1;}
    if !mode {return 1;}
    if absent!=1 {
        if mode==2 && action!=4 {return 1;}
        return 0;
    }
    if action==4 && !persist {return 2;}
    return 3;
}
fn scl_run(w) {
    let c=load64(w);let action=load64(w+40);
    if load64(w+144) {if scl_show(w,c) {return 0;}return 255;}
    let path=ssh_config_control(c);
    if !path {return scl_owner(w,c,action,-1);}
    let mode=scl_master(w,c);
    let absent=0;
    if mode && action<5 {absent=ssh_control_absent(path);}
    let plan=scl_control_plan(action,mode,ssh_config_persist(c),absent);
    if !plan {return demo_error(0,"SSH master path unavailable");}
    if plan!=1 {
        if !scl_prepare_route(w,c) {return 2;}
        if plan==2 {return scl_owner(w,c,action,-1);}
        let notify=ssh_control_fork();
        if notify<0 {return demo_error(0,"SSH master startup failed");}
        if notify>0 {return scl_owner(w,c,action,notify);}
        if action==4 {return 0;}
    }
    let code=scl_action(w,c,0,action);
    if code<0 {return demo_error(0,"SSH control request failed");}
    return scl_status(code);
}
fn scl_main(argc,argv) {
    if argc==2 {
        let key=load64(argv+8);
        if scl_equal(key,"--help") || scl_equal(key,"-h") {return scl_help(1);}
        if scl_equal(key,"-V") || scl_equal(key,"--version") {
            if demo_text(1,"flexssh SSH-2.0\n") {return 0;}
            return 255;
        }
    }
    if argc<2 {return scl_help(2);}
    let w=cr_alloc(scl_size());if !w {return 255;}
    let code=2;
    if !scl_local(w,argv+(argc+1)*8) {demo_error(0,"Invalid local SSH account");}
    else if !scl_options(w,argc,argv) {
        demo_error(0,"Invalid SSH arguments or configuration");scl_help(2);
    }else {code=scl_run(w);}
    scl_free(w);return code;
}
