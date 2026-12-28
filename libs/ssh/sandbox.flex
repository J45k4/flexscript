// Private protocol shared by the trusted launcher and checked worker.
// One AF_UNIX SOCK_SEQPACKET record = one type byte and 0..32768 data
// bytes. No addresses, descriptor passing, memory handles or pathnames.
import "terminal.flex";

fn sb_hello()   {return 1;}  // worker is running under the checked policy
fn sb_target()  {return 2;}  // uint32 port, bare hostname
fn sb_proof()   {return 3;}  // server public key, first exchange hash, signature
fn sb_pin()     {return 4;}  // broker-approved server public key
fn sb_sign()    {return 5;}  // worker accepted that pin
fn sb_auth()    {return 6;}  // client public key, userauth signature, username
fn sb_login()   {return 7;}  // exact USERAUTH_SUCCESS received
fn sb_exec()    {return 8;}  // command
fn sb_shell()   {return 9;}  // uint32 packed dimensions, terminal name
fn sb_opened()  {return 10;} // channel request accepted
fn sb_input()   {return 11;}
fn sb_eof()     {return 12;}
fn sb_resize()  {return 13;} // uint32 packed dimensions
fn sb_stdout()  {return 14;}
fn sb_stderr()  {return 15;}
fn sb_exit()    {return 16;} // uint8 remote exit status

// n includes the tag. Validate the complete datagram, even on a truncated
// receive. The caller also checks which type is legal at this point.
fn sb_valid(tag,n) {
    if n<1 || n>32769 {return 0;}
    if tag==sb_hello() || tag==sb_sign() || tag==sb_login() || tag==sb_opened() || tag==sb_eof() {return n==1;}
    if tag==sb_target() || tag==sb_shell() {return n>=6 && n<=260;}
    if tag==sb_proof() {return n==129;}
    if tag==sb_pin() {return n==33;}
    if tag==sb_auth() {return n>=98 && n<=352;}
    if tag==sb_resize() {return n==5;}
    if tag==sb_exit() {return n==2;}
    return n>=2 && (tag==sb_exec() || tag==sb_input() || tag==sb_stdout() || tag==sb_stderr());
}
fn sb_type(p,n) {
    if n<1 || n>32769 || !sb_valid(load8(p),n) {return 0;}
    return load8(p);
}
fn sb_receive(fd,p) {
    // MSG_TRUNC returns the actual record size. An oversized record cannot
    // masquerade as an otherwise legal 32769-byte prefix.
    let n=syscall(45,fd,p,32769,96,0,0);
    if n== -11 || n== -4 {return 0;}
    if !sb_type(p,n) {return -1;}
    return n;
}
fn sb_transmit(fd,p,n) {
    if !sb_type(p,n) {return -1;}
    let sent=syscall(44,fd,p,n,0x4040,0,0);
    if sent== -11 || sent== -4 {return 0;}
    if sent!=n {return -1;}
    return 1;
}
// Only setup, teardown and worker output wait here. No allocation or
// timeout renewal on interruption. Idle sessions have no wall-time limit.
fn sb_exchange(fd,p,n) {
    let scratch=cr_alloc(16);if !scratch {return 0;}
    let deadline=sn_deadline(sn_clock(scratch),30000);
    let result=0;
    let event=1;if n {event=4;}
    while !result && sn_poll(fd,event,deadline,scratch) {
        if n {result=sb_transmit(fd,p,n);}
        else {result=sb_receive(fd,p);}
    }
    cr_free(scratch,16);
    if result<0 {return 0;}
    return result;
}
fn sb_send(fd,p,tag,n) {
    if !sb_valid(tag,n) {return 0;}
    store8(p,tag);return sb_exchange(fd,p,n);
}
fn sb_expect(fd,p,tag) {
    let n=sb_exchange(fd,p,0);
    if !n || load8(p)!=tag {return 0;}
    return n;
}
// A frame has one additional scratch byte for an explicit string NUL.
fn sb_string(p,n,offset) {
    if offset<1 || n<=offset || n>32769 || !sc_no_nul(p+offset,n-offset,32768) {return 0;}
    store8(p+n,0);return p+offset;
}
fn sb_geometry(size) {
    return size>0 && size<=0xffffffff && sc_size_ok(size>>16,size&65535);
}
