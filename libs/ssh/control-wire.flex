// FS1 admission requests. No local paths, forwarded descriptors, borrowed
// stdin or transport keys on the wire. See control.md for the grammar.
import "control-record.flex";
import "control-socket.flex";

fn sctl_payload(kind,cn) {
    if kind==1 {return cn>=1 && cn<=32768;}
    if kind==10 {return cn>=0 && cn<=32768;}
    return sctl_empty_request(kind) && cn==0;
}
fn sctl_shape(kind,hn,port,un,cn) {
    return hn>=1 && hn<=255 && un>=1 && un<=255 && port>=1 && port<=65535
        && sctl_payload(kind,cn);
}
fn sctl_pty(kind,tn,cols,rows) {
    if kind==10 {return tn>=1 && tn<=255 && sc_size_ok(cols,rows);}
    return !tn && !cols && !rows;
}
// w contains a cursor, the maximum frame and one private terminator byte.
fn sctl_build(w,kind,host,port,user,command,term,size) {
    let hn=sw_len(host);let un=sw_len(user);let cn=sw_len(command);
    let tn=0;if term {tn=sw_len(term);}
    if !sctl_shape(kind,hn,port,un,cn) || !sctl_pty(kind,tn,size>>16,size&65535) {return 0;}
    // Use the same bracket rule as ssh_client_fd. No case folding, DNS
    // resolution, address equivalence or implicit default usernames.
    if hn>=4 && load8(host)==91 && load8(host+hn-1)==93 {
        if !snd_ipv6(host+1,hn-2,w) {return 0;}
        host=host+1;hn=hn-2;
    }
    let c=sw_begin(w,w+40,sctl_max()-8);
    if !sw_word(c,port) || !sw_string(c,host,hn) || !sw_string(c,user,un) {return 0;}
    if kind==10 && (!sw_word(c,size>>16) || !sw_word(c,size&65535) || !sw_string(c,term,tn)) {return 0;}
    if !sw_string(c,command,cn) {return 0;}
    return sctl_header(w+32,kind,sw_size(c));
}
fn sctl_request(w,kind,host,port,user,command) {
    return sctl_build(w,kind,host,port,user,command,0,0);
}
fn sctl_authorize(kind,port,expected,host_ok,user_ok,cn,left) {
    if port!=expected || port<1 || port>65535 || !host_ok || !user_ok || left!=0 {return 0;}
    if sctl_payload(kind,cn) {return kind;}
    return 0;
}
// Validate the entire destination, terminal metadata and command before
// publishing any pointers. The terminal NUL may reuse the already consumed
// command length. Empty PTY commands request a shell, never an empty exec.
fn sctl_parse(w,n,host,port,user) {
    let p=w+32;let kind=sctl_frame(p,n);
    if !kind {return 0;}
    let c=sw_begin(w,p+8,n-8);
    let requested=sw_get32(c);
    let named=sw_match(c,host);let login=sw_match(c,user);
    let term=0;let tn=0;let cols=0;let rows=0;
    if kind==10 {
        cols=sw_get32(c);rows=sw_get32(c);term=sw_field(c);tn=sw_length(c);
        if !sc_no_nul(term,tn,255) {return 0;}
    }
    let command=sw_field(c);let size=sw_length(c);
    if !sctl_authorize(kind,requested,port,named,login,size,sw_left(c))
        || !sctl_pty(kind,tn,cols,rows) || !sc_no_nul(command,size,32768) {return 0;}
    if term {store8(term+tn,0);}
    if size {store8(p+n,0);}else {command=0;}
    store64(w,command);store64(w+8,term);store64(w+16,cols);store64(w+24,rows);
    return kind;
}

fn sctl_rule_ok(kind,port,target,hn) {
    if !stu_options(kind,port,target) {return 0;}
    if kind==3 {return hn==0;}
    return hn>=1 && hn<=255;
}
fn sctl_rule(w,kind,port,host,target) {
    let hn=0;if host {hn=sw_len(host);}
    if !sctl_rule_ok(kind,port,target,hn) || (hn && !sfr_host(host)) {return 0;}
    let c=sw_begin(w,w+40,271);
    if !sw_word(c,kind) || !sw_word(c,port) || !sw_word(c,target) || !sw_string(c,host,hn) {return 0;}
    return sctl_header(w+32,14,sw_size(c));
}
// Called only on an already authenticated group connection.
fn sctl_add_rule(w,n,t) {
    let p=w+32;
    if sctl_frame(p,n)!=14 {return 0;}
    let c=sw_begin(w,p+8,n-8);
    let kind=sw_get32(c);let port=sw_get32(c);let target=sw_get32(c);
    let host=sw_field(c);let hn=sw_length(c);
    if sw_left(c)!=0 || !sctl_rule_ok(kind,port,target,hn) || !sc_no_nul(host,hn,255) {return 0;}
    store8(p+n,0);
    return ssh_tunnels_add(t,kind,port,host,target);
}
