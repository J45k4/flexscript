// Native secp384r1 (NIST P-384), public verification only. Inputs are
// read-only, big-endian and fixed width. The caller supplies 96 bytes
// for x||y, 48 for the digest and 96 for r||s, with no tag or DER wrapper.
// Both public functions return 1 for success or 0 for failure.
import "p384-math.flex";

// Bytes [0,1920) hold moduli, scratch and curve constants. Validation
// needs just one point and two temporary integers after this prefix.
fn crypto_p384_validate(pub) {
    if !cr_span(pub,96) {return 0;}
    let p=cr_alloc(2400);
    if !p {return 0;}
    cp384_init(p);
    let ok=cp384_decode(p+1920,pub,p+2208,p);
    cr_free(p,2400);
    return ok;
}

fn cp384_spans(pub,digest,sig) {
    return cr_span(pub,96) && cr_span(digest,48) && cr_span(sig,96);
}

// FIPS 186-5 ECDSA verification. Accept high and low s, provided that
// 1 <= r,s < n. Point arithmetic uses [1920,2880), the 16-point table
// uses [2880,7488), and two points and six scalars use [7488,8640).
fn crypto_p384_verify(pub,digest,sig) {
    if !cp384_spans(pub,digest,sig) {return 0;}
    let p=cr_alloc(8640);
    if !p {return 0;}
    cp384_init(p);
    let n=p+768;let t=p+1920;
    let peer=p+7488;let q=p+7776;
    let r=p+8064;let s=p+8160;let z=p+8256;
    let w=p+8352;let u1=p+8448;let u2=p+8544;
    cp384_unpack(r,sig);
    cp384_unpack(s,sig+48);
    if !cp384_scalar_ok(r,n) || !cp384_scalar_ok(s,n) || !cp384_decode(peer,pub,t,p) {
        return cr_free(p,8640);
    }
    cp384_unpack(z,digest);
    cp384_reduce(z,z,0,n);
    cp384_mul(s,s,n+96,n);
    cp384_inv(w,s,n);
    // w=R/s. A single Montgomery product gives each ordinary scalar.
    cp384_mul(u1,z,w,n);
    cp384_mul(u2,r,w,n);
    cp384_joint(q,u1,u2,peer,p);
    if !cp384_nonzero(q+192) {return cr_free(p,8640);}
    // Convert X/Z from Montgomery form, then compare x mod n with r.
    cp384_inv(t,q+192,p);
    cp384_mul(t,t,p+288,p);
    cp384_mul(q,q,t,p);
    cp384_reduce(q,q,0,n);
    let ok=cp384_equal(q,r);
    cr_free(p,8640);
    return ok;
}
