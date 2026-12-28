// Local SSH agent client, native Linux x86-64. One request per
// explicitly named AF_UNIX stream. No environment lookup or forwarding.
import "../crypto/curve25519.flex";

// Linux sockaddr_un has a two-byte family and 108 bytes of sun_path.
// Require a nonempty filesystem name and space for its terminating NUL.
fn sa_path_size(path) {
    if !cr_span(path,108) {return 0;}
    let n=0;
    while n<108 && load8(path+n) {n=n+1;}
    if n==108 {return 0;}
    return n;
}

// One absolute CLOCK_MONOTONIC deadline, in nanoseconds. poll takes a
// signed int in milliseconds. Round up there and check again after wakeup.
fn sa_now(w) {
    if syscall(228,1,w,0,0,0,0)!=0 {return -1;}
    let sec=load64(w);let ns=load64(w+8);
    if sec<0 || sec>9223372035 || ns<0 || ns>=1000000000 {return -1;}
    return sec*1000000000+ns;
}
fn sa_deadline(now,ms) {
    if now<0 || ms<=0 || ms>2147483647 || now>0x7fffffffffffffff-ms*1000000 {return 0;}
    return now+ms*1000000;
}
fn sa_remaining(deadline,now) {
    if now<0 || now>=deadline || deadline-now>2147483647000000 {return 0;}
    return deadline-now;
}
fn sa_advance(left,got) {
    if got==-4 || got==-11 {return 0;}
    if got<=0 || got>left {return -1;}
    return got;
}

// w[0..16) alternately holds a timespec or a pollfd. A short transfer,
// EINTR or EAGAIN returns to the same deadline, including for a slow peer.
fn sa_transfer(fd,p,n,writing,deadline,w) {
    let events=1;
    if writing {events=4;}
    while n>0 {
        let left=sa_remaining(deadline,sa_now(w));
        if !left {return 0;}
        store64(w,(fd&0xffffffff)|(events<<32));
        let ready=syscall(7,w,1,(left+999999)/1000000,0,0,0);
        if ready==1 {
            if !((load64(w)>>48)&events) || !sa_remaining(deadline,sa_now(w)) {return 0;}
            let got=0;
            if writing {got=syscall(44,fd,p,n,16384,0,0);} // MSG_NOSIGNAL
            else {got=syscall(0,fd,p,n,0,0,0);}
            let k=sa_advance(n,got);
            if k<0 {return 0;}
            p=p+k;n=n-k;
        }else if ready!=-4 {return 0;}
    }
    return 1;
}

// Consume one-byte agent failures cleanly. Neither response parser
// accepts them as a successful answer.
fn sa_reply_size(op,n) {
    if op==11 {return n==1 || (n>=5 && n<=262144);}
    return op==13 && (n==1 || n==88);
}
// The general SSH identity path reserves a five-byte response header
// plus a bounded signature blob. Retain the tighter Ed25519 contract
// for the raw-key API, whose callers may have only 88 response bytes.
fn sa_reply_bound(op,n,variable) {
    if !variable {return sa_reply_size(op,n);}
    return op==13 && (n==1 || (n>5 && n<=2053));
}

// Scratch layout: 16 bytes for time/poll, 112 for sockaddr_un, then
// request bytes reused for the response. The caller reserves the larger
// of the full request and the maximum reply body for this operation.
fn sa_exchange_bound(path,m,w,size,deadline,variable) {
    let p=w+128;let op=load8(p+4);
    let addr=w+16;
    store8(addr,1);store8(addr+1,0);cr_copy(addr+2,path,m+1);
    if !sa_remaining(deadline,sa_now(w)) {return 0;}
    let fd=syscall(41,1,0x80801,0,0,0,0); // SOCK_STREAM | NONBLOCK | CLOEXEC
    if fd<0 {return 0;}
    let n=0;
    // Linux local stream connect completes synchronously or fails,
    // including EAGAIN when the listener's queue is full.
    if syscall(42,fd,addr,m+3,0,0,0)==0 && sa_transfer(fd,p,size,1,deadline,w)
        && sa_transfer(fd,p,4,0,deadline,w) {
        let len=cr_load32be(p);
        if sa_reply_bound(op,len,variable) && sa_transfer(fd,p,len,0,deadline,w) {n=len;}
    }
    syscall(3,fd,0,0,0,0,0);
    return n;
}
fn sa_exchange(path,m,w,size,deadline) {return sa_exchange_bound(path,m,w,size,deadline,0);}

// Size of one SSH string including its four-byte length. Empty strings
// occupy four bytes. Zero means truncated or outside the parent field.
fn sa_string_size(p,n) {
    if n<4 {return 0;}
    let len=cr_load32be(p);
    if len>n-4 {return 0;}
    return 4+len;
}
// Two overlapping words cover exactly the eleven name bytes, even at
// the very end of a field. Use the same layout when writing the request.
fn sa_algorithm() {return "ssh-ed25519";}
fn sa_ed_name(p) {
    let name=sa_algorithm();
    return load64(p)==load64(name) && load64(p+3)==load64(name+3);
}

// 1 for an exact plain Ed25519 blob, 0 for another algorithm (opaque
// after its name), -1 for malformed framing or a malformed Ed25519 blob.
fn sa_key_kind(p,n) {
    let alg=sa_string_size(p,n);
    if alg<=4 {return -1;}
    if alg!=15 || !sa_ed_name(p+4) {return 0;}
    if n!=51 || cr_load32be(p+15)!=32 {return -1;}
    return 1;
}

fn sa_identity_count(p,n,index) {
    if n<5 || load8(p)!=12 {return 0;}
    let count=cr_load32be(p+1);
    if count>2048 || index<0 || index>=count {return 0;}
    return count;
}

// Return the selected raw key in scratch only after parsing all entries,
// including comments and any entries following the selected one.
fn sa_identity_key(p,n,index) {
    let count=sa_identity_count(p,n,index);
    if !count {return 0;}
    let at=5;let key=0;
    while count>0 {
        let blob=sa_string_size(p+at,n-at);
        if !blob {return 0;}
        let kind=sa_key_kind(p+at+4,blob-4);
        if kind<0 {return 0;}
        if kind==1 {
            if !index {key=p+at+23;}
            index=index-1;
        }
        at=at+blob;
        let comment=sa_string_size(p+at,n-at);
        if !comment {return 0;}
        at=at+comment;
        count=count-1;
    }
    if at!=n {return 0;}
    return key;
}

// A sign request has 64 bytes of overhead inside the 256 KiB body.
fn sa_sign_size(n) {
    if n<0 || n>262080 {return 0;}
    return n+68;
}
fn sa_sign_header(p,pub,n,name) {
    cr_store32be(p,64+n);store8(p+4,13);
    cr_store32be(p+5,51);
    cr_store32be(p+9,11);
    store64(p+13,load64(name));store64(p+16,load64(name+3));
    cr_store32be(p+24,32);cr_copy(p+28,pub,32);
    cr_store32be(p+60,n);
    return p+64;
}
fn sa_signature(p,n) {
    return n==88 && load8(p)==14 && cr_load32be(p+1)==83
        && cr_load32be(p+5)==11 && sa_ed_name(p+9) && cr_load32be(p+20)==64;
}
// The only write to either caller-owned output. Even a verified result
// is discarded if the operation has run out of time.
fn sa_publish(out,src,n,valid,deadline,now) {
    if valid!=1 || !sa_remaining(deadline,now) {return 0;}
    cr_copy(out,src,n);
    return 1;
}

// Zero-based among plain ssh-ed25519 identities only. On any failure
// leave the caller's 32-byte destination untouched.
fn ssh_agent_identity(path,index,pub_out,timeout_ms) {
    if index<0 || index>=2048 || !cr_span(pub_out,32) {return 0;}
    let m=sa_path_size(path);
    if !m || cr_overlap(path,m+1,pub_out,32) {return 0;}
    let w=cr_alloc(128+262144);
    if !w {return 0;}
    let deadline=sa_deadline(sa_now(w),timeout_ms);
    let p=w+128;
    cr_store32be(p,1);store8(p+4,11);
    let n=sa_exchange(path,m,w,5,deadline);
    let key=sa_identity_key(p,n,index);
    let valid=key && crypto_ed25519_validate(key);
    let ok=sa_publish(pub_out,key,32,valid,deadline,sa_now(w));
    cr_free(w,128+262144);
    return ok;
}

// Sign exactly msg[0..n) with the requested raw public key. Verify in
// private scratch before committing a single byte to the 64-byte output.
fn ssh_agent_sign(path,pub,msg,n,sig_out,timeout_ms) {
    let size=sa_sign_size(n);
    if !size || !cr_span(pub,32) || !cr_span(msg,n) || !cr_span(sig_out,64)
        || cr_overlap(pub,32,sig_out,64) || cr_overlap(msg,n,sig_out,64) {return 0;}
    let m=sa_path_size(path);
    if !m || cr_overlap(path,m+1,sig_out,64) {return 0;}
    let w=cr_alloc(128+88+n);
    if !w {return 0;}
    let deadline=sa_deadline(sa_now(w),timeout_ms);
    let ok=0;
    if deadline && crypto_ed25519_validate(pub) {
        let p=w+128;
        let data=sa_sign_header(p,pub,n,sa_algorithm());
        cr_copy(data,msg,n);cr_store32be(data+n,0); // flags
        let len=sa_exchange(path,m,w,size,deadline);
        let valid=sa_signature(p,len) && crypto_ed25519_verify(pub,msg,n,p+24);
        ok=sa_publish(sig_out,p+24,64,valid,deadline,sa_now(w));
    }
    cr_free(w,128+88+n);
    return ok;
}
