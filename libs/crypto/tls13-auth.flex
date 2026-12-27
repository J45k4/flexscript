// Certificate and Finished messages for the TLS 1.3 server-auth profile.
import "tls13-hello.flex";

// CertificateEntry extensions were never requested. Each entry must
// contain just a DER certificate followed by an empty extension vector.
fn ct13_certificate(s,m,n) {
    if n<8 || load8(m+4) || ct13_u24(m+5)!=n-8 {return 0;}
    let chain=ct13_work(s)+352;
    let count=0;
    let at=8;
    while at<n {
        if n-at<5 || count>=16 {return 0;}
        let size=ct13_u24(m+at);
        if !size || size>n-at-5 || ct13_u16(m+at+3+size)!=0 {return 0;}
        store64(chain+16*count,m+at+3);
        store64(chain+16*count+8,size);
        count=count+1;
        at=at+5+size;
    }
    let ok=crypto_x509_verify(chain,count,ct13_certs(s),load64(s+120),ct13_host(s),
        load64(s+112),load64(s+104),ct13_authkey(s));
    if !ok || !ct13_append(s,m,n) {return 0;}
    store64(s,4);
    return 1;
}

// RFC 8446 section 4.4.3. The 130-byte input includes the zero separator.
fn ct13_verify_input(s,p) {
    cr_fill(p,32,64);
    cr_copy(p+64,"TLS 1.3, server CertificateVerify",33);
    store8(p+97,0);
    return ct13_hash(s,p+98);
}
fn ct13_certificate_verify(s,m,n) {
    if n<8 || ct13_u16(m+6)!=n-8 {return 0;}
    let p=ct13_work(s)+352;
    if !ct13_verify_input(s,p) ||
        !crypto_x509_verify_signature(ct13_authkey(s),ct13_u16(m+4),p,130,m+8,n-8) ||
        !ct13_append(s,m,n) {return 0;}
    store64(s,5);
    return 1;
}

// A raw ECDSA scalar is a 32-byte unsigned big-endian integer. Its
// canonical DER representation may need an extra zero sign octet.
fn ct13_der_scalar(out,p) {
    let i=0;
    while i<31 && !load8(p+i) {i=i+1;}
    let pad=load8(p+i)>>7;
    store8(out,2);
    store8(out+1,32-i+pad);
    if pad {store8(out+2,0);}
    cr_copy(out+2+pad,p+i,32-i);
    return 34+pad-i;
}
fn ct13_sign_verify(s) {
    let m=ct13_msg(s);
    let scheme=load64(s+96);
    let p=ct13_work(s)+352;
    if !ct13_verify_input(s,p) {return 0;}
    let sn=64;
    if scheme==0x0807 {
        if !crypto_ed25519_sign(ct13_signkey(s),p,130,m+8) {return 0;}
    }else if scheme==0x0403 {
        let hash=p+136;
        let raw=p+168;
        if !crypto_sha256(p,130,hash) || !crypto_p256_sign(ct13_signkey(s),hash,raw) {return 0;}
        store8(m+8,48);
        let rn=ct13_der_scalar(m+10,raw);
        sn=rn+ct13_der_scalar(m+10+rn,raw+32);
        store8(m+9,sn);
        sn=sn+2;
    }else {return 0;}
    crypto_wipe(ct13_signkey(s),32);
    ct13_header(m,15,sn+8);
    ct13_put16(m+4,scheme);
    ct13_put16(m+6,sn);
    return ct13_send_handshake(s,m,sn+8,1);
}

fn ct13_send_finished(s) {
    let m=ct13_msg(s);
    ct13_header(m,20,36);
    return ct13_finished(s,ct13_tx(s),m+4) && ct13_send_handshake(s,m,36,1);
}
fn ct13_server_flight(s) {
    if !ct13_send_server_hello(s) || !ct13_send_handshake(s,ct13_certs(s),load64(s+128),1)
        || !ct13_sign_verify(s) || !ct13_send_finished(s) || !ct13_derive_app(s) {return 0;}
    store64(s,7);
    return 1;
}
fn ct13_check_finished(s,m,n) {
    let expected=ct13_work(s)+352;
    if n!=36 || !ct13_finished(s,ct13_rx(s),expected) || !crypto_equal(expected,m+4,32) ||
        !ct13_append(s,m,n) {return 0;}
    if !load64(s+8) && (!ct13_derive_app(s) || !ct13_send_finished(s)) {return 0;}
    if !ct13_use_app(s) {return 0;}
    store64(s,8);
    return 1;
}

// Bind a server's signing key to the supplied leaf before emitting a flight.
// The remote client independently validates the chain and hostname.
fn ct13_key_matches(s,der,n,scheme,secret) {
    let end=der+n;
    if x509_end(der,end,48)!=end {return 0;}
    let p=x509_body(der);
    let limit=x509_end(p,end,48);
    if !limit {return 0;}
    p=x509_body(p);
    p=x509_end(p,limit,160);
    if !p {return 0;}
    p=x509_end(p,limit,2);
    let i=0;
    while i<4 {
        if !p {return 0;}
        p=x509_end(p,limit,48);
        i=i+1;
    }
    if !p {return 0;}
    let finish=x509_end(p,limit,48);
    let cert=ct13_work(s)+352;
    if !finish || !x509_public_key(x509_body(p),finish,cert) || load64(cert)!=scheme {return 0;}
    let pub=cert+224;
    if scheme==0x0403 {return crypto_p256_public(secret,pub) && crypto_equal(pub,cert+8,64);}
    return scheme==0x0807 && crypto_ed25519_public(secret,pub) && crypto_equal(pub,cert+8,32);
}
// Serialize a leaf-first array of (DER pointer, length) word pairs once.
fn ct13_chain(s,chain,count,scheme,secret) {
    let m=ct13_certs(s);
    let n=8;
    let i=0;
    while i<count {
        let p=load64(chain+16*i);
        let size=load64(chain+16*i+8);
        if size<1 || size>262144-n-5 || !cr_span(p,size) {return 0;}
        if !i && !ct13_key_matches(s,p,size,scheme,secret) {return 0;}
        ct13_put24(m+n,size);
        cr_copy(m+n+3,p,size);
        ct13_put16(m+n+3+size,0);
        n=n+5+size;
        i=i+1;
    }
    ct13_header(m,11,n);
    store8(m+4,0);
    ct13_put24(m+5,n-8);
    store64(s+128,n);
    store64(s+96,scheme);
    cr_copy(ct13_signkey(s),secret,32);
    return 1;
}
