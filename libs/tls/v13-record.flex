// Transport-independent TLS 1.3 client. See v13.md for the queue contract.
import "v13-keys.flex";
import "hello.flex";

// The first 88 bytes use the existing record-layer layout. Extra words
// hold certificate_requested (96), ALPN (104), borrowed hello (112).
// The suite at +16 is set on the first ServerHello, including a retry.
fn nt13_hello(s) {return load64(s+112);}
fn nt13_forget_share(h) {
    if h {return crypto_wipe(nt_hello_secret(h),32);}
    return 0;
}
fn nt13_fail(s) {
    nt13_forget_share(nt13_hello(s));
    return ct13_fail(s);
}
fn nt13_free(s) {
    if s>0 {nt13_forget_share(nt13_hello(s));}
    return crypto_tls13_free(s);
}
fn nt13_new(h) {
    if h<=0 || nt_hello_retried(h) || nt_hello_max(h)!=0x0304 ||
        (nt_hello_suite(h) && !nt13_digest(nt_hello_suite(h))) || crypto_sha384_size()>1024 {return 0;}
    let s=ct13_new(0);
    if !s {nt13_forget_share(h);return 0;}
    store64(s,1);
    store64(s+112,h);
    if !nt13_start(s,nt_hello_bytes(h),nt_hello_size(h)) {return nt13_free(s);}
    return s;
}

// 1 ServerHello, 2 EncryptedExtensions, 3 Certificate or CertificateRequest,
// 4 Certificate required, 5 CertificateVerify, 6 Finished, 8 established.
// Only an accepted retry can stay in state 1. Tickets and KeyUpdate never
// re-enter the initial handshake. Failure never publishes a new phase.
fn nt13_next(phase,type,retry) {
    if phase==1 && type==2 {
        if retry {return 1;}
        return 2;
    }
    if retry {return 0;}
    if phase==2 && type==8 {return 3;}
    if phase==3 && type==13 {return 4;}
    if (phase==3 || phase==4) && type==11 {return 5;}
    if phase==5 && type==15 {return 6;}
    if phase==6 && type==20 {return 8;}
    if phase==8 && (type==24 || type==4) {return 8;}
    return 0;
}
fn nt13_advance(s,type,retry,valid) {
    if !valid {return 0;}
    let next=nt13_next(load64(s),type,retry);
    if !next {return 0;}
    store64(s,next);
    return 1;
}
fn nt13_ready(s) {return crypto_tls13_ready(s);}
fn nt13_failed(s) {return crypto_tls13_failed(s);}
fn nt13_peer_closed(s) {return crypto_tls13_peer_closed(s);}
fn nt13_suite(s) {return crypto_tls13_suite(s);}
fn nt13_alpn(s) {if !nt13_ready(s) {return 0;}return load64(s+104);}
fn nt13_output_size(s) {return crypto_tls13_output_size(s);}
fn nt13_output(s) {return crypto_tls13_output(s);}
fn nt13_drain(s,n) {return crypto_tls13_drain(s,n);}
fn nt13_data_size(s) {return crypto_tls13_data_size(s);}
fn nt13_data(s) {return crypto_tls13_data(s);}
fn nt13_consume(s,n) {return crypto_tls13_consume(s,n);}
fn nt13_key_update_needed(s) {return crypto_tls13_key_update_needed(s);}
fn nt13_complete(s) {return nt13_peer_closed(s) && !load64(s+40) && !load64(s+48);}
fn nt13_eof(s) {
    if nt13_failed(s) {return 0;}
    if nt13_complete(s) {return 1;}
    return nt13_fail(s);
}

// The 5-byte outer header is authenticated exactly as transmitted. For a
// write, seal in place inside the unpublished wire queue. For a read, open
// into the plaintext buffer only after the AEAD has checked all tag bytes.
fn nt13_aead(s,d,hdr,n,opening) {
    let seq=load64(d);
    if !ct13_sequence_ok(seq) || !ct13_protected_size_ok(n) {return 0;}
    let nonce=ct13_nonce(d,s+800);
    let suite=load64(s+16);
    let key=d+40;
    let p=hdr+5;
    let size=n-16;
    let tag=p+size;
    let ok=0;
    if suite==0x1303 {
        if opening {ok=crypto_chacha20poly1305_open(key,nonce,hdr,5,p,size,tag,ct13_clear(s));}
        else {ok=crypto_chacha20poly1305_seal(key,nonce,hdr,5,p,size,p,tag);}
    }else if suite==0x1301 || suite==0x1302 {
        let k=ct13_keysize(suite);
        if opening {ok=crypto_aes_gcm_open(key,k,nonce,hdr,5,p,size,tag,ct13_clear(s));}
        else {ok=crypto_aes_gcm_seal(key,k,nonce,hdr,5,p,size,p,tag);}
    }
    crypto_wipe(nonce,12);
    if ok {store64(d,seq+1);}
    return ok;
}
fn nt13_wire_header(p,total) {
    store8(p,23);
    ct13_put16(p+1,0x0303);
    return ct13_put16(p+3,total-5);
}
fn nt13_seal(s,type,p,n) {
    let total=ct13_record_size(n,1);
    if total<0 || load64(s+24) || load64(s+32) {return 0;}
    let hdr=ct13_wire(s);
    let text=nt13_wire_header(hdr,total);
    cr_copy(text,p,n);
    store8(text+n,type);
    if !nt13_aead(s,ct13_tx(s),hdr,total-5,0) {return 0;}
    store64(s+32,total);
    return 1;
}

// Return the length including the content type, or zero for all padding.
requires n>=0 && n<=16385 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures result>=0 && result<=n;
ensures !result || load8(p+result-1)!=0;
ensures result==n || load8(p+result)==0;
ensures result==n || load8(p+n-1)==0;
fn nt13_unpad(p,n) {
    let i=n;
    invariant i>=0 && i<=n;
    invariant i==n || load8(p+i)==0;
    invariant i==n || load8(p+n-1)==0;
    decreases i;
    while i>0 {
        if load8(p+i-1) {return i;}
        i=i-1;
    }
    return 0;
}

// Leave the final sequence slot for a KeyUpdate or close_notify. A write
// may echo a prefix of the outstanding application data before consume.
fn nt13_write(s,p,n) {
    if !ct13_can_send(s) || n<1 || n>16384 || !cr_span(p,n) || nt13_key_update_needed(s) {return 0;}
    if cr_overlap(p,n,s,ct13_size()) && (p!=nt13_data(s) || n>nt13_data_size(s)) {return 0;}
    if !nt13_seal(s,23,p,n) {return nt13_fail(s);}
    return 1;
}
fn nt13_key_update(s,request) {
    if !ct13_can_send(s) || (request!=0 && request!=1) {return 0;}
    let p=nt13_control(s);
    ct13_header(p,24,5);
    store8(p+4,request);
    if !nt13_seal(s,22,p,5) || !nt13_next_key(s,ct13_tx(s)) {return nt13_fail(s);}
    return 1;
}
fn nt13_close(s) {
    if !ct13_can_send(s) {return 0;}
    let p=nt13_control(s);
    store8(p,1);store8(p+1,0);
    if !nt13_seal(s,21,p,2) {return nt13_fail(s);}
    nt13_forget_direction(ct13_tx(s));
    store64(s+80,1);
    return 1;
}
