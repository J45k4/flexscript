// Build a contiguous ServerHello flight before adding any record framing.
// The caller keeps the negotiated ClientHello and its configuration live.
import "server12-keys.flex";

fn nts12_auth_ok(suite,kind,scheme) {
    if kind!=1 && kind!=4 && !(kind==2 && scheme==0x0403) {return 0;}
    return nt12_signature_ok(suite,kind,scheme);
}
fn nts12_hello_ok(m,n) {
    return n>=47 && n<=131400 && load8(m)==1 && nt12_u24(m+1)==n-4
        && nt12_u16(m+4)==0x0303 && load8(m+38)<=32 && load8(m+38)<=n-47;
}
fn nts12_parameters(h) {
    if h<=0 || nts_version(h)!=0x0303 || !nts12_hello_ok(nts_hello(h),nts_hello_size(h))
        || !nts_reneg(h) || (nts_group(h)!=29 && nts_group(h)!=23)
        || nts_alpn(h)<0 || nts_alpn(h)>2 || (nts_cache(h) && nts_trust(h))
        || !nts12_auth_ok(nts_suite(h),tls_identity_kind(nts_identity(h)),nts_scheme(h)) {return 0;}
    let ems=nts_extension(h,23);
    return ems && !nt12_u16(ems+2);
}
fn nts12_session(s,h) {
    if !nts_cache(h) {return 1;}
    let sid=nts12_sid(s);
    if nts_resume12(h,nts12_master(s)) {
        if nts_sid_size(h)!=32 {return 0;}
        cr_copy(sid,nts_sid(h),32);
        store64(s+104,1);
        return 1;
    }
    // A new ID must never signal acceptance of the offered session.
    return crypto_random(sid,32) && (nts_sid_size(h)!=32 || !crypto_equal(sid,nts_sid(h),32));
}
fn nts12_downgrade(random,maximum) {
    if maximum>=0x0304 {cr_store64be(random+24,0x444f574e47524401);}
    return random;
}

// Only send the empty SNI acknowledgement and point formats for a full
// handshake. An abbreviated handshake still negotiates ALPN (RFC 7301)
// and acknowledges EMS (RFC 7627) and secure renegotiation (RFC 5746).
fn nts12_extensions(p,reneg,sni,points,alpn,resumed) {
    if reneg {p=nt_ext(p,0xff01,1);store8(p,0);p=p+1;}
    p=nt_ext(p,23,0);
    if sni && !resumed {p=nt_ext(p,0,0);}
    if points && !resumed {
        p=nt_ext(p,11,2);store8(p,1);store8(p+1,0);p=p+2;
    }
    return nt_write_alpn(alpn,p);
}
fn nts12_hello(s,h,m) {
    nt12_put16(m+4,0x0303);
    cr_copy(m+6,nt12_random(s),32);
    let id=0;
    if nts_cache(h) {id=32;cr_copy(m+39,nts12_sid(s),32);}
    store8(m+38,id);
    nt12_put16(m+39+id,nts_suite(h));
    store8(m+41+id,0);
    let ext=m+44+id;
    let end=nts12_extensions(ext,nts_reneg(h),nts_sni(h),nts_extension(h,11),
        nts_alpn(h),load64(s+104));
    nt12_put16(ext-2,end-ext);
    nt12_handshake_header(m,2,end-m);
    return end-m;
}

fn nts12_cert_end(at,size) {
    if at<7 || at>262140 || size<1 || size>262134 {return 0;}
    let end=at+3+size;
    if end>262144 {return 0;}
    return end;
}
fn nts12_certificate(m,chain,count) {
    if count<1 || count>16 {return 0;}
    let at=7;
    let i=0;
    while i<count {
        let p=load64(chain+16*i);
        let size=load64(chain+16*i+8);
        let next=nts12_cert_end(at,size);
        if !next || !cr_span(p,size) {return 0;}
        ct13_put24(m+at,size);
        cr_copy(m+at+3,p,size);
        at=next;
        i=i+1;
    }
    ct13_put24(m+4,at-7);
    nt12_handshake_header(m,11,at);
    return at;
}
fn nts12_share(group,secret,pub) {
    if group==29 {
        if crypto_random(secret,32) && crypto_x25519_public(secret,pub) {return 32;}
        return 0;
    }
    if group!=23 {return 0;}
    store8(pub,4);
    // Rejection-sample a fresh scalar, without bias from a reduction.
    let attempt=0;
    while attempt<4 {
        if !crypto_random(secret,32) {return 0;}
        if crypto_p256_public(secret,pub+1) {return 65;}
        attempt=attempt+1;
    }
    return 0;
}
fn nts12_params(m,group,size) {
    store8(m+4,3);
    nt12_put16(m+5,group);
    store8(m+7,size);
    return 4+size;
}
fn nts12_server_key(s,h,m) {
    let group=nts_group(h);
    let size=nts12_share(group,nts12_secret(s),m+8);
    if !size {return 0;}
    let params=nts12_params(m,group,size);
    let signed=nt12_work(s);
    cr_copy(signed,nts_random(h),32);
    cr_copy(signed+32,nt12_random(s),32);
    cr_copy(signed+64,m+4,params);
    let scheme=nts_scheme(h);
    let sn=tls_identity_sign(nts_identity(h),scheme,signed,64+params,m+8+params,1024);
    crypto_wipe(signed,64+params);
    if sn<1 || sn>1024 {return 0;}
    nt12_put16(m+4+params,scheme);
    nt12_put16(m+6+params,sn);
    nt12_handshake_header(m,12,8+params+sn);
    return 8+params+sn;
}

// Bounds excluding record framing: ServerHello <= 110, Certificate
// <= 262144, ServerKeyExchange <= 1101, CertificateRequest <= 4096,
// ServerHelloDone = 4. A resumed flight here contains only ServerHello.
fn nts12_build(s,h,m) {
    let n=nts12_hello(s,h,m);
    if load64(s+104) {return n;}
    let id=nts_identity(h);
    let k=nts12_certificate(m+n,tls_identity_chain(id),tls_identity_count(id));
    if !k {return 0;}
    n=n+k;
    k=nts12_server_key(s,h,m+n);
    if !k {return 0;}
    n=n+k;
    if nts_trust(h) {
        k=nts_mtls_request(0x0303,m+n,4096);
        if k<12 || k>4096 {return 0;}
        n=n+k;
    }
    nt12_handshake_header(m+n,14,4);
    return n+4;
}
// During the first flight only, the wire queue extends into the otherwise
// idle reassembly area. Feed cannot reuse it until all output has drained.
fn nts12_records(n) {return (n>>14)+((n&16383)!=0);}
fn nts12_frame_size(n) {
    if n<1 || n>270336 {return 0;}
    return n+5*nts12_records(n);
}
fn nts12_initial(mutual,resumed) {
    if resumed {
        if mutual {return 0;}
        return 6;
    }
    if mutual {return 1;}
    return 2;
}
fn nts12_queue(s,p,n) {
    let total=nts12_frame_size(n);
    if !total || load64(s+32) || load64(s+40) {return 0;}
    let q=nt12_wire(s);
    while n>0 {
        let k=nt12_take(16384,n);
        q=nt12_record_header(q,22,k);
        cr_copy(q,p,k);
        q=q+k;p=p+k;n=n-k;
    }
    store64(s+40,total);
    return 1;
}
fn nts12_start(s,h) {
    if !crypto_random(nt12_random(s),32) || !nts12_session(s,h)
        || !cr_kdf_init(nt12_digest(nts_suite(h)),nt12_transcript(s))
        || !nts12_note(s,nts_hello(h),nts_hello_size(h)) {return 0;}
    nts12_downgrade(nt12_random(s),nts_max_version(h));
    let flight=nts12_archive(s)+load64(s+112);
    let n=nts12_build(s,h,flight);
    if !n || !nts12_note(s,flight,n) || !nts12_queue(s,flight,n) {return 0;}
    if !nts_trust(h) {crypto_wipe(flight,n);}
    if load64(s+104) {
        if !nts12_expand(s) || !nts12_send_finished(s) || !nts12_expect(s) {return 0;}
        // The abbreviated exchange needs only verify_data and traffic
        // keys from here on. It never renews the cached session lifetime.
        crypto_wipe(nt12_work(s),2560);
    }
    let phase=nts12_initial(nts_trust(h),load64(s+104));
    store64(s,phase);
    return phase!=0;
}
