// One unencrypted private key. DER may identify its own format. A PEM
// label additionally commits the enclosed DER to exactly that format.
import "identity-rsa.flex";
import "verify-key.flex";
import "trust-memory.flex";

// 1 = PKCS #8 PrivateKeyInfo, 2 = PKCS #1 RSAPrivateKey,
// 3 = RFC 5915 ECPrivateKey. Each version must be a minimal INTEGER.
fn tid_format(p,end) {
    if end-p<4 || load8(p)!=2 || load8(p+1)!=1 {return 0;}
    let version=load8(p+2);let tag=load8(p+3);
    if !version && tag==48 {return 1;}
    if !version && tag==2 {return 2;}
    if version==1 && tag==4 {return 3;}
    return 0;
}

// Both supported curves use a 32-byte secret. Retain the scalar or
// seed only after matching the independently derived public key.
fn tid_curve_key(secret,pub,key) {
    let point=key+32;let ok=0;
    if load64(pub)==0x0403 {
        ok=crypto_p256_public(secret,point) && crypto_equal(point,pub+8,64);
    }else if load64(pub)==0x0807 {
        ok=crypto_ed25519_public(secret,point) && crypto_equal(point,pub+8,32);
    }
    crypto_wipe(point,64);
    if ok {cr_copy(key,secret,32);}
    return ok;
}

// [0] EXPLICIT namedCurve prime256v1, [1] EXPLICIT uncompressed
// publicKey BIT STRING. The curve may be inherited from PKCS #8.
fn tid_prime256(p,end) {
    return end-p>=12 && cr_load32be(p)==0xa00a0608 && cr_load64be(p+4)==0x2a8648ce3d030107;
}
fn tid_ec_point(p,end,point) {
    return end-p==70 && cr_load32be(p)==0xa1440342 && load8(p+4)==0 && load8(p+5)==4
        && crypto_equal(p+6,point,64);
}
fn tid_ec_key(p,end,pub,key,wrapped) {
    if load64(pub)!=0x0403 || end-p<34 || load8(p)!=4 || load8(p+1)!=32 {return 0;}
    let secret=p+2;p=p+34;
    if tid_prime256(p,end) {p=p+12;}
    else if !wrapped {return 0;}
    if p!=end && !tid_ec_point(p,end,pub+8) {return 0;}
    return tid_curve_key(secret,pub,key);
}

fn tid_pkcs8(p,end,pub,key) {
    let octets=x509_end(p,end,48);
    if !octets || x509_end(octets,end,4)!=end {return 0;}
    let tag=tv_key_algorithm(x509_body(p),octets);
    if !tag || tag!=load64(pub) {return 0;}
    p=x509_body(octets);
    if tag==0x0807 {
        // RFC 8410 CurvePrivateKey is itself an OCTET STRING.
        return end-p==34 && load8(p)==4 && load8(p+1)==32 && tid_curve_key(p+2,pub,key);
    }
    if x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    let format=tid_format(p,end);
    if tag==1 {return format==2 && tid_rsa_key(p+3,end,pub,key);}
    return tag==0x0403 && format==3 && tid_ec_key(p+3,end,pub,key,1);
}

fn tid_key_der(p,n,label,pub,key) {
    let end=p+n;
    if n<1 || x509_end(p,end,48)!=end {return 0;}
    p=x509_body(p);
    let format=tid_format(p,end);
    if !format || (label && label!=format) {return 0;}
    if format==1 {return tid_pkcs8(p+3,end,pub,key);}
    if format==2 {return tid_rsa_key(p+3,end,pub,key);}
    return tid_ec_key(p+3,end,pub,key,0);
}

fn tid_begin(p,n) {
    if n==27 && crypto_equal(p,"-----BEGIN PRIVATE KEY-----",27) {return 1;}
    if n==31 && crypto_equal(p,"-----BEGIN RSA PRIVATE KEY-----",31) {return 2;}
    if n==30 && crypto_equal(p,"-----BEGIN EC PRIVATE KEY-----",30) {return 3;}
    return 0;
}
fn tid_end(p,n,label) {
    if label==1 {return n==25 && crypto_equal(p,"-----END PRIVATE KEY-----",25);}
    if label==2 {return n==29 && crypto_equal(p,"-----END RSA PRIVATE KEY-----",29);}
    return label==3 && n==28 && crypto_equal(p,"-----END EC PRIVATE KEY-----",28);
}

// Compact the body into the same owned buffer. The original memory or
// file bytes never survive in the returned handle. Reject all nonblank
// lines outside the block, including extra keys and encryption headers.
fn tid_key(p,n,pub,key) {
    if load8(p)==48 {return tid_key_der(p,n,0,pub,key);}
    let at=0;let label=0;let closed=0;let used=0;
    while at<n {
        let line=p+at;
        let size=tt_line(line,n-at);
        if size<0 {return 0;}
        at=at+size+(size<n-at);
        while size && tt_space(load8(line)) {line=line+1;size=size-1;}
        while size && tt_space(load8(line+size-1)) {size=size-1;}
        if size {
            if closed {return 0;}
            if !label {
                label=tid_begin(line,size);
                if !label {return 0;}
            }else if tid_end(line,size,label) {closed=1;}
            else {
                let added=tt_compact(p+used,n-used,line,size);
                if added<0 {return 0;}
                used=used+added;
            }
        }
    }
    if !closed {return 0;}
    let bytes=crypto_unbase64(p,used,p,used);
    return bytes>0 && tid_key_der(p,bytes,label,pub,key);
}
