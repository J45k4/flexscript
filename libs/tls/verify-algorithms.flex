// AlgorithmIdentifiers for the web client. All arguments are bounded by
// their enclosing DER element. The existing profile supplies Ed25519,
// prime256v1, ecdsa-with-SHA256 and the low-level DER readers.
import "../crypto/x509-der.flex";

// PKCS #1 algorithm arc, including the OBJECT IDENTIFIER tag and length.
fn tv_pkcs1(p,end) {
    if end-p<11 || load8(p)!=6 || load8(p+1)!=9 || cr_load64be(p+2)!=0x2a864886f70d0101 {return 0;}
    return load8(p+10);
}

fn tv_optional_null(p,end) {
    return p==end || (end-p==2 && load8(p)==5 && !load8(p+1));
}

// Every admitted PSS parameter fits in a short DER length.
fn tv_short(p,end,tag) {
    return end-p>=2 && end-p<=129 && load8(p)==tag && load8(p+1)==end-p-2;
}

// SHA-256, SHA-384 or SHA-512. Return the digest length in bytes.
fn tv_sha2(p,end) {
    if end-p<13 || !tv_short(p,end,48) || load8(p+2)!=6 || load8(p+3)!=9 ||
       cr_load64be(p+4)!=0x6086480165030402 || !tv_optional_null(p+13,end) {return 0;}
    let id=load8(p+12);
    if id<1 || id>3 {return 0;}
    return 16+id*16;
}

fn tv_pss_scheme(hash,mgf,salt) {
    if hash!=mgf || hash!=salt {return 0;}
    if hash==32 {return 0x0804;}
    if hash==48 {return 0x0805;}
    if hash==64 {return 0x0806;}
    return 0;
}

// Require explicit hash, MGF1 with the same hash and a digest-sized salt.
// The only allowed trailer field is the DER-omitted default of 1.
fn tv_pss(p,end) {
    // Two SHA-2 identifiers (13 bytes each, plus optional NULLs) and
    // 24 bytes of enclosing headers, MGF1 OID and saltLength.
    if end-p<50 || end-p>54 || !tv_short(p,end,48) || load8(p+2)!=160 {return 0;}
    let hn=load8(p+3);
    if hn!=13 && hn!=15 {return 0;}
    let mgf=p+4+hn;
    let salt=end-5;
    if !tv_short(mgf,salt,161) || !tv_short(mgf+2,salt,48) || tv_pkcs1(mgf+4,salt)!=8 ||
       !tv_short(salt,end,162) || !tv_short(salt+2,end,2) {return 0;}
    return tv_pss_scheme(tv_sha2(p+4,mgf),tv_sha2(mgf+15,salt),load8(end-1));
}

// Public-key tags are internal. Use the existing EC/Ed25519 tags so that
// the short-key decoders and verification routines can run unchanged.
fn tv_key_algorithm(p,end) {
    let tag=x509_algorithm(p,end,1);
    if tag {return tag;}
    if end-p==16 && load8(p)==6 && cr_load64be(p+1)==0x072a8648ce3d0201 &&
       load8(p+9)==6 && load8(p+10)==5 && cr_load32be(p+11)==0x2b810400 {
        if load8(p+15)==34 {return 0x0503;}
        if load8(p+15)==35 {return 0x0603;}
    }
    if tv_pkcs1(p,end)==1 && tv_optional_null(p+11,end) {return 1;}
    return 0;
}

fn tv_signature_algorithm(p,end) {
    let scheme=x509_algorithm(p,end,0);
    if scheme {return scheme;}
    if end-p==10 && load8(p)==6 && load8(p+1)==8 {
        let oid=cr_load64be(p+2);
        if oid==0x2a8648ce3d040303 {return 0x0503;}
        if oid==0x2a8648ce3d040304 {return 0x0603;}
    }
    let id=tv_pkcs1(p,end);
    if id==10 {return tv_pss(p+11,end);}
    if id<11 || id>13 || !tv_optional_null(p+11,end) {return 0;}
    return ((id-7)<<8)|1;
}

// A trust anchor's own signature establishes no link. Still require a
// structurally well-formed AlgorithmIdentifier with at most one parameter.
fn tv_anchor_algorithm(p,end) {
    let q=x509_end(p,end,6);
    if !q || !x509_oid(x509_body(p),q) {return 0;}
    return q==end || x509_end(q,end,load8(q))==end;
}

fn tv_key_type(tag) {
    if tag==1 {return 1;}
    if tag==0x0403 {return 2;}
    if tag==0x0503 {return 3;}
    if tag==0x0807 {return 4;}
    if tag==0x0603 {return 5;}
    return 0;
}

// TLS 1.2 and X.509 encode the ECDSA digest independently of the curve.
// TLS 1.3 binds each digest to a particular named curve.
fn tv_scheme_allowed(kind,scheme,independent) {
    if kind==1 {
        return scheme==0x0401 || scheme==0x0501 || scheme==0x0601 ||
               scheme==0x0804 || scheme==0x0805 || scheme==0x0806;
    }
    if kind==4 {return scheme==0x0807;}
    if kind!=2 && kind!=3 && kind!=5 {return 0;}
    if independent {return scheme==0x0403 || scheme==0x0503 || scheme==0x0603;}
    return (kind==2 && scheme==0x0403) || (kind==3 && scheme==0x0503)
        || (kind==5 && scheme==0x0603);
}
