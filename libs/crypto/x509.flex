// Strict, ordered X.509 v3 server paths for the native TLS client.
// Public inputs are immutable, caller-owned spans valid for the entire call.
// There is no global trust store, ambient clock, network I/O or retained state.
import "x509-extensions.flex";
import "sha2.flex";
import "p256.flex";
import "curve25519.flex";

// Verify an un-hashed message using a 72-byte key from crypto_x509_verify.
// The requested TLS SignatureScheme must match that key. ECDSA signatures
// are DER SEQUENCEs, Ed25519 signatures are exactly 64 raw bytes. Read-only
// inputs can overlap. ECDSA owns and wipes 96 scratch bytes plus the hash
// and curve functions' temporary allocations. Returns 1 only for a valid sig.
fn crypto_x509_verify_signature(keyout,scheme,message,n,sig,sn) {
    if !cr_span(keyout,72) || !cr_span(message,n) || !cr_span(sig,sn) || load64(keyout)!=scheme {return 0;}
    if scheme==0x0807 {return sn==64 && crypto_ed25519_verify(keyout+8,message,n,sig);}
    if scheme!=0x0403 || sn<8 || sn>72 {return 0;}
    let tmp=cr_alloc(96);
    if !tmp {return 0;}
    let ok=x509_ecdsa(sig,sn,tmp) && crypto_sha256(message,n,tmp+64) &&
           crypto_p256_verify(keyout+8,tmp+64,tmp);
    cr_free(tmp,96);
    return ok;
}

// SubjectPublicKeyInfo contents. Require an uncompressed P-256 point or a
// canonical Ed25519 key. Validate even the leaf, which signs no certificate.
fn x509_public_key(p,end,cert) {
    let bits=x509_end(p,end,48);
    if !bits || x509_end(bits,end,3)!=end {return 0;}
    let scheme=x509_algorithm(x509_body(p),bits,1);
    let b=x509_body(bits);
    if !scheme || b>=end || load8(b)!=0 {return 0;}
    b=b+1;
    if scheme==0x0403 {
        if end-b!=65 || load8(b)!=4 || !crypto_p256_validate(b+1) {return 0;}
        b=b+1;
    }else if end-b!=32 || !crypto_ed25519_validate(b) {return 0;}
    store64(cert,scheme);
    cr_copy(cert+8,b,end-b);
    return 1;
}

// Parse exactly one TBSCertificate. The signature covers the original DER
// including its tag and length. Every nested parser is limited by its parent.
fn x509_tbs(p,end,cert,ca,below,host,hn,now) {
    // [0] EXPLICIT INTEGER 2. Versions 1 and 2 have no usable extensions.
    if end-p<5 || load8(p)!=160 || load8(p+1)!=3 || load8(p+2)!=2 ||
       load8(p+3)!=1 || load8(p+4)!=2 {return 0;}
    p=p+5;
    let q=x509_end(p,end,2);
    if !q {return 0;}
    let serial=x509_body(p);
    if q-serial>20 || !x509_uint(serial,q-serial,0) {return 0;}
    x509_range(cert+176,serial,q);
    p=q;
    q=x509_end(p,end,48);
    if !q || x509_algorithm(x509_body(p),q,0)!=load64(cert+136) {return 0;}
    p=q;
    q=x509_end(p,end,48);
    if !q || !x509_name(x509_body(p),q,0) {return 0;}
    x509_range(cert+72,p,q);
    p=q;
    q=x509_end(p,end,48);
    if !q || !x509_validity(x509_body(p),q,now) {return 0;}
    p=q;
    q=x509_end(p,end,48);
    if !q || !x509_name(x509_body(p),q,!ca) {return 0;}
    let empty=x509_body(p)==q;
    x509_range(cert+88,p,q);
    p=q;
    q=x509_end(p,end,48);
    if !q || !x509_public_key(x509_body(p),q,cert) {return 0;}
    return x509_extensions(q,end,cert,ca,below,host,hn,empty);
}

fn x509_parse(p,n,cert,ca,below,host,hn,now) {
    let end=p+n;
    if x509_end(p,end,48)!=end {return 0;}
    let tbs=x509_body(p);
    let alg=x509_end(tbs,end,48);
    if !alg {return 0;}
    let signature=x509_end(alg,end,48);
    if !signature || x509_end(signature,end,3)!=end {return 0;}
    let scheme=x509_algorithm(x509_body(alg),signature,0);
    let sig=x509_body(signature);
    if !scheme || sig>=end || load8(sig)!=0 {return 0;}
    sig=sig+1;
    if scheme==0x0807 {
        if end-sig!=64 {return 0;}
    }else if !x509_ecdsa(sig,end-sig,0) {return 0;}
    store64(cert+136,scheme);
    x509_range(cert+120,sig,end);
    x509_range(cert+104,tbs,alg);
    return x509_tbs(x509_body(tbs),alg,cert,ca,below,host,hn,now);
}

fn x509_link(cert,issuer) {
    if !x509_same(cert+72,issuer+88) {return 0;}
    if load64(cert+160) && load64(issuer+144) && !x509_same(cert+160,issuer+144) {return 0;}
    if load64(cert+192) && (!x509_same(cert+192,issuer+72) || !x509_same(cert+208,issuer+176)) {return 0;}
    return crypto_x509_verify_signature(issuer,load64(cert+136),load64(cert+104),load64(cert+112),
                                        load64(cert+120),load64(cert+128));
}

// The last peer entry may be a byte-for-byte copy of the explicitly trusted
// anchor. Parse the anchor exactly once and apply the same CA constraints to it.
fn x509_path(chain,count,anchor,an,host,hn,now,records) {
    let last=chain+(count-1)*16;
    if load64(last+8)==an && crypto_equal(load64(last),anchor,an) {count=count-1;}
    if !count {return 0;}
    let below=0;
    let i=0;
    while i<=count {
        let p=anchor;
        let n=an;
        if i<count {
            p=load64(chain+i*16);
            n=load64(chain+i*16+8);
        }
        let cert=records+224*i;
        if !x509_parse(p,n,cert,i!=0,below,host,hn,now) {return 0;}
        // Disallow loops, reissued copies of the root, and a leaf reusing a CA key.
        let j=0;
        while j<i {
            if crypto_equal(records+224*j,cert,72) {return 0;}
            j=j+1;
        }
        if i && !x509_link(cert-224,cert) {return 0;}
        if i && !x509_same(cert+72,cert+88) {below=below+1;}
        i=i+1;
    }
    // A non-self-issued CA may itself be the trust anchor. Its issuer is
    // outside this path. Check the self-signature on self-issued roots.
    let root=records+224*count;
    return !x509_same(root+72,root+88) || x509_link(root,root);
}

fn x509_input(p,n,keyout) {
    return n>0 && n<=1048576 && cr_span(p,n) && !cr_overlap(p,n,keyout,72);
}

// Verify a leaf-first array of 1..16 (DER pointer, byte count) word pairs
// against one explicitly trusted DER CA. Certificates are at most 1 MiB.
// host is an ASCII DNS name with no NUL or trailing dot, now is Unix seconds.
// On success write 72 disjoint bytes: store64(0x0403) then raw P-256 x||y,
// or store64(0x0807) then 32 Ed25519 bytes and 32 zero bytes. Failure returns
// 0 and leaves keyout untouched. Scratch is 224*(count+1) bytes, plus the
// signature and curve helpers' own allocations. Nothing escapes the call.
fn crypto_x509_verify(chain,count,anchor,an,host,hn,now,keyout) {
    if count<1 || count>16 || !cr_span(chain,count*16) || !cr_span(keyout,72) ||
       !cr_span(host,hn) || !x509_input(anchor,an,keyout) || cr_overlap(chain,count*16,keyout,72) ||
       cr_overlap(host,hn,keyout,72) || !x509_dns(host,hn,0) {return 0;}
    let i=0;
    while i<count {
        if !x509_input(load64(chain+i*16),load64(chain+i*16+8),keyout) {return 0;}
        i=i+1;
    }
    let size=224*(count+1);
    let records=cr_alloc(size);
    if !records {return 0;}
    let ok=x509_path(chain,count,anchor,an,host,hn,now,records);
    if ok {cr_copy(keyout,records,72);}
    cr_free(records,size);
    return ok;
}
