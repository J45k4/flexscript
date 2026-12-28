// Verification and stored credential records have no HID dependency.
// Both the authenticator and the relying party bind an assertion to the
// exact RP ID. Verifiers must obtain that ID from trusted configuration.
import "cose.flex";
import "../auth/policy.flex";

fn fido_rp_len(rp) {
    let n=fc_strlen(rp,255);
    if n<1 || !fc_utf8(rp,n) {return 0;}
    let i=0;
    while i<n {
        let c=load8(rp+i);
        if c<33 || c==127 {return 0;}
        i=i+1;
    }
    return n;
}
fn fido_flags(flags,creating,uv) {
    return (creating==0 || creating==1) && (uv==0 || uv==1)
        && auth_passkey_flags(flags,creating) && !(flags&34) && (!uv || (flags&4)!=0);
}
fn fido_auth_header(rp,data,n,creating,uv) {
    let rn=fido_rp_len(rp);
    if !rn || n<37 || n>8192 || !cr_span(data,n) || !fido_flags(load8(data+32),creating,uv) {return 0;}
    let hash=cr_alloc(32);if !hash {return 0;}
    let ok=crypto_sha256(rp,rn,hash) && crypto_equal(hash,data,32);
    cr_free(hash,32);
    return ok;
}
fn fido_extensions(flags,p,end) {
    if !(flags&128) {return p==end;}
    return fc_type(p,end)==5 && fc_valid(p,end-p);
}
fn fido_verified_counter(previous,current,verified) {
    if verified!=1 || !auth_passkey_counter(previous,current) {return -1;}
    return current;
}
// Returns a verified counter (zero is valid), or -1. Require the caller
// to check challenge freshness and atomically persist the returned value.
fn fido_verify_assertion(rp,alg,pub,hash,data,n,sig,sig_n,uv,previous) {
    if !fido_auth_header(rp,data,n,0,uv) || !fido_extensions(load8(data+32),data+37,data+n) {return -1;}
    return fido_verified_counter(previous,cr_load32be(data+33),
        fido_signature(alg,pub,hash,data,n,sig,sig_n,0));
}

// Verify the two device algorithms after conversion to the 72-byte
// compact form. The caller checks the signed flags, UP/UV and counter
// policy before granting access. No extension bytes can be represented.
fn fido_compact_signature(alg,pub,rp_hash,hash,raw) {
    if !cr_span(rp_hash,32) || !cr_span(hash,32) || !cr_span(raw,72)
        || (load8(raw+64)&128) || load8(raw+69) || load8(raw+70) || load8(raw+71) {return 0;}
    let w=cr_alloc(101);if !w {return 0;}
    cr_copy(w,rp_hash,32);cr_copy(w+32,raw+64,5);cr_copy(w+37,hash,32);
    let ok=0;
    if alg== -7 {ok=crypto_sha256(w,69,w+69) && crypto_p256_verify(pub,w+69,raw);}
    else if alg== -8 {ok=crypto_ed25519_verify(pub,w,69,raw);}
    cr_free(w,101);return ok;
}

// A credential owns a copy of the exact registration authenticatorData.
// Word fields are algorithm, credential ID length, COSE length, data length,
// then the validated public key (256 bytes), NUL RP ID and original bytes.
fn fido_cred_alg(c) {return load64(c);}
fn fido_cred_id_len(c) {return load64(c+8);}
fn fido_cred_cose_len(c) {return load64(c+16);}
fn fido_cred_size(c) {return load64(c+24);}
fn fido_cred_pub(c) {return c+32;}
fn fido_cred_rp(c) {return c+288;}
fn fido_cred_data(c) {return c+544;}
fn fido_cred_flags(c) {return load8(fido_cred_data(c)+32);}
fn fido_cred_counter(c) {return cr_load32be(fido_cred_data(c)+33);}
fn fido_cred_id(c) {return fido_cred_data(c)+55;}
fn fido_cred_cose(c) {return fido_cred_id(c)+fido_cred_id_len(c);}
fn fido_cred_free(c) {
    if c>0 {cr_free(c,544+fido_cred_size(c));}
    return 0;
}
fn fido_cred_extent(n,id_n) {
    return n>=57 && n<=8192 && id_n>=1 && id_n<=1024 && id_n<n-55;
}
fn fido_cred_parse(rp,data,n,uv) {
    if n<57 || !fido_auth_header(rp,data,n,1,uv) {return 0;}
    let id_n=(load8(data+53)<<8)|load8(data+54);
    if !fido_cred_extent(n,id_n) {return 0;}
    let cose=data+55+id_n;let end=data+n;
    let tail=fc_next(cose,end);
    if !tail || !fido_extensions(load8(data+32),tail,end) {return 0;}
    let c=cr_alloc(544+n);if !c {return 0;}
    let alg=fido_public_key(cose,tail-cose,fido_cred_pub(c));
    if !alg {return cr_free(c,544+n);}
    store64(c,alg);store64(c+8,id_n);store64(c+16,tail-cose);store64(c+24,n);
    cr_copy(fido_cred_rp(c),rp,fido_rp_len(rp)+1);
    cr_copy(fido_cred_data(c),data,n);
    return c;
}
