// RFC 8446 sections 4.3.2 and 4.4. Only the server authenticates. An
// in-handshake CertificateRequest gets an empty client Certificate.
import "v13-hello.flex";

// Check the nested vectors in certificate_authorities or the nonempty
// responder_id_list portion of an OCSP status_request.
fn nt13_names(p,n) {
    if n<5 || ct13_u16(p)!=n-2 {return 0;}
    let i=2;
    while i<n {
        if n-i<3 {return 0;}
        let k=ct13_u16(p+i);
        if !k || k>n-i-2 {return 0;}
        i=i+2+k;
    }
    return 1;
}
fn nt13_status_request(p,n) {
    if n<1 {return 0;}
    if load8(p)!=1 {return 1;}
    if n<5 {return 0;}
    let k=ct13_u16(p+1);
    return k<=n-5 && (!k || nt13_names(p+1,k+2)) && ct13_u16(p+3+k)==n-5-k;
}
fn nt13_filters(p,n) {
    if n<2 || ct13_u16(p)!=n-2 {return 0;}
    let i=2;
    while i<n {
        let k=load8(p+i);
        if !k || k>n-i-3 {return 0;}
        i=i+1+k;
        let len=ct13_u16(p+i);
        if len>n-i-2 {return 0;}
        i=i+2+len;
    }
    return 1;
}

// Unknown extensions in CertificateRequest and NewSessionTicket are
// ignorable. Recognized extensions in an illegal context are fatal.
fn nt13_known_extension(kind) {
    return kind==0 || kind==1 || kind==5 || kind==10 || kind==11 || kind==13 ||
        kind==14 || kind==15 || kind==16 || kind==18 || kind==19 || kind==20 ||
        kind==21 || kind==22 || kind==23 || kind==28 || kind==35 ||
        (kind>=41 && kind<=45) || (kind>=47 && kind<=51) || kind==0xff01;
}
fn nt13_certificate_request(s,m,n) {
    if n<7 || load8(m+4) || ct13_u16(m+5)!=n-7 || !ct13_extensions(s,m+7,n-7) {return 0;}
    let p=m+7;
    let algorithms=0;
    while p<m+n {
        let kind=ct13_u16(p);
        let k=ct13_u16(p+2);
        p=p+4;
        if kind==13 || kind==50 {
            if !nt13_word_list(p,k) {return 0;}
            if kind==13 {algorithms=1;}
        }else if kind==47 {
            if !nt13_names(p,k) {return 0;}
        }else if kind==48 {
            if !nt13_filters(p,k) {return 0;}
        }else if kind==5 {
            if !nt13_status_request(p,k) {return 0;}
        }else if kind==18 {
            if k {return 0;}
        }else if nt13_known_extension(kind) {return 0;}
        p=p+k;
    }
    if !algorithms || !nt13_append(s,m,n) {return 0;}
    store64(s+96,1);
    return 1;
}

// No per-certificate extensions were offered. A certificate entry has
// three length bytes, nonempty DER, and exactly two zero extension bytes.
fn nt13_entry(p,n) {
    if n<6 {return 0;}
    let size=ct13_u24(p);
    if !size || size>n-5 || ct13_u16(p+3+size) {return 0;}
    return size;
}
fn nt13_certificate(s,m,n) {
    if n<14 || load8(m+4) || ct13_u24(m+5)!=n-8 {return 0;}
    let chain=ct13_work(s);
    let count=0;
    let at=8;
    while at<n {
        if count>=16 {return 0;}
        let size=nt13_entry(m+at,n-at);
        if !size {return 0;}
        store64(chain+16*count,m+at+3);
        store64(chain+16*count+8,size);
        count=count+1;
        at=at+5+size;
    }
    let h=nt13_hello(s);
    let ok=tls_verify_chain(chain,count,nt_hello_trust(h),nt_hello_host(h),
        nt_hello_host_size(h),nt_hello_now(h),ct13_certs(s));
    crypto_wipe(chain,256);
    return ok && nt13_append(s,m,n);
}

// In particular, never accept rsa_pkcs1_* or a TLS 1.2 ECDSA curve/hash
// combination merely because it was in a mixed-version ClientHello.
fn nt13_signature(kind,scheme,offered) {
    if !offered {return 0;}
    if kind==1 {return scheme>=0x0804 && scheme<=0x0806;}
    if kind==2 {return scheme==0x0403;}
    if kind==3 {return scheme==0x0503;}
    if kind==5 {return scheme==0x0603;}
    return kind==4 && scheme==0x0807;
}
fn nt13_verify_input(s,p) {
    cr_fill(p,32,64);
    cr_copy(p+64,"TLS 1.3, server CertificateVerify",33);
    store8(p+97,0);
    return nt13_hash(s,p+98);
}
fn nt13_certificate_verify(s,m,n) {
    if n<9 || ct13_u16(m+6)!=n-8 {return 0;}
    let scheme=ct13_u16(m+4);
    let key=ct13_certs(s);
    let p=ct13_work(s);
    if !nt13_signature(tls_verify_key_type(key),scheme,nt_hello_signature(nt13_hello(s),scheme)) ||
        !nt13_verify_input(s,p) || !tls_verify_signature(key,scheme,p,98+nt13_width(s),m+8,n-8) ||
        !nt13_append(s,m,n) {return 0;}
    crypto_wipe(key,1088);
    crypto_wipe(p,146);
    return 1;
}

// Send the optional empty Certificate and Finished together under the
// current handshake keys. Begin both application epochs at sequence zero.
fn nt13_client_flight(s) {
    let p=nt13_control(s);
    let n=0;
    if load64(s+96) {
        ct13_header(p,11,8);
        cr_store32be(p+4,0);
        if !nt13_append(s,p,8) {return 0;}
        n=8;
    }
    let size=4+nt13_width(s);
    ct13_header(p+n,20,size);
    let ok=nt13_finished(s,ct13_tx(s),p+n+4) && nt13_append(s,p+n,size) &&
        nt13_seal(s,22,p,n+size) && nt13_pair(s,nt13_app(s));
    crypto_wipe(p,64);
    crypto_wipe(nt13_app(s),96);
    crypto_wipe(ct13_transcript(s),1024);
    return ok;
}
// Compare all bytes of the negotiated verify_data, including the final
// 16 bytes of a SHA-384 Finished, before testing the accumulated result.
fn nt13_finished_match(p,q,d) {
    if d!=32 && d!=48 {return 0;}
    let diff=cr_diff32(0,p,q);
    if d==48 {diff=cr_diff16(diff,p+32,q+32);}
    return diff==0;
}
fn nt13_server_finished(s,m,n) {
    let d=nt13_width(s);
    let expected=nt13_control(s);
    if n!=4+d || !nt13_finished(s,ct13_rx(s),expected) || !nt13_finished_match(expected,m+4,d) ||
        !nt13_append(s,m,n) || !nt13_application_keys(s) || !nt13_client_flight(s) {return 0;}
    store64(s+112,0);
    return 1;
}
