// Native secp521r1 (NIST P-521), public verification only. The caller
// supplies 132 bytes for x||y, 64 for the digest and 132 for r||s.
// Inputs are read-only and big-endian without a point tag or DER wrapper.
// Both public functions return 1 for success or 0 for failure.
import "p521-math.flex";

// Bytes [0,2720) hold the two moduli, scratch and curve constants.
// Validation adds a point and two temporary integers.
fn crypto_p521_validate(pub) {
    if !cr_span(pub,132) {return 0;}
    let p=cr_alloc(3400);
    if !p {return 0;}
    cp521_init(p);
    let ok=cp521_decode(p+2720,pub,p+3128,p);
    cr_free(p,3400);
    return ok;
}

fn cp521_spans(pub,digest,sig) {
    return cr_span(pub,132) && cr_span(digest,64) && cr_span(sig,132);
}

// FIPS 186-5 ECDSA verification. Accept high and low s in [1,n).
// Point temporaries use [2720,4080), the 16-point table [4080,10608),
// and the peer, result and six scalars [10608,12240).
fn crypto_p521_verify(pub,digest,sig) {
    if !cp521_spans(pub,digest,sig) {return 0;}
    let p=cr_alloc(12240);
    if !p {return 0;}
    cp521_init(p);
    let n=p+1088;let t=p+2720;
    let peer=p+10608;let q=p+11016;
    let r=p+11424;let s=p+11560;let z=p+11696;
    let w=p+11832;let u1=p+11968;let u2=p+12104;
    cp521_unpack(r,sig);
    cp521_unpack(s,sig+66);
    if !cp521_scalar_ok(r,n) || !cp521_scalar_ok(s,n) || !cp521_decode(peer,pub,t,p) {
        return cr_free(p,12240);
    }
    // The full digest fits below n. With w=R/s, one Montgomery product
    // gives each ordinary scalar.
    cp521_digest(z,digest);
    cp521_mul(s,s,n+136,n);
    cp521_inv(w,s,n);
    cp521_mul(u1,z,w,n);
    cp521_mul(u2,r,w,n);
    cp521_joint(q,u1,u2,peer,p);
    if !cp521_nonzero(q+272) {return cr_free(p,12240);}
    // Convert X/Z from Montgomery form, then compare x mod n with r.
    cp521_inv(t,q+272,p);
    cp521_mul(t,t,p+408,p);
    cp521_mul(q,q,t,p);
    cp521_reduce(q,q,n);
    let ok=cp521_equal(q,r);
    cr_free(p,12240);
    return ok;
}
