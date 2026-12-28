// Two-prime PKCS #1 keys and RFC 8017 signature encodings. Reuse the
// SSH private-key layout, blinded CRT branches and recombination. Nothing
// here sends a signature. The TLS caller verifies it with the leaf SPKI.
import "../ssh/identity-rsa.flex";
import "../crypto/rsa.flex";
import "../crypto/x509-der.flex";

// Only minimal, positive DER INTEGERs. Exclude the sign octet from
// both the width bound and the magnitude passed to the limb unpacker.
fn tid_magnitude(p) {
    let b=x509_body(p);
    return b+!load8(b);
}
fn tid_positive(p,n,limit) {
    return x509_uint(p,n,0) && n-!load8(p)<=limit;
}
fn tid_integer(p,end,limit) {
    let q=x509_end(p,end,2);
    if !q {return 0;}
    let b=x509_body(p);
    if !tid_positive(b,q-b,limit) {return 0;}
    return q;
}
fn tid_unpack(p,end,d,width) {
    let q=tid_integer(p,end,width/2);
    if !q {return 0;}
    let b=tid_magnitude(p);
    sir_unpack(d,width,b,q-b);
    return q;
}

// Compare the canonical modulus and exponent to the parsed certificate.
// The public profile already enforces a 2048..8192-bit odd modulus and
// an odd public exponent in [3, 2^32-1].
fn tid_rsa_public(p,end,pub) {
    let exp=tid_integer(p,end,1024);
    if !exp {return 0;}
    let m=tid_magnitude(p);
    if exp-m!=load64(pub+8) || !crypto_equal(m,pub+24,exp-m) {return 0;}
    let next=tid_integer(exp,end,4);
    if !next {return 0;}
    let b=tid_magnitude(exp);let e=0;
    while b<next {e=256*e+load8(b);b=b+1;}
    if e!=load64(pub+16) {return 0;}
    return next;
}

// Validate the supplied dP or dQ even though signing recomputes it.
// For m = p or q require x = d mod (m-1) and e*x mod (m-1) = 1.
// Scratch holds x, order, a product of b+8 bytes, and a residue.
fn tid_rsa_reduction(at,end,d,e,m,b,w) {
    let next=tid_unpack(at,end,w,b);
    if !next || sir_is_one(m,b) {return 0;}
    let order=w+b;let product=w+2*b;let residue=w+4*b;
    crypto_wipe(residue,b);store64(residue,1);
    shk_rsa_sub(order,m,residue,b);
    sir_mod(residue,d,2*b,order,b);
    if !crypto_equal(residue,w,b) {return 0;}
    crypto_wipe(product,b);store64(residue,e);
    sir_product(product,w,b,residue,8);
    sir_mod(residue,product,b+8,order,b);
    if !sir_is_one(residue,b) {return 0;}
    return next;
}

// Enter after the version INTEGER. Keep just k, width, e, p, q, qInv,
// d and n in the shared sir_size() representation.
fn tid_rsa_parts(at,end,pub,key,b,w) {
    let k=load64(pub+8);let e=load64(pub+16);
    let p=key+32;let q=p+b;let iq=q+b;let d=iq+b;let modulus=d+2*b;
    store64(key,k);store64(key+8,b);store64(key+16,e);
    sir_unpack(modulus,2*b,pub+24,k);
    at=tid_unpack(at,end,d,2*b);
    if !at || !(load64(d)&1) {return 0;}
    at=tid_unpack(at,end,p,b);
    if !at || !(load64(p)&1) {return 0;}
    at=tid_unpack(at,end,q,b);
    if !at || !(load64(q)&1) {return 0;}
    at=tid_rsa_reduction(at,end,d,e,p,b,w);
    if !at {return 0;}
    at=tid_rsa_reduction(at,end,d,e,q,b,w);
    return at && tid_unpack(at,end,iq,b)==end && sir_consistent(p,q,iq,d,modulus,b,w);
}
fn tid_rsa_key(at,end,pub,key) {
    if load64(pub)!=1 {return 0;}
    at=tid_rsa_public(at,end,pub);
    let b=sir_width(load64(pub+8));
    if !at || !b {return 0;}
    let w=cr_alloc(5*b);if !w {return 0;}
    let ok=tid_rsa_parts(at,end,pub,key,b,w);
    cr_free(w,5*b);
    return ok;
}

// EMSA-PSS, emBits = modBits-1. For a leading 01 modulus byte, prepend
// a zero to the one-byte-shorter encoded message before exponentiation.
// The TLS salt is h random bytes. M' (136 bytes) and MGF1 scratch
// (132 bytes) can share the same space after H has been written.
fn tid_pss_finish(em,k,first) {
    let db=em+(first==1);
    if first==1 {store8(em,0);}
    store8(db,load8(db)&cr_rsa_pss_mask(first));
    store8(em+k-1,188);
    return 1;
}
fn tid_rsa_pss(em,k,first,h,msg,n,tmp) {
    let db=em+(first==1);
    let dn=cr_rsa_pss_db_size(k,first,h);
    let pad=dn-h-1;
    let salt=db+pad+1;
    cr_fill(db,0,pad);store8(db+pad,1);
    if !crypto_random(salt,h) || !cr_rsa_hash(h,msg,n,tmp+8) {return 0;}
    let size=cr_rsa_pss_input(tmp,salt,h);
    if !cr_rsa_hash(h,tmp,size,db+dn) || !cr_rsa_mgf1(db,dn,h,tmp) {return 0;}
    return tid_pss_finish(em,k,first);
}
fn tid_rsa_encode(em,k,first,scheme,msg,n) {
    let h=cr_rsa_digest_size(scheme);
    if !h || !sir_width(k) || !first {return 0;}
    if scheme>=0x0804 {return tid_rsa_pss(em,k,first,h,msg,n,em+k);}
    // EMSA-PKCS1-v1_5, TLS 1.2 only. The shared DigestInfo writer
    // selects the SHA-2 OID and DER lengths from the digest width.
    store8(em,0);store8(em+1,1);cr_fill(em+2,255,k-h-22);
    sir_digest_info(em+k-h-20,h);
    return cr_rsa_hash(h,msg,n,em+k-h);
}

// Unpublished candidate only. The encoding is consumed before scratch
// becomes the 28-width branch workspace. Each branch obtains fresh
// randomness for message and exponent blinding, with no fallback.
fn tid_rsa_compute(key,first,scheme,msg,n,raw,w) {
    let k=load64(key);let b=load64(key+8);let e=load64(key+16);
    let p=key+32;let q=p+b;let iq=q+b;let d=iq+b;let modulus=d+2*b;
    let a=w+2*b;let z=w+3*b;let scratch=w+4*b;
    if !sir_consistent(p,q,iq,d,modulus,b,w) || !tid_rsa_encode(scratch,k,first,scheme,msg,n) {return 0;}
    sir_unpack(w,2*b,scratch,k);
    if !sir_branch(a,w,d,e,p,b,scratch) || !sir_branch(z,w,d,e,q,b,scratch) {return 0;}
    sir_combine(w,a,z,p,q,iq,b,scratch);
    sir_pack(raw,k,w);
    return k;
}
fn tid_rsa_candidate(key,pub,scheme,msg,n,raw) {
    let k=load64(key);let b=sir_width(k);
    if !b || b!=load64(key+8) || k!=load64(pub+8) || load64(key+16)!=load64(pub+16) {return 0;}
    let w=cr_alloc(32*b);if !w {return 0;}
    let sn=tid_rsa_compute(key,load8(pub+24),scheme,msg,n,raw,w);
    cr_free(w,32*b);
    return sn;
}
