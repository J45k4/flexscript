// Native TLS signing identities. The handle owns the leaf-first chain
// and all key material. Construction and signing have no shared scratch.
import "identity-chain.flex";
import "identity-key.flex";
import "../crypto/tls13-auth.flex";

fn tid_cert_limit() {return 524288;}
fn tid_key_limit() {return 65536;}
fn tid_input(cert,cn,key,kn) {
    return cn>=1 && cn<=tid_cert_limit() && kn>=1 && kn<=tid_key_limit()
        && cr_span(cert,cn) && cr_span(key,kn);
}
fn tid_bind(id,p,n) {
    if p && tid_key(p,n,tid_public(id),tid_secret(id)) {return id;}
    return tls_identity_free(id);
}

// Borrow both inputs through the call. Decode the key in a private copy
// so the caller may supply read-only PEM or DER and wipe it afterwards.
fn tls_identity_memory(cert,cn,key,kn) {
    if !tid_input(cert,cn,key,kn) {return 0;}
    let id=tid_chain(cert,cn);
    if !id {return 0;}
    let copy=cr_alloc(kn);
    if copy {cr_copy(copy,key,kn);}
    id=tid_bind(id,copy,kn);
    cr_free(copy,kn);
    return id;
}

// Linux x86-64. Open each configured path once, allowing deployment
// symlinks. Require a regular file, stable size/mtime/ctime and exact EOF.
// The leading word holds the size, the extra byte permits an EOF probe.
fn tid_read(fd,st,limit) {
    if syscall(5,fd,st,0,0,0,0) {return 0;}
    let n=tt_regular(st,limit);
    if !n {return 0;}
    let p=cr_alloc(n+9);
    if !p {return 0;}
    if !tt_read(fd,p+8,n) || !tt_unchanged(fd,st) {return cr_free(p,n+9);}
    store64(p,n);
    return p;
}
fn tid_file_free(p) {
    if p {cr_free(p,load64(p)+9);}
    return 0;
}
fn tid_file(path,limit) {
    let st=cr_alloc(288);if !st {return 0;}
    let fd=tt_open(-100,path);let p=0;
    if fd>=0 {
        p=tid_read(fd,st,limit);
        if syscall(3,fd,0,0,0,0,0) {p=tid_file_free(p);}
    }
    cr_free(st,288);
    return p;
}
fn tls_identity_load(cert_path,key_path) {
    if !cr_span(cert_path,1) || !cr_span(key_path,1) {return 0;}
    let cert=tid_file(cert_path,tid_cert_limit());
    if !cert {return 0;}
    let id=tid_chain(cert+8,load64(cert));
    tid_file_free(cert);
    if !id {return 0;}
    let key=tid_file(key_path,tid_key_limit());
    if !key {return tls_identity_free(id);}
    id=tid_bind(id,key+8,load64(key));
    tid_file_free(key);
    return id;
}

// The TLS engine selects the scheme for its protocol version. In
// particular, PKCS #1 v1.5 signatures are only for TLS 1.2. ECDSA's
// exact DER size is available only after computing both scalars.
fn tid_minimum(kind,scheme,k) {
    if !tv_scheme_allowed(kind,scheme,0) {return 0;}
    if kind==1 && sir_width(k) {return k;}
    if kind==2 {return 8;}
    if kind==4 {return 64;}
    return 0;
}
fn tid_sign_input(id,size,msg,n,out,capacity) {
    return capacity>0 && cr_span(out,capacity) && cr_span(msg,n)
        && !cr_overlap(out,capacity,msg,n) && !cr_overlap(id,size,out,capacity)
        && !cr_overlap(id,size,msg,n);
}
fn tid_ecdsa(key,msg,n,sig) {
    let hash=sig+72;let raw=hash+32;
    if !crypto_sha256(msg,n,hash) || !crypto_p256_sign(key,hash,raw) {return 0;}
    let r=ct13_der_scalar(sig+2,raw);
    let s=ct13_der_scalar(sig+2+r,raw+32);
    store8(sig,48);store8(sig+1,r+s);
    return 2+r+s;
}
fn tid_candidate(id,scheme,msg,n,sig) {
    let key=tid_secret(id);
    if scheme==0x0807 {return 64*crypto_ed25519_sign(key,msg,n,sig);}
    if scheme==0x0403 {return tid_ecdsa(key,msg,n,sig);}
    return tid_rsa_candidate(key,tid_public(id),scheme,msg,n,sig);
}

// No signature bytes leave private staging until the public verifier
// accepts the exact signature and original, unhashed message.
fn tid_publish(pub,scheme,msg,n,sig,sn,out,capacity) {
    if sn<1 || sn>1024 || sn>capacity || !tls_verify_signature(pub,scheme,msg,n,sig,sn) {return 0;}
    cr_copy(out,sig,sn);
    return sn;
}
fn tls_identity_sign(id,scheme,msg,n,out,capacity) {
    if !id || !tid_sign_input(id,load64(id+8),msg,n,out,capacity) {return 0;}
    let pub=tid_public(id);
    let min=tid_minimum(tls_identity_kind(id),scheme,load64(pub+8));
    if !min || min>capacity {return 0;}
    let sig=cr_alloc(1024);
    if !sig {return 0;}
    let sn=tid_candidate(id,scheme,msg,n,sig);
    let sent=tid_publish(pub,scheme,msg,n,sig,sn,out,capacity);
    cr_free(sig,1024);
    return sent;
}
