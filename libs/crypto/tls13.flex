// Transport-independent, full TLS 1.3 handshakes with server authentication.
// No process-wide configuration, implicit clock, trust discovery or socket I/O.
// After creation, drain the pending wire output before feeding more input.
// A session has one owner. See tls13.md for the state and lifetime contract.
import "tls13-auth.flex";

// suite 0 offers ChaCha20-Poly1305 and AES-128-GCM, in that order. A nonzero
// value offers only that suite. Trust exactly one DER CA for this connection.
fn crypto_tls13_client_suite(host,hn,anchor,an,now,suite) {
    if (suite && !ct13_suite_ok(suite)) || now<0 || an<1 || an>262144 ||
        !cr_span(anchor,an) || !cr_span(host,hn) || !x509_dns(host,hn,0) {return 0;}
    let s=ct13_new(0);
    if !s {return 0;}
    store64(s,1);
    store64(s+104,now);
    store64(s+112,hn);
    store64(s+120,an);
    store64(s+136,suite);
    cr_copy(ct13_host(s),host,hn);
    cr_copy(ct13_certs(s),anchor,an);
    if !ct13_send_client_hello(s) {return crypto_tls13_free(s);}
    return s;
}
fn crypto_tls13_client(host,hn,anchor,an,now) {
    return crypto_tls13_client_suite(host,hn,anchor,an,now,0);
}
// scheme 0x0807 takes an Ed25519 seed, 0x0403 a big-endian P-256 secret.
// Each element of chain holds two words, a DER pointer followed by its size.
fn crypto_tls13_server(chain,count,scheme,secret) {
    if count<1 || count>16 || !cr_span(chain,count*16) || !cr_span(secret,32)
        || (scheme!=0x0403 && scheme!=0x0807) {return 0;}
    let s=ct13_new(1);
    if !s {return 0;}
    store64(s,6);
    if !ct13_chain(s,chain,count,scheme,secret) {return crypto_tls13_free(s);}
    return s;
}

// A certificate-only client discards well-framed NewSessionTicket messages.
// No key material or ticket data is exported or used for resumption.
fn ct13_ticket(s,m,n) {
    if load64(s+8) || n<18 {return 0;}
    let at=13+load8(m+12);
    if at>n-4 {return 0;}
    let size=ct13_u16(m+at);
    if !size || size>n-at-4 {return 0;}
    at=at+2+size;
    return ct13_u16(m+at)==n-at-2 && ct13_extensions(s,m+at+2,n-at-2);
}
fn ct13_expected(phase,type) {
    if phase==1 {return type==2;}
    if phase==2 {return type==8;}
    if phase==3 {return type==11;}
    if phase==4 {return type==15;}
    if phase==5 || phase==7 {return type==20;}
    if phase==6 {return type==1;}
    return phase==8 && (type==24 || type==4);
}
fn ct13_message(s,m,n,last) {
    let phase=load64(s);
    let type=load8(m);
    // Messages that change traffic keys must end at a record boundary.
    if !last && (type==1 || type==2 || type==20 || type==24) {return 0;}
    if phase==1 {return ct13_server_hello(s,m,n);}
    if phase==2 {return ct13_encrypted_extensions(s,m,n);}
    if phase==3 {return ct13_certificate(s,m,n);}
    if phase==4 {return ct13_certificate_verify(s,m,n);}
    if phase==5 || phase==7 {return ct13_check_finished(s,m,n);}
    if phase==6 {return ct13_client_hello(s,m,n) && ct13_server_flight(s);}
    if type==4 {return ct13_ticket(s,m,n);}
    if n!=5 || load8(m+4)>1 || !ct13_next_key(s,ct13_rx(s)) {return 0;}
    return !load8(m+4) || crypto_tls13_key_update(s,0);
}
fn ct13_take(remaining,available) {
    if remaining<available {return remaining;}
    return available;
}
// Messages can span many records. A whole flight can also share one record.
fn ct13_handshakes(s,p,n) {
    if !n {return 0;}
    let m=ct13_msg(s);
    let have=load64(s+48);
    while n>0 {
        if have<4 {
            let k=ct13_take(4-have,n);
            cr_copy(m+have,p,k);
            have=have+k;p=p+k;n=n-k;
        }
        if have>=4 {
            let need=4+ct13_u24(m+1);
            if need>262144 || !ct13_expected(load64(s),load8(m)) {return 0;}
            let k=ct13_take(need-have,n);
            cr_copy(m+have,p,k);
            have=have+k;p=p+k;n=n-k;
            if have==need {
                if !ct13_message(s,m,need,!n) {return 0;}
                have=0;
            }
        }
    }
    store64(s+48,have);
    return 1;
}

// Only plain ClientHello / ServerHello and a single compatibility CCS are
// accepted outside the encrypted channel. All alerts except an authenticated
// close_notify terminate this profile with an error.
fn ct13_header_ok(phase,type,version,n) {
    if version!=0x0303 && !(phase==6 && version==0x0301) {return 0;}
    if type==20 {return phase>=1 && phase<=7 && phase!=6 && n==1;}
    if phase==1 || phase==6 {return type==22 && n>=1 && n<=16384;}
    return phase>=2 && phase<=8 && type==23 && ct13_protected_size_ok(n);
}
fn ct13_record(s,hdr,n) {
    let type=load8(hdr);
    if type==20 {
        if load64(s+88) || load8(hdr+5)!=1 {return 0;}
        store64(s+88,1);
        return 1;
    }
    if type==22 {return ct13_handshakes(s,hdr+5,n);}
    let size=ct13_open_record(s,hdr,n);
    if !size {return 0;}
    let p=ct13_clear(s);
    size=size-1;
    type=load8(p+size);
    if type==22 {return ct13_handshakes(s,p,size);}
    if !crypto_tls13_ready(s) || load64(s+48) {return 0;}
    if type==21 && size==2 && load8(p+1)==0 {
        crypto_wipe(ct13_rx(s),96);
        store64(s+72,1);
        return 1;
    }
    if type!=23 {return 0;}
    store64(s+56,0);
    store64(s+64,size);
    return 1;
}
// Return bytes consumed, 0 for backpressure, -1 for a terminal protocol or
// input error. A caller can retry an unconsumed suffix after draining output
// and consuming any pending plaintext. No processing after peer close_notify.
fn crypto_tls13_feed(s,input,n) {
    if crypto_tls13_failed(s) {return -1;}
    if !cr_span(input,n) || cr_overlap(input,n,s,ct13_size()) {ct13_fail(s);return -1;}
    let at=0;
    let raw=ct13_raw(s);
    let have=load64(s+40);
    while at<n && !load64(s+32) && !load64(s+64) && !load64(s+72) {
        if have<5 {
            let k=ct13_take(5-have,n-at);
            cr_copy(raw+have,input+at,k);
            have=have+k;at=at+k;
        }
        if have>=5 {
            let size=ct13_u16(raw+3);
            if !ct13_header_ok(load64(s),load8(raw),ct13_u16(raw+1),size) {ct13_fail(s);return -1;}
            let k=ct13_take(5+size-have,n-at);
            cr_copy(raw+have,input+at,k);
            have=have+k;at=at+k;
            if have==5+size {
                if !ct13_record(s,raw,size) {ct13_fail(s);return -1;}
                have=0;
            }
        }
    }
    store64(s+40,have);
    return at;
}
