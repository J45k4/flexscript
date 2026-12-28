// flexssh argument parsing. Only options before the destination are local.
// Everything following a command destination is sent as remote command text.
import "config.flex";
import "wire.flex";
import "net.flex";

// 0 destination config, 8 -F, 16 home, 24 local user, 32 envp,
// 40 action (0 exec/shell, 1 forward only, 2 get, 3 put, 4 master,
// 5 check, 6 stop, 7 shared exec), 48 PTY (0 auto, 1 no, 2 yes),
// 56 auth, 64 agent socket, 72 HID path, 80 ask PIN, 88 pipeline depth,
// 96 recursive, 104 resume, 112 listener count, 120 -M, 128 -O, 136 -v,
// 144 -G, 152 command, 160/168 file args, 176 -N, 184 --auth supplied,
// 192 jump config, 208 numeric scratch.
// 256 destination scratch, 800 jump scratch, 1344 sixteen forwarding
// specs, 5952 command, 38736 user and home fallback from /etc/passwd.
fn scl_size() {return 43088;}
fn scl_rule(w,i) {return w+1344+i*288;}
fn scl_free(w) {
    if w>0 {ssh_config_free(load64(w));ssh_config_free(load64(w+192));}
    return cr_free(w,scl_size());
}
fn scl_equal(p,word) {return sw_eq(p,sw_len(p),word);}
fn scl_env(env,key) {
    let n=sw_len(key);
    while env && load64(env) {
        let p=load64(env);
        if sw_len(p)>n && crypto_equal(p,key,n) {return p+n;}
        env=env+8;
    }
    return 0;
}
fn scl_until(p,n,b) {
    let i=0;
    while i<n && load8(p+i)!=b {i=i+1;}
    return i;
}
// passwd fields name:password:uid:gid:gecos:home:shell. Keep the two
// values only. This fallback does not run an NSS module or command.
fn scl_account(w,p,n,uid) {
    let end=p+n;
    let name=scl_until(p,n,58);
    if name>=n || !scfg_user(p,name) {return 0;}
    let q=p+name+1;
    q=q+scl_until(q,end-q,58);
    if q==end {return 0;}
    q=q+1;
    let size=scl_until(q,end-q,58);
    if size<1 || size>10 || scfg_uint(q,size,2147483647)!=uid {return 0;}
    q=q+size;
    let i=0;
    while i<2 {
        if q>=end {return 0;}
        q=q+1;q=q+scl_until(q,end-q,58);i=i+1;
    }
    if q>=end {return 0;}
    q=q+1;
    let home=scl_until(q,end-q,58);
    if !home || home>4095 || q+home>=end || load8(q)!=47 {return 0;}
    if !load64(w+24) {
        scfg_save(w+38736,p,name);store64(w+24,w+38736);
    }
    if !load64(w+16) {
        scfg_save(w+38992,q,home);store64(w+16,w+38992);
    }
    return 1;
}
// Prevent a secret file, agent or transport socket from occupying a
// closed standard descriptor. Apply to both command-line syntaxes.
fn scl_prepare() {
    let uid=syscall(102,0,0,0,0,0,0);let gid=syscall(104,0,0,0,0,0,0);
    if uid<0 || gid<0 || uid!=syscall(107,0,0,0,0,0,0) || gid!=syscall(108,0,0,0,0,0,0) {return 0;}
    let fd=0;
    while fd<3 {
        if syscall(72,fd,1,0,0,0,0)<0 {return 0;}
        fd=fd+1;
    }
    return !syscall(157,4,0,0,0,0,0); // PR_SET_DUMPABLE, 0
}
fn scl_local(w,env) {
    store64(w+32,env);
    store64(w+16,scl_env(env,"HOME="));
    store64(w+24,scl_env(env,"USER="));
    if load64(w+16) && load64(w+24) {return 1;}
    let uid=syscall(102,0,0,0,0,0,0);
    if uid<0 {return 0;}
    let p=cr_alloc(65537);if !p {return 0;}
    let n=sn_file("/etc/passwd",p,sn_deadline(sn_now(),3000),w+208);
    let at=0;let ok=0;
    while at<n && !ok {
        let len=scl_until(p+at,n-at,10);
        ok=scl_account(w,p+at,len,uid);
        at=at+len+1;
    }
    cr_free(p,65537);
    return ok;
}

// Parse the two destinations independently. Jump settings always come
// from that alias, never from the destination's -p, -i or host key.
fn scl_resolve(c,spec,file,jump,buf) {
    let n=scfg_len(spec,518);if n<1 {return 0;}
    scfg_save(buf,spec,n);
    let at=scl_until(buf,n,64);
    if at<n {
        if !at || at>255 {return 0;}
        store8(buf+at,0);
        if !ssh_config_set(c,"User",buf) {return 0;}
        buf=buf+at+1;n=n-at-1;
    }
    if !n {return 0;}
    if jump {
        let stop=scl_until(buf,n,58);
        if load8(buf)==91 {
            stop=scl_until(buf,n,93);
            if stop==n {return 0;}
            stop=stop+1;
        }
        if stop<n {
            if load8(buf+stop)!=58 || !ssh_config_set(c,"Port",buf+stop+1) {return 0;}
            store8(buf+stop,0);
        }
    }
    return ssh_config_resolve(c,buf,file);
}
fn scl_listener(p,n) {
    let port=scfg_uint(p,n,65535);
    if port<0 {return -1;}
    return port;
}
// [127.0.0.1:]port[:target:port]. Accept a bracketed IPv6 target.
// Wildcard and non-loopback binds fail locally.
fn scl_forward(w,kind,p) {
    let count=load64(w+112);let n=scfg_len(p,544);
    if n<1 || count>=16 {return 0;}
    let row=scl_rule(w,count);
    let len=scl_until(p,n,58);
    if len<n && (sw_eq(p,len,"localhost") || sw_eq(p,len,"127.0.0.1")) {
        p=p+len+1;n=n-len-1;
        len=scl_until(p,n,58);
    }
    let port=scl_listener(p,len);if port<0 {return 0;}
    store64(row,kind);store64(row+8,port);
    if kind==3 {
        if len!=n {return 0;}
    }else {
        if len>=n {return 0;}
        p=p+len+1;n=n-len-1;
        let size=scl_until(p,n,58);let host=p;let hn=size;
        if n>0 && load8(p)==91 {
            let close=scl_until(p,n,93);
            if close>=n || !snd_ipv6(p+1,close-1,w+208) {return 0;}
            host=p+1;hn=close-1;size=close+1;
        }else if !scfg_name(p,size,w+208) {return 0;}
        if size>=n || load8(p+size)!=58 || hn<1 || hn>255 {return 0;}
        let target=scfg_uint(p+size+1,n-size-1,65535);
        if target<1 {return 0;}
        store64(row+16,target);scfg_save(row+32,host,hn);
    }
    store64(w+112,count+1);return 1;
}
fn scl_auth_mode(p) {
    if scl_equal(p,"key") {return 0;}
    if scl_equal(p,"key-mfa") {return 1;}
    if scl_equal(p,"password") {return 2;}
    if scl_equal(p,"password-mfa") {return 3;}
    if scl_equal(p,"keyboard-interactive") {return 4;}
    if scl_equal(p,"sk") {return 5;}
    if scl_equal(p,"sk-mfa") {return 6;}
    if scl_equal(p,"agent") {return 7;}
    return -1;
}
fn scl_long(w,key,value) {
    if scl_equal(key,"--get") || scl_equal(key,"--put") {
        if load64(w+40) {return 0;}
        store64(w+40,2+scl_equal(key,"--put"));return 1;
    }
    if scl_equal(key,"--resume") {store64(w+104,1);return 1;}
    if scl_equal(key,"--recursive") {store64(w+96,1);return 1;}
    if scl_equal(key,"--pin") {store64(w+80,1);return 1;}
    if !value || !load8(value) {return 0;}
    if scl_equal(key,"--pipeline") {
        let n=scfg_len(value,4);
        if n<=0 {return 0;}
        let depth=scfg_uint(value,n,16);
        if depth<1 {return 0;}
        store64(w+88,depth);return 2;
    }
    if scl_equal(key,"--auth") {
        let mode=scl_auth_mode(value);
        if mode<0 || load64(w+184) {return 0;}
        store64(w+56,mode);store64(w+184,1);return 2;
    }
    if scl_equal(key,"--agent") {store64(w+64,value);return 2;}
    if scl_equal(key,"--device") {store64(w+72,value);return 2;}
    return 0;
}
fn scl_value(w,b,value) {
    let c=load64(w);
    if b==112 {return ssh_config_set(c,"Port",value);}
    if b==108 {return ssh_config_set(c,"User",value);}
    if b==105 {return ssh_config_set(c,"IdentityFile",value);}
    if b==111 {return ssh_config_option(c,value);}
    if b==70 {
        if load64(w+8) {return 0;}
        store64(w+8,value);return 1;
    }
    if b==74 {return ssh_config_set(c,"ProxyJump",value);}
    if b==83 {return ssh_config_set(c,"ControlPath",value);}
    if b==76 {return scl_forward(w,1,value);}
    if b==82 {return scl_forward(w,2,value);}
    if b==68 {return scl_forward(w,3,value);}
    if b==79 {
        if load64(w+128) {return 0;}
        if scl_equal(value,"check") {store64(w+128,5);return 1;}
        if scl_equal(value,"exit") || scl_equal(value,"stop") {store64(w+128,6);return 1;}
    }
    return 0;
}
// Return the number of argv words consumed. Single-letter switches can
// be grouped and an option value may occupy the suffix of the same word.
fn scl_short(w,p,next) {
    if !load8(p) {return 0;}
    while load8(p) {
        let b=load8(p);p=p+1;
        if b==84 {store64(w+48,1);}
        else if b==116 {store64(w+48,2);}
        else if b==114 {store64(w+96,1);}
        else if b==78 {store64(w+176,1);}
        else if b==77 {store64(w+120,1);}
        else if b==118 {store64(w+136,1);}
        else if b==71 {store64(w+144,1);}
        else {
            if load8(p) {return scl_value(w,b,p);}
            if !next || !load8(next) || !scl_value(w,b,next) {return 0;}
            return 2;
        }
    }
    return 1;
}
fn scl_join_size(used,n,more) {
    if used<0 || used>32768 || n<0 || n>32768 || (more!=0 && more!=1) {return -1;}
    let total=used+n+more;
    if total>32768 {return -1;}
    return total;
}
fn scl_command(w,args,count) {
    let dst=w+5952;let at=0;let i=0;
    while i<count {
        let p=load64(args+8*i);let n=scfg_len(p,32769);
        let end=scl_join_size(at,n,i!=0);if end<0 {return 0;}
        if i {store8(dst+at,32);at=at+1;}
        cr_copy(dst+at,p,n);at=end;i=i+1;
    }
    if !at {return 0;}
    store8(dst+at,0);store64(w+152,dst);return 1;
}
fn scl_actions(w,args,count) {
    let c=load64(w);let action=load64(w+40);
    let ctl=ssh_config_control(c);let master=load64(w+120);let op=load64(w+128);
    let n=load64(w+176);let forwards=load64(w+112);let tty=load64(w+48)==2;
    if load64(w+144) {return count==0;}
    if action {
        if count!=2 || n || master || op || ctl || forwards || tty || !load8(load64(args))
            || !load8(load64(args+8)) {return 0;}
        store64(w+160,load64(args));store64(w+168,load64(args+8));
        if !load64(w+88) {store64(w+88,8);}
        return 1;
    }
    if load64(w+88) || load64(w+96) || load64(w+104) {return 0;}
    if master {
        if !ctl || op || count || forwards || tty {return 0;}
        action=4;
    }else if op {
        if !ctl || count || n || forwards || tty {return 0;}
        action=op;
    }else if n {
        if count || !forwards || ctl || tty {return 0;}
        action=1;
    }else {
        if count && !scl_command(w,args,count) {return 0;}
        if ctl {
            if !count || forwards || tty {return 0;}
            action=7;
        }
    }
    store64(w+40,action);return 1;
}
fn scl_options(w,argc,argv) {
    let c=ssh_config_new(load64(w+16),load64(w+24));if !c {return 0;}
    store64(w,c);
    let i=1;let parsing=1;
    while parsing && i<argc && load8(load64(argv+i*8))==45 {
        let key=load64(argv+i*8);let next=0;
        if i+1<argc {next=load64(argv+i*8+8);}
        let used=0;
        if scl_equal(key,"--") {parsing=0;used=1;}
        else if load8(key+1)==45 {used=scl_long(w,key,next);}
        else {used=scl_short(w,key+1,next);}
        if !used {return 0;}
        i=i+used;
    }
    if i>=argc || !scl_resolve(c,load64(argv+8*i),load64(w+8),0,w+256) {return 0;}
    i=i+1;
    if load64(w+64) && !load64(w+184) {store64(w+56,7);}
    let mode=load64(w+56);
    if (load64(w+64) && mode!=7) || ((load64(w+72) || load64(w+80)) && mode!=5 && mode!=6) {return 0;}
    if !scl_actions(w,argv+i*8,argc-i) {return 0;}
    if load64(w+144) || load64(w+40)>=5 {return 1;}
    if mode==7 && !load64(w+64) {
        let socket=scl_env(load64(w+32),"SSH_AUTH_SOCK=");
        if !socket || !load8(socket) {return 0;}
        store64(w+64,socket);
    }
    let jump=ssh_config_jump(c);
    if jump {
        let other=ssh_config_new(load64(w+16),load64(w+24));if !other {return 0;}
        store64(w+192,other);
        if ssh_config_batch(c) && !ssh_config_set(other,"BatchMode","yes") {return 0;}
        // Reject recursive ProxyJump and a request to silently bypass an
        // existing control endpoint on the first hop.
        if !scl_resolve(other,jump,load64(w+8),1,w+800)
            || ssh_config_jump(other) || ssh_config_control(other) {return 0;}
    }
    return 1;
}
