// Private protocol shared by the trusted launcher and checked worker.
// One AF_UNIX SOCK_SEQPACKET record = one type byte and 0..32768 data
// bytes. No addresses, descriptor passing, memory handles or local paths.
import "terminal.flex";

fn sb_hello()   {return 1;}  // worker is running under the checked policy
fn sb_target()  {return 2;}  // port, timeout, keepalive, algorithms, bare hostname
fn sb_proof()   {return 3;}  // algorithm, host blob length, exchange hash, signature
fn sb_pin()     {return 4;}  // exact broker-approved host blob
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
fn sb_exit()    {return 16;} // uint8 remote exit status, echoed for tty sessions
fn sb_host()    {return 17;} // initial host key or certificate
fn sb_get()     {return 18;} // remote source name
fn sb_put()     {return 19;} // uint64 source size, remote destination name
fn sb_extent()  {return 20;} // uint64 confirmed transfer size
fn sb_data()    {return 21;} // one consecutive, fully sized file block
fn sb_commit()  {return 22;} // sender checked EOF and closed the source

// Keep a full SFTP WRITE (25 bytes plus a handle of at most 256 bytes)
// and DATA (13 bytes) within one ordinary 32 KiB SSH channel packet.
fn sb_chunk() {return 32768-512;}

// n includes the tag. Validate the complete datagram, even on a truncated
// receive. The caller also checks which type is legal at this point.
fn sb_valid(tag,n) {
    if n<1 || n>32769 {return 0;}
    if tag==sb_hello() || tag==sb_sign() || tag==sb_login() || tag==sb_opened()
        || tag==sb_eof() || tag==sb_commit() {return n==1;}
    if tag==sb_target() {return n>=29 && n<=921;}
    if tag==sb_shell() {return n>=6 && n<=260;}
    if tag==sb_proof() {return n>=39 && n<=2086;}
    if tag==sb_pin() || tag==sb_host() {return n>=2;}
    if tag==sb_auth() {return n>=98 && n<=352;}
    if tag==sb_resize() {return n==5;}
    if tag==sb_exit() {return n==2;}
    if tag==sb_get() {return n>=2 && n<=4096;}
    if tag==sb_put() {return n>=10 && n<=4104;}
    if tag==sb_extent() {return n==9;}
    if tag==sb_data() {return n>=2 && n<=sb_chunk()+1;}
    return n>=2 && (tag==sb_exec() || tag==sb_input() || tag==sb_stdout()
        || tag==sb_stderr());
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
// A common state machine for the two endpoints. Phase is the next
// expected tag except 8 (one operation) and 23 (local verification).
// Phase zero is absorbing. There is no edge back to signing or login.
fn sb_phase(phase,worker,tag) {
    if phase==8 && worker==0 {
        if tag==sb_exec() || tag==sb_shell() {return sb_opened();}
        if tag==sb_get() || tag==sb_put() {return sb_extent();}
        return 0;
    }
    if phase!=tag {return 0;}
    if worker==1 {
        if tag==sb_hello() {return sb_target();}
        if tag==sb_proof() {return sb_host();}
        if tag==sb_host() {return 23;}
        if tag==sb_sign() {return sb_auth();}
        if tag==sb_login() {return 8;}
        if tag==sb_opened() {return sb_input();}
        if tag==sb_extent() {return sb_data();}
    }else if worker==0 {
        if tag==sb_target() {return sb_proof();}
        if tag==sb_pin() {return sb_sign();}
        if tag==sb_auth() {return sb_login();}
    }
    return 0;
}
fn sb_judge(phase,matched,verified) {
    if phase!=23 || matched!=1 || verified!=1 {return 0;}
    return sb_pin();
}
// One receive area plus four words outside its maximum writable extent.
// The worker saves its negotiated keepalive options in the last two.
fn sb_flow(p) {return p+32776;}
fn sb_workspace() {return 32776+32;}
fn sb_begin(p,worker) {
    let q=sb_flow(p);store64(q,sb_hello());store64(q+8,worker);return q;
}
fn sb_review(q,matched,verified) {
    let phase=sb_judge(load64(q),matched,verified);
    store64(q,phase);return phase!=0;
}
fn sb_observe(q,sender,tag) {
    let phase=sb_phase(load64(q),sender,tag);
    store64(q,phase);return phase!=0;
}
fn sb_post(fd,p,tag,n) {
    let q=sb_flow(p);
    return sb_observe(q,load64(q+8),tag) && sb_send(fd,p,tag,n);
}
fn sb_accept(fd,p) {
    let q=sb_flow(p);let n=sb_exchange(fd,p,0);
    if !n || !sb_observe(q,!load64(q+8),load8(p)) {return 0;}
    return n;
}

// Keep a maximum-size host certificate in its own datagram. The first
// record contains the signature; its exact length is given by MSG_TRUNC.
fn sb_proof_size(id,bn,sn) {
    if !kx_host_sizes(id,bn,sn) {return 0;}
    return 38+sn;
}
fn sb_header_ok(p,n) {
    return n>=39 && n<=2086 && load8(p)==sb_proof()
        && sb_proof_size(load8(p+1),cr_load32le(p+2),n-38)==n;
}
fn sb_blob_frame(p,n,bn,tag) {
    return bn>=1 && bn<=32768 && n==bn+1 && load8(p)==tag;
}
fn sb_offer(p,id,bn,hash) {
    store8(p+1,id);cr_store32le(p+2,bn);cr_copy(p+6,hash,32);
    return p+38;
}
// Fixed portion followed by two exact NUL-terminated preference lists
// (empty means the built-in policy) and a nonempty unterminated hostname.
fn sb_target_size(host,kex,keys) {
    if host<1 || host>255 || kex<0 || kex>127 || keys<0 || keys>511 {return 0;}
    return 28+kex+keys+host;
}
fn sb_transport_ok(port,timeout,interval,count,compress) {
    return port>=1 && port<=65535 && timeout>0 && timeout<=2147483647
        && sg_options(interval,count) && (compress==0 || compress==1);
}
fn sb_hostname_fits(n,at) {return n>at && n-at<=255;}
fn sb_target_offset(n,kex,keys) {
    if n<29 || n>921 || kex<0 || kex>127 || keys<0 || keys>511 {return 0;}
    let at=28+kex+keys;
    if !sb_hostname_fits(n,at) {return 0;}
    return at;
}
// A frame has one additional scratch byte for an explicit string NUL.
fn sb_string(p,n,offset) {
    if offset<1 || n<=offset || n>32769 || !sc_no_nul(p+offset,n-offset,32768) {return 0;}
    store8(p+n,0);return p+offset;
}
fn sb_geometry(size) {
    return size>0 && size<=0xffffffff && sc_size_ok(size>>16,size&65535);
}

// SFTP is a single, bounded stream. The receiver chooses the next length
// and offset locally. No seek, second file, or second commit is possible.
fn sb_size_ok(size) {return size>=0 && size<=1073741824;}
fn sb_size_match(action,offered,size) {
    return sb_size_ok(size) && ((action==sb_get() && offered==0)
        || (action==sb_put() && offered==size));
}
fn sb_block(left) {
    if !sb_size_ok(left) {return -1;}
    if left>sb_chunk() {return sb_chunk();}
    return left;
}
// -1 is failure. A successful commit enters terminal state -2.
fn sb_remaining(left,tag,n) {
    let k=sb_block(left);
    if k>0 && tag==sb_data() && n==k+1 {return left-k;}
    if !k && tag==sb_commit() && n==1 {return -2;}
    return -1;
}
fn sb_next_record(fd,p,left) {
    let n=sb_exchange(fd,p,0);if !n {return -1;}
    return sb_remaining(left,load8(p),n);
}
