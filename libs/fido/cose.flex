// WebAuthn credentialPublicKey and assertion verification. Restrict key
// shapes to public-only COSE_Key profiles with an explicit algorithm.
import "cbor.flex";
import "../crypto/p256.flex";
import "../crypto/curve25519.flex";
import "../crypto/x509-der.flex";
import "rs256.flex";

fn fido_pub_size(alg) {
    if alg== -7 {return 64;}
    if alg== -8 {return 32;}
    if alg== -257 {return 256;}
    return 0;
}
fn fido_pub_valid(alg,pub) {
    if alg== -7 {return crypto_p256_validate(pub);}
    if alg== -8 {return crypto_ed25519_validate(pub);}
    if alg== -257 {return fido_rs256_valid(pub);}
    return 0;
}
fn fido_key_shape(alg,kty,curve,count) {
    if alg== -7 {return kty==2 && curve==1 && count==5;}
    if alg== -8 {return kty==1 && curve==6 && count==4;}
    return alg== -257 && kty==3 && count==4;
}
fn fido_cose_fields(p,end,out) {
    let alg=fc_num(fc_get(p,end,3),end,0);
    let kty=fc_num(fc_get(p,end,1),end,0);
    let a=fc_get(p,end,-1);let b=fc_get(p,end,-2);
    if !fido_key_shape(alg,kty,fc_num(a,end,0),fc_len(p,end)) {return 0;}
    if alg== -257 {
        let modulus=fc_blob(a,end,256);let e=fc_blob(b,end,3);
        if !modulus || !e || load8(e)!=1 || load8(e+1)!=0 || load8(e+2)!=1 {return 0;}
        cr_copy(out,modulus,256);
    }else {
        let x=fc_blob(b,end,32);if !x {return 0;}
        cr_copy(out,x,32);
        if alg== -7 {
            let y=fc_blob(fc_get(p,end,-3),end,32);if !y {return 0;}
            cr_copy(out+32,y,32);
        }
    }
    if !fido_pub_valid(alg,out) {return 0;}
    return alg;
}
// Write the raw public key into the caller's 256-byte output on success.
// Return the COSE algorithm (-7, -8, -257) or zero.
fn fido_public_key(p,n,out) {
    // The credentialPublicKey within authenticatorData uses CTAP2
    // canonical ordering even when the browser reorders its outer map.
    if !cr_span(out,256) || n>4096 || !fc_canonical(p,n) || fc_type(p,p+n)!=5 {return 0;}
    let w=cr_alloc(256);if !w {return 0;}
    let alg=fido_cose_fields(p,p+n,w);
    if alg {cr_copy(out,w,fido_pub_size(alg));}
    cr_free(w,256);
    return alg;
}

// Verify the exact authenticatorData || clientDataHash. ES256 signatures
// use DER on the wire, Ed25519 signs the concatenation without prehashing.
// Optional raw_out is for OpenSSH's r||s / Ed25519 signature representations.
fn fido_signature(alg,pub,hash,auth,n,sig,sig_n,raw_out) {
    if !fido_pub_size(alg) || !cr_span(pub,fido_pub_size(alg)) || !cr_span(hash,32)
        || n<37 || n>8192 || !cr_span(auth,n) || !cr_span(sig,sig_n)
        || (raw_out && (alg== -257 || !cr_span(raw_out,64))) {return 0;}
    let w=cr_alloc(n+128);if !w {return 0;}
    let msg=w+96;
    cr_copy(msg,auth,n);cr_copy(msg+n,hash,32);
    let ok=0;
    if alg== -8 {
        ok=sig_n==64 && crypto_ed25519_verify(pub,msg,n+32,sig);
        if ok && raw_out {cr_copy(raw_out,sig,64);}
    }else if crypto_sha256(msg,n+32,w) {
        if alg== -7 {
            ok=x509_ecdsa(sig,sig_n,w+32) && crypto_p256_verify(pub,w,w+32);
            if ok && raw_out {cr_copy(raw_out,w+32,64);}
        }else {ok=sig_n==256 && fido_rs256_verify(pub,w,sig);}
    }
    cr_free(w,n+128);
    return ok;
}
