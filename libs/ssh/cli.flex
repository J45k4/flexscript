// The command front end owns all descriptors and sessions it creates.
// Network connections and remote commands never run during -G or -O.
import "../ssh.flex";
import "cli-auth.flex";
import "examples/io.flex";

fn scl_help(fd) {
    if !demo_text(fd,"Usage: flexssh [options] [user@]host [command [argument ...]]\n")
        || !demo_text(fd,"       flexssh [options] --get|--put [-r] [--resume] [--pipeline 1..16] host source target\n")
        || !demo_text(fd,"  -F file|none   -o key=value   -l user   -p port   -i identity   -J [user@]jump[:port]\n")
        || !demo_text(fd,"  -G print config   -v show signed fingerprint and ciphers   -t request PTY   -T disable PTY\n")
        || !demo_text(fd,"  -L port:host:port   -R port:host:port   -D port   -N forward only (loopback listeners)\n")
        || !demo_text(fd,"  -M -S path -N start master   -S path host command   -S path -O check|exit host\n")
        || !demo_text(fd,"  --auth key|key-mfa|password|password-mfa|keyboard-interactive|agent|sk|sk-mfa\n")
        || !demo_text(fd,"  --agent socket   --device /dev/hidrawN   --pin   -- end options\n")
        || !demo_text(fd,"  Default identity ~/.ssh/id_ed25519. Unknown hosts require confirmation on /dev/tty.\n") {return 255;}
    if fd==1 {return 0;}
    return 2;
}
fn scl_line(name,value) {
    return demo_text(1,name) && demo_text(1," ") && demo_text(1,value) && demo_text(1,"\n");
}
fn scl_yes(value) {if value {return "yes";}return "no";}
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
        || !scl_line("serveralivecountmax",scfg_decimal(buf,ssh_config_count(c))) {return 0;}
    let i=0;
    while ssh_config_identity(c,i) {
        if !scl_line("identityfile",ssh_config_identity(c,i)) {return 0;}
        i=i+1;
    }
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
        demo_text(2,ssh_config_host(c));demo_text(2," ED25519 ");demo_text(2,fp);
        demo_text(2,"\nCiphers tx ");demo_text(2,ssh_cipher_tx(s));
        demo_text(2," rx ");demo_text(2,ssh_cipher_rx(s));demo_text(2,"\n");
    }
    if !ssh_verify_host_interactive(s,ssh_config_known(c),ssh_config_ask(c),timeout) {
        demo_error(s,"Untrusted host");return 0;
    }
    if !scl_login(w,s,c,jump) {
        demo_error(s,"Login failed");return 0;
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
fn scl_shared(w,c,action) {
    let path=ssh_config_control(c);let host=ssh_config_host(c);
    let port=ssh_config_port(c);let user=ssh_config_user(c);
    if action==5 {
        if ssh_control_check(path,host,port,user) {demo_text(2,"Master running\n");return 0;}
    }else if action==6 {
        if ssh_control_stop(path,host,port,user) {return 0;}
    }else {
        let code=ssh_control_exec(path,host,port,user,load64(w+152));
        if code>=0 {return scl_status(code);}
    }
    return demo_error(0,"SSH control request failed");
}
fn scl_files(w,s,action) {
    let f=ssh_sftp_open(s);if !f {return -1;}
    let a=load64(w+160);let b=load64(w+168);let depth=load64(w+88);
    let recursive=load64(w+96);let resume=load64(w+104);let ok=0;
    if action==2 {ok=ssh_sftp_download(f,a,b,recursive,resume,depth);}
    else {ok=ssh_sftp_upload(f,a,b,recursive,resume,depth);}
    if !ssh_sftp_close(f) || !ok {return -1;}
    return 0;
}
fn scl_tunnels(w,s) {
    let t=ssh_tunnels_new(s);if !t {return 0;}
    let i=0;
    while i<load64(w+112) {
        let rule=scl_rule(w,i);let kind=load64(rule);let host=rule+32;
        if kind==3 {host=0;}
        let port=ssh_tunnels_add(t,kind,load64(rule+8),host,load64(rule+16));
        if !port {ssh_tunnels_free(t);return 0;}
        if !load64(rule+8) || load64(w+136) {
            let label="Local";if kind==2 {label="Remote";}else if kind==3 {label="SOCKS5";}
            demo_text(2,label);demo_text(2," listening on 127.0.0.1:");
            demo_text(2,scfg_decimal(w+208,port));demo_text(2,"\n");
        }
        i=i+1;
    }
    return t;
}
fn scl_pty(mode,command,tty) {
    return mode==2 || (!mode && !command && tty);
}
fn scl_session(w,s,action) {
    let t=0;
    if load64(w+112) {
        t=scl_tunnels(w,s);if !t {return -1;}
    }
    let status= -1;
    if action==1 {
        if ssh_tunnels_run(t) {status=0;}
    }else {
        let command=load64(w+152);let term=0;
        if scl_pty(load64(w+48),command,sht_ioctl(0,0x5401,w+208)==0) {
            term=scl_env(load64(w+32),"TERM=");
            if !term {term="xterm-256color";}
        }
        status=ssh_terminal(s,command,term,t);
    }
    if t && !ssh_tunnels_free(t) {return -1;}
    return status;
}
fn scl_action(w,c,s,action) {
    if action==4 {
        if ssh_control_master(s,ssh_config_control(c),ssh_config_user(c)) {return 0;}
        return -1;
    }
    if action==2 || action==3 {return scl_files(w,s,action);}
    return scl_session(w,s,action);
}
fn scl_connect(c) {
    return ssh_connect(ssh_config_host(c),ssh_config_port(c),ssh_config_timeout(c));
}
fn scl_run(w) {
    let c=load64(w);let action=load64(w+40);
    if load64(w+144) {if scl_show(w,c) {return 0;}return 255;}
    if action>=5 {return scl_shared(w,c,action);}
    let proxy=load64(w+192);let j=0;let s=0;
    if proxy {
        let hop=scl_connect(proxy);
        if !scl_trust_login(w,proxy,hop,1) {ssh_close(hop);return 255;}
        // ssh_jump_open consumes hop, including on failure.
        j=ssh_jump_open(hop,ssh_config_host(c),ssh_config_port(c),ssh_config_timeout(c));
        s=ssh_jump_session(j);
    }else {s=scl_connect(c);}
    let code=255;
    if scl_trust_login(w,c,s,0) {
        code=scl_action(w,c,s,action);
        if code<0 {code=demo_error(s,"SSH operation failed");}
    }
    if j {if !ssh_jump_close(j) {return 255;}}
    else {ssh_close(s);}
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
