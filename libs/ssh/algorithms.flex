// Fixed implementations, configurable client preferences. Do not copy
// arbitrary peer names into the client's proposal or a diagnostic.
import "stream.flex";
import "hostkey.flex";

fn kx_algorithm(group,id) {
    if group==1 {
        if id==1 {return "curve25519-sha256";}
        if id==2 {return "mlkem768x25519-sha256";}
    }else if group==2 {return shk_name(id);}
    else if group==3 {
        if id==1 {return "none";}
        if id==2 {return "zlib@openssh.com";}
    }
    return 0;
}
fn kx_default_kex() {return "mlkem768x25519-sha256,curve25519-sha256";}
fn kx_default_host() {
    return "ssh-ed25519-cert-v01@openssh.com,ecdsa-sha2-nistp256-cert-v01@openssh.com,rsa-sha2-512-cert-v01@openssh.com,rsa-sha2-256-cert-v01@openssh.com,ssh-ed25519,ecdsa-sha2-nistp256,rsa-sha2-512,rsa-sha2-256";
}
fn kx_local_kex(s) {
    if load8(st_kex_list(s)) {return st_kex_list(s);}
    return kx_default_kex();
}
fn kx_local_host(s) {
    if st_server(s) {return "ssh-ed25519";}
    if load8(st_host_list(s)) {return st_host_list(s);}
    return kx_default_host();
}
fn ssh_kex(s) {
    if !ssh_epoch(s) {return 0;}
    return kx_algorithm(1,load64(s+296));
}
fn ssh_host_algorithm(s) {
    if !ssh_epoch(s) {return 0;}
    if st_server(s) {return "ssh-ed25519";}
    return shk_name(st_host_id(s));
}
fn kx_id(group,p,n) {
    let i=1;let name=kx_algorithm(group,i);
    while name {
        if sw_eq(p,n,name) {return i;}
        i=i+1;name=kx_algorithm(group,i);
    }
    return 0;
}
// One RFC 4251 algorithm name, up to 64 printable US-ASCII bytes.
// A comma terminates the current name and belongs to neither entry.
requires n>=0 && n<=262144 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result== -1 || (result>=1 && result<=64 && result<=n);
ensures result<0 || result==n || load8(p+result)==44;
fn kx_name_size(p,n) {
    let i=0;
    invariant i>=0 && i<=n && i<=64;
    decreases n-i;
    while i<n {
        let c=load8(p+i);
        if c==44 && i {return i;}
        if c==44 || c<33 || c>126 || i==64 {return -1;}
        i=i+1;
    }
    if !i {return -1;}
    return i;
}
// Copy a policy before the first exchange. Rekey cannot observe later
// edits to an environment variable or the caller's configuration.
fn kx_policy(dst,cap,list,group) {
    if !list {return 1;}
    let n=0;
    while n<cap && load8(list+n) {n=n+1;}
    if n<1 || n>=cap {return 0;}
    let at=0;let seen=0;
    while at<n {
        let size=kx_name_size(list+at,n-at);
        if size<1 {return 0;}
        let id=kx_id(group,list+at,size);
        if !id || (seen&(1<<id)) {return 0;}
        seen=seen|(1<<id);at=at+size+1;
    }
    if at!=n+1 {return 0;}
    cr_copy(dst,list,n+1);
    return 1;
}

// Positions are one-based byte offsets, with zero meaning no match.
// Validate the whole peer list, even if its first member matches.
fn kx_remote(p,n,name) {
    if n<1 || n>262144 || !cr_span(p,n) {return -1;}
    let at=0;let position=0;
    while at<n {
        let len=kx_name_size(p+at,n-at);
        if len<=0 {return -1;}
        if !position && sw_eq(p+at,len,name) {position=at+1;}
        at=at+len+1;
    }
    if at!=n+1 {return -1;}
    return position;
}
// For an incoming client offer the least offset wins. For an incoming
// server offer retain the first local match. The low bits describe the
// peer's optimistic guess (2 = first, 1 = later).
fn kx_better(server,best,next) {
    return next>0 && (!best || (server && next<best));
}
fn kx_selection(id,offset) {
    if id<1 || id>8 || offset<1 || offset>262144 {return 0;}
    return (id<<2)+1+(offset==1);
}
fn kx_select(group,list,p,n,server) {
    let end=sw_len(list);let at=0;let best=0;let selected=0;
    while at<end {
        let size=kx_name_size(list+at,end-at);
        if size<1 {return 0;}
        let id=kx_id(group,list+at,size);
        if !id {return 0;}
        let pos=kx_remote(p,n,kx_algorithm(group,id));
        if pos<0 {return 0;}
        if kx_better(server,best,pos) {best=pos;selected=id;}
        if best && (!server || best==1) {return kx_selection(selected,best);}
        at=at+size+1;
    }
    return kx_selection(selected,best);
}
