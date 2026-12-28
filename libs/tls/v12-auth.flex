// Validate the full server flight, including every choice already inspected
// by the version dispatcher. No session resumption or renegotiation.
import "v12-record.flex";
import "hello.flex";
import "verify.flex";
import "../crypto/curve25519-x.flex";
import "../crypto/p256.flex";

// RFC 8446 section 4.1.3. A client supporting 1.3 must reject both
// sentinels. A 1.2-only offer to a 1.3 server legitimately receives 01.
fn nt12_downgrade(maximum,tail) {
    return maximum>=0x0304 && (tail==0x444f574e47524401 || tail==0x444f574e47524400);
}
fn nt12_retry_random(p) {
    return cr_load64be(p)==0xcf21ad74e59a6111 && cr_load64be(p+8)==0xbe1d8c021e65b891
        && cr_load64be(p+16)==0xc2a211167abb8c5e && cr_load64be(p+24)==0x079e09e2c8a8339c;
}

// Initial secure renegotiation and extended_master_secret are mandatory.
// Only these five extensions can appear in our TLS 1.2 ServerHello.
fn nt12_extension_bit(type) {
    if type==0xff01 {return 1;}
    if type==23 {return 2;}
    if type==0 {return 4;}
    if type==11 {return 8;}
    if type==16 {return 16;}
    return 0;
}
// Return the position of uncompressed (0) in the length-prefixed list,
// or zero when absent. A valid position always follows the length byte.
requires n>=0 && n<=65535 && readable_bytes(p,n);
reads bytes(p,n);
modifies nothing;
ensures !result || (result>0 && result<n && load8(p)==n-1 && !load8(p+result));
fn nt12_point_formats(p,n) {
    if n<2 || load8(p)!=n-1 {return 0;}
    let i=1;
    invariant i>=1 && i<=n;
    decreases n-i;
    while i<n {
        if !load8(p+i) {return i;}
        i=i+1;
    }
    return 0;
}

requires n>=0 && n<=65535 && readable_bytes(p,n);
requires at>=0 && at<=n;
reads bytes(p,n);
modifies nothing;
ensures result>= -1 && result<=65535;
ensures (result<0)==(at+2>n);
ensures result<0 || result==256*load8(p+at)+load8(p+at+1);
fn nt12_read16(p,n,at) {
    if at+2>n {return -1;}
    return nt12_u16(p+at);
}

// Non-ALPN extensions return zero on success. A positive result is
// the single negotiated ALPN protocol, and -1 reports a malformed value.
requires n>=0 && n<=65535 && readable_bytes(p,n);
requires mask>=0 && mask<=3;
reads bytes(p,n);
modifies nothing;
ensures result== -1 || (result>=0 && result<=2 && (result&mask)==result);
ensures result<0 || (bit==16)==(result>0);
ensures result<0 || bit!=1 || (n==1 && !load8(p));
ensures result<0 || bit!=2 || n==0;
ensures result<0 || bit!=4 || (n==0 && identity==1);
fn nt12_option(identity,mask,bit,p,n) {
    if bit==1 {
        if n!=1 || load8(p)!=0 {return -1;}
    }else if bit==2 {
        if n {return -1;}
    }else if bit==4 {
        if n || identity!=1 {return -1;}
    }else if bit==8 {
        if !nt12_point_formats(p,n) {return -1;}
    }else if bit==16 {
        return nt_alpn_choice(mask,p,n);
    }else {return -1;}
    return 0;
}
fn nt12_fresh_extension(seen,type) {
    let bit=nt12_extension_bit(type);
    if seen&bit {return 0;}
    return bit;
}
fn nt12_extensions_ok(seen,mask,alpn) {
    return (seen&3)==3 && (mask!=2 || alpn==2);
}

// The session provides a 1 MiB message area. The memory frame allows
// 65535 bytes plus one maximal point-format list. The inner size check
// proves the narrower bound against the received vector on every step.
requires n>=0 && n<=65535 && readable_bytes(p,65791);
requires mask>=0 && mask<=3;
reads bytes(p,65791);
modifies nothing;
ensures result== -1 || (n>=9 && result>=0 && result<=2 && (result&mask)==result);
ensures mask!=2 || result== -1 || result==2;
fn nt12_options(identity,mask,p,n) {
    if n<9 {return -1;}
    let seen=0;
    let alpn=0;
    let at=0;
    invariant at>=0 && at<=n && at<=65535;
    invariant seen>=0 && seen<=31;
    invariant alpn>=0 && alpn<=2 && (alpn&mask)==alpn;
    decreases 31-seen;
    while at<n {
        let bit=nt12_fresh_extension(seen,nt12_read16(p,n,at));
        if !bit || at+4>n {return -1;}
        seen=seen|bit;
        let size=nt12_read16(p,n,at+2);
        if size<0 || size>256 || at+4+size>n {return -1;}
        at=at+4;
        assert at>=4 && at<=65535 && size>=0 && size<=256 && at+size<=n;
        let choice=nt12_option(identity,mask,bit,p+at,size);
        if choice<0 {return -1;}
        if choice {alpn=choice;}
        at=at+size;
    }
    if !nt12_extensions_ok(seen,mask,alpn) {return -1;}
    return alpn;
}

// Return the extension offset after checking the variable-length session
// ID, null compression and the exact size of the extension vector.
fn nt12_hello_fields(m,n) {
    if n<53 || nt12_u16(m+4)!=0x0303 {return 0;}
    let at=44+load8(m+38);
    if at>76 || at>n || load8(m+at-3) || nt12_u16(m+at-2)!=n-at {return 0;}
    return at;
}
fn nt12_server_hello(s,m,n) {
    let h=load64(s+8);
    let at=nt12_hello_fields(m,n);
    if !at || nt12_retry_random(m+6) || nt12_downgrade(nt_hello_max(h),cr_load64be(m+30))
        || (at==76 && crypto_equal(m+39,nt_hello_sid(h),32)) {return 0;}
    let suite=nt12_u16(m+at-5);
    if !nt12_suite_ok(suite) || !nt_hello_offers(h,suite) {return 0;}
    let alpn=nt12_options(nt_hello_identity(h),nt_hello_alpn(h),m+at,n-at);
    if alpn<0 {return 0;}
    store64(s+16,suite);
    store64(s+24,alpn);
    cr_copy(nt12_random(s),m+6,32);
    // The borrowed ClientHello is immutable. Start the selected hash here
    // and append the ServerHello itself in the common message dispatcher.
    return cr_kdf_init(nt12_digest(suite),nt12_transcript(s))
        && nt12_append(s,nt_hello_bytes(h),nt_hello_size(h));
}

// Certificate lists contain DER blobs with uint24 lengths. The verifier
// copies its result and borrows these views only for the duration of a call.
requires n>=0 && n<=1048576 && at>=0 && at<=n && readable_bytes(m,n);
reads bytes(m,n);
modifies nothing;
ensures !result || (result>=1 && result<=1048573 && at+3+result<=n);
fn nt12_entry(m,n,at) {
    if at+3>n {return 0;}
    let size=nt12_u24(m+at);
    if at+3+size>n {return 0;}
    return size;
}

requires n>=0 && n<=1048576 && readable_bytes(m,n);
requires writable_bytes(chain,256) && disjoint_bytes(chain,256,m,n);
reads bytes(m,n);
modifies bytes(chain,256);
ensures result>=0 && result<=16;
ensures !result || n>=11;
fn nt12_chain(m,n,chain) {
    if n<11 || nt12_u24(m+4)!=n-7 {return 0;}
    let count=0;
    let at=7;
    invariant count>=0 && count<=16;
    invariant at>=7 && at<=n && at<=1048576;
    decreases n-at;
    while at<n {
        if count>=16 {return 0;}
        let size=nt12_entry(m,n,at);
        if !size {return 0;}
        store64(chain+16*count,m+at+3);
        store64(chain+16*count+8,size);
        count=count+1;
        at=at+3+size;
    }
    return count;
}
fn nt12_certificate(s,m,n) {
    let h=load64(s+8);
    let chain=nt12_work(s);
    let count=nt12_chain(m,n,chain);
    return count && tls_verify_chain(chain,count,nt_hello_trust(h),nt_hello_host(h),
        nt_hello_host_size(h),nt_hello_now(h),nt12_authkey(s));
}

// RFC 8422 permits Ed25519 for ECDHE_ECDSA. For TLS 1.2 an ECDSA
// hash is independent of the certificate's curve (RFC 8446 section 4.2.3).
fn nt12_signature_ok(suite,kind,scheme) {
    if nt12_rsa(suite) {
        return kind==1 && (scheme==0x0401 || scheme==0x0501 || scheme==0x0601
            || scheme==0x0804 || scheme==0x0805 || scheme==0x0806);
    }
    if !nt12_ecdsa(suite) {return 0;}
    if kind==4 {return scheme==0x0807;}
    return (kind==2 || kind==3 || kind==5)
        && (scheme==0x0403 || scheme==0x0503 || scheme==0x0603);
}
fn nt12_group_ok(group,n) {
    return (group==29 && n==32) || (group==23 && n==65);
}
fn nt12_parameter_size(m,n) {
    if n<45 || load8(m+4)!=3 {return 0;}
    let group=nt12_u16(m+5);
    let size=load8(m+7);
    if !nt12_group_ok(group,size) || n<=12+size || (group==23 && load8(m+8)!=4)
        || nt12_u16(m+10+size)!=n-12-size {return 0;}
    return size;
}
fn nt12_server_key(s,m,n) {
    let size=nt12_parameter_size(m,n);
    if !size {return 0;}
    let group=nt12_u16(m+5);
    let scheme=nt12_u16(m+8+size);
    let sn=n-12-size;
    let key=nt12_authkey(s);
    let h=load64(s+8);
    if !nt_hello_signature(h,scheme)
        || !nt12_signature_ok(load64(s+16),tls_verify_key_type(key),scheme) {return 0;}
    let signed=nt12_work(s);
    cr_copy(signed,nt_hello_random(h),32);
    cr_copy(signed+32,nt12_random(s),32);
    cr_copy(signed+64,m+4,4+size);
    let ok=tls_verify_signature12(key,scheme,signed,68+size,m+12+size,sn);
    crypto_wipe(key,1088);
    if !ok {return 0;}
    store64(s+96,group);
    cr_copy(nt12_peer(s),m+8,size);
    return 1;
}

// CertificateRequest can ask for algorithms we do not implement. Parse
// every vector, including each opaque distinguished name, and respond with
// an empty Certificate because there are no client credentials.
requires n>=0 && n<=131333 && readable_bytes(m,n);
reads bytes(m,n);
modifies nothing;
ensures !result || (n>=12 && load8(m+4)>0 && load8(m+4)<=n-11);
fn nt12_request(m,n) {
    if n<12 {return 0;}
    let types=load8(m+4);
    if !types || types>n-11 {return 0;}
    let at=5+types;
    assert at>=6 && at+6<=n;
    let sigs=nt12_u16(m+at);
    if !sigs || (sigs&1) || at+4+sigs>n {return 0;}
    at=at+2+sigs;
    assert at>=10 && at+2<=n;
    if nt12_u16(m+at)!=n-at-2 {return 0;}
    at=at+2;
    invariant at>=12 && at<=n && at<=131333;
    decreases n-at;
    while at<n {
        if at+2>n {return 0;}
        assert at>=12 && at+2<=n;
        let size=nt12_u16(m+at);
        if !size || at+2+size>n {return 0;}
        at=at+2+size;
    }
    return 1;
}

// Generate a fresh key for the authenticated group. crypto_p256 checks
// the peer point, and crypto_x25519 rejects an all-zero shared secret.
// Retry a rejected random P-256 scalar without reducing it modulo n.
fn nt12_exchange(s,secret,pub,shared) {
    let group=load64(s+96);
    if group==29 {
        return crypto_random(secret,32) && crypto_x25519_public(secret,pub)
            && crypto_x25519(secret,nt12_peer(s),shared);
    }
    if group!=23 {return 0;}
    store8(pub,4);
    let i=0;
    while i<4 {
        if !crypto_random(secret,32) {return 0;}
        if crypto_p256_public(secret,pub+1) {return crypto_p256(secret,nt12_peer(s)+1,shared);}
        i=i+1;
    }
    return 0;
}
fn nt12_send_handshake(s,m,n,encrypted) {
    return nt12_send_record(s,22,m,n,encrypted) && nt12_append(s,m,n);
}
fn nt12_client_flight(s,requested) {
    let m=nt12_work(s);
    let secret=m+80;
    let shared=m+112;
    let master=m+144;
    if requested {
        nt12_handshake_header(m,11,7);
        cr_fill(m+4,0,3);
        if !nt12_send_handshake(s,m,7,0) {return 0;}
    }
    let size=32;
    if load64(s+96)==23 {size=65;}
    nt12_handshake_header(m,16,5+size);
    store8(m+4,size);
    let ok=nt12_exchange(s,secret,m+5,shared);
    crypto_wipe(secret,32);
    if !ok || !nt12_send_handshake(s,m,5+size,0)
        || !nt12_derive(s,nt_hello_random(load64(s+8)),shared,master) {return 0;}
    // CCS is outside the transcript. Client Finished is the first
    // protected record and is included in the hash for server Finished.
    store8(m,1);
    if !nt12_send_record(s,20,m,1,0) {return 0;}
    nt12_handshake_header(m,20,16);
    return nt12_finished(s,master,0,m+4) && nt12_send_handshake(s,m,16,1)
        && nt12_finished(s,master,1,nt12_expected(s));
}
fn nt12_respond(s,requested) {
    let ok=nt12_client_flight(s,requested);
    // Erase all handshake work, including the master and both hash
    // contexts. Only the expected verify_data and traffic keys remain.
    crypto_wipe(nt12_work(s),2560);
    return ok;
}
