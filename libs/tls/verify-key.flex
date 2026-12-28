// A 1088-byte public key owns all its bytes. EC and Ed25519 store the
// raw point at +8. RSA stores two words (modulus size, exponent) followed
// by at most 1024 big-endian modulus bytes at +24. Unused bytes are zero.
import "verify-algorithms.flex";
import "../crypto/x509.flex";
import "../crypto/rsa.flex";
import "../crypto/p384.flex";
import "../crypto/p521.flex";

fn tls_verify_key_type(key) {
    if !cr_span(key,1088) {return 0;}
    return tv_key_type(load64(key));
}

fn tv_rsa_key(p,end,key) {
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    let exp=x509_end(p,end,2);
    if !exp || x509_end(exp,end,2)!=end {return 0;}
    let m=x509_body(p);
    let b=x509_body(exp);
    if !x509_uint(m,exp-m,0) || !x509_uint(b,end-b,0) {return 0;}
    if !load8(m) {m=m+1;}
    if !load8(b) {b=b+1;}
    let mn=exp-m;
    if mn>1024 || end-b>4 {return 0;}
    let e=0;
    while b<end {e=256*e+load8(b);b=b+1;}
    if !crypto_rsa_public_valid(m,mn,e) {return 0;}
    store64(key,1);
    store64(key+8,mn);
    store64(key+16,e);
    cr_copy(key+24,m,mn);
    return 1;
}

// SubjectPublicKeyInfo contents. Validate all keys, including the leaf.
fn tv_public_key(p,end,key) {
    let bits=x509_end(p,end,48);
    if !bits {return 0;}
    let tag=tv_key_algorithm(x509_body(p),bits);
    if tag==0x0403 || tag==0x0807 {return x509_public_key(p,end,key);}
    if !tag || x509_end(bits,end,3)!=end {return 0;}
    let b=x509_body(bits);
    if b>=end || load8(b)!=0 {return 0;}
    b=b+1;
    if tag==1 {return tv_rsa_key(b,end,key);}
    let size=96;
    if tag==0x0603 {size=132;}
    if end-b!=size+1 || load8(b)!=4 {return 0;}
    if size==96 {
        if !crypto_p384_validate(b+1) {return 0;}
    }else if !crypto_p521_validate(b+1) {return 0;}
    store64(key,tag);
    cr_copy(key+8,b+1,size);
    return 1;
}

fn tv_scalar_size(p,n,width) {
    if !x509_uint(p,n,0) {return 0;}
    // P-521 has only one significant bit in the leading byte.
    if width==66 && (n>66 || (n==66 && load8(p)>1)) {return 0;}
    if !load8(p) {n=n-1;}
    if n>width {return 0;}
    return n;
}

fn tv_scalar(p,end,out,width) {
    let n=tv_scalar_size(p,end-p,width);
    if !n {return 0;}
    cr_fill(out,0,width-n);
    cr_copy(out+width-n,end-n,n);
    return 1;
}

fn tv_ecdsa(p,n,out,width) {
    if n<8 || n>139 || (width==48 && n>104) || x509_end(p,p+n,48)!=p+n {return 0;}
    let r=x509_body(p);
    let s=x509_end(r,p+n,2);
    if !s || x509_end(s,p+n,2)!=p+n {return 0;}
    return tv_scalar(x509_body(r),s,out,width) && tv_scalar(x509_body(s),p+n,out+width,width);
}

// FIPS 186 ECDSA uses the leftmost min(order_bits, hash_bits) bits.
// P-521 always receives a 64-byte digest. Its order exceeds all three
// digest widths, so left-padding with zeros preserves the full integer.
fn tv_ec_padding(kind,scheme) {
    if kind==5 && scheme==0x0403 {return 32;}
    if (kind==3 && scheme==0x0403) || (kind==5 && scheme==0x0503) {return 16;}
    return 0;
}
fn tv_ec_digest(kind,scheme,msg,n,out) {
    let zeros=tv_ec_padding(kind,scheme);
    cr_fill(out,0,zeros);out=out+zeros;
    if scheme==0x0403 {return crypto_sha256(msg,n,out);}
    if scheme==0x0503 {return crypto_sha384(msg,n,out);}
    return scheme==0x0603 && crypto_sha512(msg,n,out);
}

fn tv_verify(key,scheme,msg,n,sig,sn,independent) {
    let kind=tls_verify_key_type(key);
    if !tv_scheme_allowed(kind,scheme,independent) || !cr_span(msg,n) || !cr_span(sig,sn) {return 0;}
    if kind==1 {
        let mn=load64(key+8);
        return mn>=1 && mn<=1024 && crypto_rsa_verify(key+24,mn,load64(key+16),scheme,msg,n,sig,sn);
    }
    if kind==4 || (kind==2 && scheme==0x0403) {
        return crypto_x509_verify_signature(key,scheme,msg,n,sig,sn);
    }
    // 132 bytes for two P-521 scalars, then a word-aligned SHA-2 digest.
    let tmp=cr_alloc(200);
    if !tmp {return 0;}
    let digest=tmp+136;
    let ok=tv_ec_digest(kind,scheme,msg,n,digest);
    if kind==2 {
        ok=ok && x509_ecdsa(sig,sn,tmp) && crypto_p256_verify(key+8,digest,tmp);
    }else if kind==3 {
        ok=ok && tv_ecdsa(sig,sn,tmp,48) && crypto_p384_verify(key+8,digest,tmp);
    }else {
        ok=ok && kind==5 && tv_ecdsa(sig,sn,tmp,66) && crypto_p521_verify(key+8,digest,tmp);
    }
    cr_free(tmp,200);
    return ok;
}

// Verify the exact un-hashed message. The TLS state machine separately
// enforces its advertised algorithms and forbids PKCS #1 v1.5 in TLS 1.3.
fn tls_verify_signature(key,scheme,msg,n,sig,sn) {
    return tv_verify(key,scheme,msg,n,sig,sn,0);
}

fn tls_verify_signature12(key,scheme,msg,n,sig,sn) {
    return tv_verify(key,scheme,msg,n,sig,sn,1);
}
