// One complete FS1 frame per Unix sequenced packet. Keep this layer
// independent of the SSH channel API so SFTP can use either byte stream.
import "wire.flex";

// 1 exec, 2 check, 3 stop, 4 stdin, 5 EOF, 6 stdout, 7 stderr, 8 status.
// 9 shell, 10 PTY shell or exec, 11 SFTP, 12 resize, 13 tunnel group,
// 14 add a listener, 15 release a group. Acknowledgements add 128.
fn sctl_max() {return 8+16+255+255+32768+12+255;}
fn sctl_empty_request(kind) {
    return kind==2 || kind==3 || kind==9 || kind==11 || kind==13;
}
fn sctl_body(kind,n) {
    if kind==1 {return n>=19 && n<=33294;}
    if sctl_empty_request(kind) {return n>=18 && n<=526;}
    if kind==4 || kind==6 || kind==7 {return n>=1 && n<=32768;}
    if kind==8 || kind==142 {return n==4;}
    if kind==10 {return n>=31 && n<=sctl_max()-8;}
    if kind==12 {return n==8;}
    if kind==14 {return n>=16 && n<=271;}
    return !n && (kind==5 || kind==15 || kind==129 || kind==138
        || kind==143 || sctl_empty_request(kind-128));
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
