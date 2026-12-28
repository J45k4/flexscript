// One complete native control frame per Unix sequenced packet. No local
// shell, forwarded descriptors, borrowed stdin or transport keys on the wire.
import "control-socket.flex";

// "FS1", one-byte type, big-endian body length and exact body.
// 1 exec, 2 check, 3 stop. Replies use the same type with bit 7 set.
// 4 stdin, 5 EOF, 6 stdout, 7 stderr, 8 unsigned exit status.
fn sctl_max() {return 8+16+255+255+32768;}
fn sctl_body(kind,n) {
    if kind==1 {return n>=19 && n<=sctl_max()-8;}
    if kind==2 || kind==3 {return n>=18 && n<=526;}
    if kind==4 || kind==6 || kind==7 {return n>=1 && n<=32768;}
    if kind==8 {return n==4;}
    return !n && (kind==5 || kind==129 || kind==130 || kind==131);
}
fn sctl_header(p,kind,n) {
    if !sctl_body(kind,n) {return 0;}
    cr_store32be(p,0x46533100+kind);cr_store32be(p+4,n);
    return 8+n;
}
fn sctl_frame(p,n) {
    if n<8 || n>sctl_max() || cr_load32be(p+4)!=n-8 {return 0;}
    let kind=cr_load32be(p)-0x46533100;
    if !sctl_body(kind,n-8) {return 0;}
    return kind;
}
// MSG_TRUNC returns the original packet size so an overlong record cannot
// masquerade as a valid prefix. Each direction then checks sctl_frame.
// Zero means retry. Preserve ECONNRESET for the client's final drain.
fn sctl_recv(fd,p,cap) {
    let n=syscall(45,fd,p,cap,96,0,0);
    if n== -11 || n== -4 {return 0;}
    if n== -104 {return -104;}
    if n<=0 || n>cap {return -1;}
    return n;
}
fn sctl_send(fd,p,size) {
    let n=syscall(44,fd,p,size,0x4040,0,0);
    if n== -11 || n== -4 {return 0;}
    // A disconnected peer may still have queued its final status. Other
    // errors (for example EMSGSIZE) must fail without awaiting another read.
    if n== -32 || n== -104 || n== -107 {return -2;}
    if n!=size || n<=0 {return -1;}
    return 1;
}
fn sctl_shape(kind,hn,port,un,cn) {
    if hn<1 || hn>255 || un<1 || un>255 || port<1 || port>65535 {return 0;}
    if kind==1 {return cn>=1 && cn<=32768;}
    return (kind==2 || kind==3) && cn==0;
}
// w contains a cursor, the maximum frame and one private terminator byte.
fn sctl_request(w,kind,host,port,user,command) {
    let hn=sw_len(host);let un=sw_len(user);let cn=sw_len(command);
    if !sctl_shape(kind,hn,port,un,cn) {return 0;}
    // Use the same bracket rule as ssh_client_fd. No case folding, DNS
    // resolution, address equivalence or implicit default usernames.
    if hn>=4 && load8(host)==91 && load8(host+hn-1)==93 {
        if !snd_ipv6(host+1,hn-2,w) {return 0;}
        host=host+1;hn=hn-2;
    }
    let c=sw_begin(w,w+40,sctl_max()-8);
    if !sw_word(c,port) || !sw_string(c,host,hn) || !sw_string(c,user,un)
        || !sw_string(c,command,cn) {return 0;}
    return sctl_header(w+32,kind,sw_size(c));
}
fn sctl_authorize(kind,port,expected,host_ok,user_ok,cn,left) {
    if port!=expected || port<1 || port>65535 || !host_ok || !user_ok || left!=0 {return 0;}
    if kind==1 && cn>=1 && cn<=32768 {return kind;}
    if (kind==2 || kind==3) && !cn {return kind;}
    return 0;
}
// Match the entire, already authenticated destination for *every* operation.
// Only an accepted exec request can publish a command pointer in w[0].
fn sctl_parse(w,n,host,port,user) {
    let p=w+32;let kind=sctl_frame(p,n);
    if kind<1 || kind>3 {return 0;}
    let c=sw_begin(w,p+8,n-8);
    let requested=sw_get32(c);
    let named=sw_match(c,host);let login=sw_match(c,user);
    let command=sw_field(c);let size=sw_length(c);
    if !sctl_authorize(kind,requested,port,named,login,size,sw_left(c))
        || !sc_no_nul(command,size,32768) {return 0;}
    if kind==1 {store8(p+n,0);store64(w,command);}
    return kind;
}
