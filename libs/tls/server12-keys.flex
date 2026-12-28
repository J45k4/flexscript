// TLS 1.2 server-side key placement and transcript boundaries. Reuse the
// client's record layout, PRF, transcript snapshots and traffic primitives.
import "server-cache.flex";
import "v12.flex";

// The first 104 bytes match v12-record. Extra words are resumed (104),
// bytes retained for CertificateVerify (112), verified client proof (120).
// The client's peer-share slot holds our ephemeral scalar and the client
// fingerprint instead. Keep the master and session ID out of the scratch
// used for Finished and the 133-byte ServerKeyExchange signature input.
fn nts12_secret(s) {return nt12_peer(s);}
fn nts12_leaf(s) {return nt12_peer(s)+32;}
fn nts12_master(s) {return nt12_work(s)+144;}
fn nts12_sid(s) {return nt12_work(s)+192;}
fn nts12_archive(s) {return nt12_msg(s)+262144;}
fn nts12_archive_size() {return 786432;}

// Commit exactly one complete message (or the contiguous server flight).
// Only mTLS needs the original bytes, up through ClientKeyExchange. The
// first flight is constructed directly at the end of this retained prefix.
fn nts12_grow(have,n) {
    if have<0 || have>nts12_archive_size() || n<4 || n>nts12_archive_size()-have {return 0;}
    return have+n;
}
fn nts12_note(s,p,n) {
    if !nt12_append(s,p,n) {return 0;}
    if nts_trust(load64(s+8)) {
        let have=load64(s+112);
        let next=nts12_grow(have,n);
        if !next {return 0;}
        let q=nts12_archive(s)+have;
        if p!=q {cr_copy(q,p,n);}
        store64(s+112,next);
    }
    return 1;
}

// RFC 5246 section 6.3. The first key and IV belong to the client,
// therefore install them for reads. Both directions start at sequence 0.
fn nts12_install(s,block) {
    let suite=load64(s+16);
    let k=nt12_keylen(suite);
    let v=nt12_ivlen(suite);
    nt12_traffic(nt12_rx(s),block,k,block+2*k,v);
    nt12_traffic(nt12_tx(s),block+k,k,block+2*k+v,v);
    return 1;
}
fn nts12_expand(s) {
    let suite=load64(s+16);
    let seed=nt12_schedule(s)+48;
    let block=seed+64;
    cr_copy(seed,nt12_random(s),32);
    cr_copy(seed+32,nts_random(load64(s+8)),32);
    let ok=nt12_prf(nt12_digest(suite),nts12_master(s),48,"key expansion",13,
        seed,64,block,nt12_blocklen(suite)) && nts12_install(s,block);
    crypto_wipe(nt12_schedule(s),256);
    return ok;
}

// The group and the full handshake length have already been checked
// before reassembly. Accept only the negotiated ECPoint encoding.
fn nts12_point(group,m,n) {
    if group==29 {return n==37 && load8(m+4)==32;}
    return group==23 && n==70 && load8(m+4)==65 && load8(m+5)==4;
}
fn nts12_exchange(s,m,n,shared) {
    let group=load64(s+96);
    if !nts12_point(group,m,n) {return 0;}
    // Both primitives reject invalid inputs. X25519 rejects a zero result
    // and P-256 validates the point before scalar multiplication.
    if group==29 {return crypto_x25519(nts12_secret(s),m+5,shared);}
    return crypto_p256(nts12_secret(s),m+6,shared) && c25519_nonzero(shared);
}
fn nts12_client_key(s,m,n) {
    let shared=nt12_work(s);
    let ok=nts12_exchange(s,m,n,shared);
    crypto_wipe(nts12_secret(s),32);
    // RFC 7627: session_hash ends after ClientKeyExchange. The client's
    // CertificateVerify, if required, is checked against this same prefix.
    let d=nt12_digest(load64(s+16));
    let hash=nt12_schedule(s);
    ok=ok && nts12_note(s,m,n) && nt12_hash(s,hash)
        && nt12_prf(d,shared,32,"extended master secret",22,hash,d,nts12_master(s),48);
    crypto_wipe(shared,32);
    crypto_wipe(hash,48);
    return ok && nts12_expand(s);
}
fn nts12_client_cert(s,m,n) {
    let h=load64(s+8);
    return nts_mtls_certificate(0x0303,m,n,nts_trust(h),nts_now(h),nt12_authkey(s),nts12_leaf(s))
        && nts12_note(s,m,n);
}
fn nts12_client_verify(s,m,n) {
    let size=load64(s+112);
    if !size || !nts_mtls_verify(0x0303,nt12_authkey(s),m,n,nts12_archive(s),size) {return 0;}
    crypto_wipe(nt12_authkey(s),1088);
    crypto_wipe(nts12_archive(s),size);
    store64(s+112,0);
    store64(s+120,1);
    return nt12_append(s,m,n);
}

// ChangeCipherSpec is outside the transcript. On a resumed connection,
// the server sends Finished first. Only that path still needs its hash.
fn nts12_send_finished(s) {
    let m=nt12_work(s);
    store8(m,1);
    if !nt12_send_record(s,20,m,1,0) {return 0;}
    nt12_handshake_header(m,20,16);
    return nt12_finished(s,nts12_master(s),1,m+4)
        && nt12_send_record(s,22,m,16,1)
        && (!load64(s+104) || nt12_append(s,m,16));
}
fn nts12_expect(s) {
    return nt12_finished(s,nts12_master(s),0,nt12_expected(s));
}
// Check the authentication obligation again at the only transition to
// established. There can be no pending CertificateVerify transcript here.
fn nts12_accept(s,m,n,last,mutual) {
    if (mutual!=0)!=(load64(s+120)!=0) || (mutual && load64(s+104)) || load64(s+112) {return 0;}
    return nt12_accept_finished(s,m,n,last);
}
fn nts12_client_finished(s,m,n,last) {
    // The expectation was frozen before the client's CCS. Add the entire
    // protected Finished to the full transcript before the shared verifier
    // erases it. A mismatch destroys this session without emitting output.
    let resumed=load64(s+104);
    if !resumed && !nt12_append(s,m,n) {return 0;}
    if !nts12_accept(s,m,n,last,nts_trust(load64(s+8))) {return 0;}
    if !resumed {
        let h=load64(s+8);
        if !nts12_send_finished(s) {return 0;}
        if nts_cache(h) && !nts_remember12(h,nts12_sid(s),nts12_master(s)) {return 0;}
    }
    crypto_wipe(nt12_work(s),2560);
    return 1;
}
