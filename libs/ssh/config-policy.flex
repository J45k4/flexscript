// Configuration values with shared first-value semantics. Paths are
// expanded only after all applicable directives have been read.
import "config-options.flex";
import "algorithms.flex";

fn scfg_jump_user(p,n) {
    if !scfg_user(p,n) || load8(p)==45 {return 0;}
    let i=0;
    while i<n {
        let b=load8(p+i);
        if (!shost_host_char(b) || b==37) && b!=43 {return 0;}
        i=i+1;
    }
    return 1;
}
// Parse a single gateway as data. The ProxyCommand translation has no
// inline port, since a bare ssh destination does not accept host:port.
fn scfg_hop(c,p,n,install,port) {
    if n<1 || n>517 || scfg_is(p,n,"none") {return 0;}
    let i=0;
    while i<n && load8(p+i)!=64 {i=i+1;}
    if i<n {
        if !scfg_jump_user(p,i) {return 0;}
        i=i+1;
    }else {i=0;}
    if i==n {return 0;}
    let host=p+i;let len=0;
    if load8(host)==91 {
        i=i+1;host=host+1;
        while i<n && load8(p+i)!=93 {i=i+1;}
        len=p+i-host;
        if i==n || !snd_ipv6(host,len,c+112) {return 0;}
        i=i+1;
    }else {
        while i<n && load8(p+i)!=58 {i=i+1;}
        len=p+i-host;
        if !scfg_name(host,len,c+112) {return 0;}
    }
    if i<n && (!port || load8(p+i)!=58 || n-i>6 || scfg_uint(p+i+1,n-i-1,65535)<1) {return 0;}
    if install {scfg_save(c+1952,host,len);}
    return 1;
}
// Reject empty elements and a trailing comma before looking inside any
// hop. The next offset advances by size+1, up to n+1 on the final hop.
requires n>=1 && n<=4095 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>=0 && result<=517 && result<=n;
ensures !result || result==n || (result+1<n && load8(p+result)==44);
ensures load8(p)!=44 || !result;
fn scfg_hop_size(p,n) {
    if load8(p)==44 {return 0;}
    let i=1;
    invariant i>=1 && i<=n && i<=518;
    decreases n-i;
    while i<n && i<=517 && load8(p+i)!=44 {i=i+1;}
    if i>517 || i==n-1 {return 0;}
    return i;
}
fn scfg_jump(c,p,n,install) {
    if n<1 || n>4095 {return 0;}
    if !scfg_is(p,n,"none") {
        let i=0;let count=0;
        while i<n {
            let size=scfg_hop_size(p+i,n-i);
            if !size || count>=8 || !scfg_hop(c,p+i,size,install && i+size==n,1) {return 0;}
            count=count+1;i=i+size+1;
        }
    }
    if install {scfg_save(scfg_jumps(c),p,n);}
    return 1;
}
// Recognize only the literal native equivalent. No shell parser, argv
// construction, executable lookup, variable substitution or child process.
fn scfg_proxy_target(p,n) {
    // Overlapping 32-bit loads cover the two complete literal tokens.
    if n==5 {return cr_load32le(p)==cr_load32le("%h:%") && load8(p+4)==112;}
    return n==7 && cr_load32le(p)==cr_load32le("[%h]") && cr_load32le(p+3)==cr_load32le("]:%p");
}
fn scfg_proxy(c,p,end,active) {
    let install=active && !load8(scfg_jumps(c));
    let q=shost_field_end(p,end);
    let next=shost_skip(q,end);
    if scfg_is(p,q-p,"none") {
        return (next==end || load8(next)==35) && scfg_jump(c,p,q-p,install);
    }
    if !sw_eq(p,q-p,"ssh") {return 0;}
    p=next;q=shost_field_end(p,end);
    if !sw_eq(p,q-p,"-W") {return 0;}
    p=shost_skip(q,end);q=shost_field_end(p,end);
    if !scfg_proxy_target(p,q-p) {return 0;}
    p=shost_skip(q,end);q=shost_field_end(p,end);
    next=shost_skip(q,end);
    if (next!=end && load8(next)!=35) || !scfg_hop(c,p,q-p,install,0) {return 0;}
    return !install || scfg_save(scfg_jumps(c),p,q-p);
}

// Share the transport's exact wire-name allowlist and duplicate check.
// Validate an inactive or superseded list without changing the saved one.
fn scfg_algorithms(c,p,group,active) {
    let slot=c+159744;let cap=128;
    if group==2 {slot=c+159872;cap=512;}
    if !active || load8(slot) {slot=c+162816;}
    return kx_policy(slot,cap,p,group);
}

fn scfg_master(p,n) {
    if scfg_is(p,n,"auto") {return 2;}
    return scfg_flag(p,n,0);
}
fn scfg_persist(p,n) {
    let x=scfg_flag(p,n,0);
    if x>=0 {return x;}
    let ms=scfg_time(p,n,1);
    if !ms {return 1;} // As in OpenSSH, a zero duration means unlimited.
    return ms;
}
fn scfg_tty(p,n) {
    if scfg_is(p,n,"auto") {return 0;}
    if scfg_is(p,n,"force") {return 3;}
    let x=scfg_flag(p,n,0);
    if x<0 {return -1;}
    return x+1;
}
// Off switches for features the client never enables. A request to turn
// one on is an error, even if an earlier setting would take precedence.
fn scfg_disabled(key,k) {
    return scfg_is(key,k,"forwardagent") || scfg_is(key,k,"forwardx11")
        || scfg_is(key,k,"forwardx11trusted") || scfg_is(key,k,"permitlocalcommand")
        || scfg_is(key,k,"addkeystoagent") || scfg_is(key,k,"canonicalizehostname")
        || scfg_is(key,k,"checkhostip") || scfg_is(key,k,"hostbasedauthentication")
        || scfg_is(key,k,"gssapiauthentication") || scfg_is(key,k,"proxyusefdpass")
        || scfg_is(key,k,"updatehostkeys") || scfg_is(key,k,"verifyhostkeydns");
}
fn scfg_apply(c,key,k,p,n,active) {
    if k<1 || k>64 || n<1 || n>4095 || !scfg_clean(p,n) {return 0;}
    if scfg_is(key,k,"hostname") {
        if scfg_bracketed(p,n,c+112) {p=p+1;n=n-2;}
        return n<=254 && scfg_template(p,n,1) && scfg_first(c+1152,p,n,active);
    }
    if scfg_is(key,k,"user") {return scfg_user(p,n) && scfg_first(c+896,p,n,active);}
    if scfg_is(key,k,"port") {return scfg_positive(c+8,p,n,65535,active);}
    if scfg_is(key,k,"stricthostkeychecking") {return scfg_scalar(c+16,scfg_flag(p,n,1),active);}
    if scfg_is(key,k,"batchmode") {return scfg_scalar(c+24,scfg_flag(p,n,0),active);}
    if scfg_is(key,k,"connecttimeout") {return scfg_scalar(c+32,scfg_time(p,n,0),active);}
    if scfg_is(key,k,"serveraliveinterval") {return scfg_scalar(c+40,scfg_time(p,n,1),active);}
    if scfg_is(key,k,"serveralivecountmax") {return scfg_positive(c+48,p,n,1000,active);}
    if scfg_is(key,k,"proxyjump") {return scfg_jump(c,p,n,active && !load8(scfg_jumps(c)));}
    if scfg_is(key,k,"proxycommand") {return scfg_proxy(c,p,p+n,active);}
    if scfg_is(key,k,"controlmaster") {return scfg_scalar(c+1416,scfg_master(p,n),active);}
    if scfg_is(key,k,"controlpersist") {return scfg_scalar(c+1424,scfg_persist(p,n),active);}
    if scfg_is(key,k,"compression") {return scfg_scalar(c+1432,scfg_flag(p,n,0),active);}
    if scfg_is(key,k,"identitiesonly") {return scfg_scalar(c+1440,scfg_flag(p,n,0),active);}
    if scfg_is(key,k,"requesttty") {return scfg_scalar(c+1448,scfg_tty(p,n),active);}
    if scfg_is(key,k,"kexalgorithms") {return scfg_algorithms(c,p,1,active);}
    if scfg_is(key,k,"hostkeyalgorithms") {return scfg_algorithms(c,p,2,active);}
    if scfg_disabled(key,k) {return scfg_flag(p,n,0)==0;}
    if scfg_is(key,k,"addressfamily") {return scfg_is(p,n,"any");}
    if !scfg_template(p,n,0) {return 0;}
    if scfg_is(key,k,"identityfile") {return !active || scfg_add_path(scfg_id(c,0),c+56,p,n);}
    if scfg_is(key,k,"certificatefile") {return !active || scfg_add_path(scfg_cert(c,0),c+1408,p,n);}
    if scfg_is(key,k,"identityagent") {
        if scfg_is(p,n,"none") {return scfg_first(scfg_agent(c),"none",4,active);}
        return scfg_first(scfg_agent(c),p,n,active);
    }
    if scfg_is(key,k,"userknownhostsfile") {
        return !scfg_is(p,n,"none") && scfg_first(scfg_known(c),p,n,active);
    }
    if scfg_is(key,k,"controlpath") {return scfg_first(scfg_control(c),p,n,active);}
    return 0;
}
