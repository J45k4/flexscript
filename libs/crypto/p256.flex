// Native secp256r1 (NIST P-256). External integers are 32-byte big-endian.
// Public keys are x||y and signatures are r||s, each 64 bytes with no
// tag, length or DER wrapper. ECDSA takes an already-computed SHA-256
// digest. Callers own all buffers and must provide the indicated storage.
// Outputs must be disjoint from inputs and are written only on success.
// All functions return 1 on success, 0 on invalid input or failure.
import "p256-math.flex";
import "kdf.flex";

// Each operation owns and wipes its context. Bytes [0,1280) hold the two
// moduli, their arithmetic scratch and curve constants. Scalar operations
// use [1280,1920) for point arithmetic, [1920,2112) for the selected point,
// [2112,5184) for a 16-point table and [5184,6144) for operation locals.
// Secret work uses fixed schedules and masked selection at source level.
// This does not establish a timing guarantee for compiled machine code.
fn cp256_new(size) {
    let p=cr_alloc(size);
    if p {cp256_init(p);}
    return p;
}

// Validate a raw public key, including canonical coordinates and curve
// membership. Uses a shortened context with just a point and two temporaries.
fn crypto_p256_validate(pub) {
    if !cr_span(pub,64) {return 0;}
    let p=cp256_new(1600);
    if !p {return 0;}
    let ok=cp256_decode(p+1280,pub,p+1472,p);
    cr_free(p,1600);
    return ok;
}

// A null peer selects public-key derivation. The ECDH entry rejects a
// null peer before this call. Invalid secrets also finish the full scalar
// operation, with only the final output decision depending on validity.
fn cp256_derive(secret,peer,out) {
    let size=64;
    if peer {size=32;}
    if !cr_span(secret,32) || !cr_span(out,size) || cr_overlap(secret,32,out,size) {return 0;}
    if peer && cr_overlap(peer,64,out,size) {return 0;}
    let p=cp256_new(6144);
    if !p {return 0;}
    let base=p+1088;
    if peer {
        base=p+5184;
        if !cp256_decode(base,peer,p+1280,p) {return cr_free(p,6144);}
    }
    let k=p+5376;
    let q=p+5440;
    cp256_unpack(k,secret);
    let ok=cp256_scalar_ok(k,p+512);
    cp256_mult(q,k,base,0,0,p);
    ok=ok&cp256_affine(q,!peer,p+1280,p);
    if ok {
        cp256_pack(out,q);
        if !peer {cp256_pack(out+32,q+64);}
    }
    cr_free(p,6144);
    return ok;
}

// Derive the 64-byte public key from a private scalar 1 <= secret < n.
fn crypto_p256_public(secret,out) {return cp256_derive(secret,0,out);}

// ECDH with a 32-byte private scalar and validated 64-byte peer. Returns
// the raw 32-byte shared x-coordinate. Apply the protocol's KDF separately.
fn crypto_p256(secret,peer,out) {
    if !cr_span(peer,64) {return 0;}
    return cp256_derive(secret,peer,out);
}

// Verify the 64-byte signature of the 32-byte digest under pub. Accept
// either high or low s as specified by ECDSA, requiring 1 <= r,s < n.
fn crypto_p256_verify(pub,digest,sig) {
    if !cr_span(pub,64) || !cr_span(digest,32) || !cr_span(sig,64) {return 0;}
    let p=cp256_new(6144);
    if !p {return 0;}
    let n=p+512;
    let peer=p+5184;let q=p+5376;
    let r=p+5568;let s=p+5632;let z=p+5696;
    let w=p+5760;let u1=p+5824;let u2=p+5888;
    cp256_unpack(r,sig);
    cp256_unpack(s,sig+32);
    if !cp256_scalar_ok(r,n) || !cp256_scalar_ok(s,n) || !cp256_decode(peer,pub,p+1280,p) {
        return cr_free(p,6144);
    }
    cp256_unpack(z,digest);
    cp256_reduce(z,z,0,n);
    cp256_mul(s,s,n+64,n);
    cp256_inv(w,s,n);
    // w=R/s. A single Montgomery product gives each ordinary scalar.
    cp256_mul(u1,z,w,n);
    cp256_mul(u2,r,w,n);
    cp256_mult(q,u1,p+1088,u2,peer,p);
    let finite=cp256_affine(q,0,p+1280,p);
    cp256_reduce(q,q,0,n);
    let ok=finite&crypto_equal(q,r,64);
    cr_free(p,6144);
    return ok;
}

// RFC 6979 section 3.2, qlen=holen*8=256. The final 192 context bytes
// hold K, V, the control octet, int2octets(secret), bits2octets(digest)
// and a separate HMAC output. The HMAC helper owns its own wiped scratch.
fn cp256_rfc_next(state) {
    let v=state+32;
    let tmp=state+136;
    if !crypto_hmac_sha256(state,32,v,32,tmp) {return 0;}
    cr_copy(v,tmp,32);
    return 1;
}
fn cp256_rfc_update(state,control,len) {
    let tmp=state+136;
    store8(state+64,control);
    if !crypto_hmac_sha256(state,32,state+32,len,tmp) {return 0;}
    cr_copy(state,tmp,32);
    return cp256_rfc_next(state);
}
fn cp256_rfc_init(state,secret,z) {
    cr_fill(state,0,32);
    cr_fill(state+32,1,32);
    cr_copy(state+65,secret,32);
    cp256_pack(state+97,z);
    return cp256_rfc_update(state,0,97) && cp256_rfc_update(state,1,97);
}

// Attempt one signature, always using a nonzero scalar for inversion.
// Invalid k is rejected, never reduced into range. d is in Montgomery
// form, z and the returned r,s are ordinary integers.
fn cp256_candidate(p,d,z,nonce,r) {
    let n=p+512;
    let k=p+5248;let s=r+64;
    let inv=p+5504;let q=p+5568;let km=p+5760;
    cp256_unpack(k,nonce);
    let ok=cp256_scalar_ok(k,n);
    cp256_select(k,n+192,k,-ok,64);
    cp256_mult(q,k,p+1088,0,0,p);
    ok=ok&cp256_affine(q,0,p+1280,p);
    cp256_reduce(r,q,0,n);
    cp256_mul(km,k,n+64,n);
    cp256_inv(inv,km,n);
    cp256_mul(s,d,r,n);
    cp256_add(s,s,z,n);
    cp256_mul(s,s,inv,n);
    return ok&cp256_nonzero(r)&cp256_nonzero(s);
}
fn cp256_take_mask(have,valid) {return -((have^1)&valid);}

// Deterministic ECDSA-SHA256. Writes the RFC 6979 signature of digest
// without low-s normalization. Always compute four consecutive candidates
// and retain the first valid one. If all four are rejected, fail closed
// instead of using a variable-time retry loop or a biased fallback.
fn crypto_p256_sign(secret,digest,out) {
    if !cr_span(secret,32) || !cr_span(digest,32) || !cr_span(out,64) {return 0;}
    if cr_overlap(secret,32,out,64) || cr_overlap(digest,32,out,64) {return 0;}
    let p=cp256_new(6144);
    if !p {return 0;}
    let n=p+512;let d=p+5184;let z=p+5312;
    let candidate=p+5376;let best=p+5824;let state=p+5952;
    cp256_unpack(d,secret);
    let ok=cp256_scalar_ok(d,n);
    cp256_select(d,n+192,d,-ok,64);
    cp256_mul(d,d,n+64,n);
    cp256_unpack(z,digest);
    cp256_reduce(z,z,0,n);
    if !cp256_rfc_init(state,secret,z) {return cr_free(p,6144);}
    let have=0;
    let i=0;
    while i<4 {
        if i && !cp256_rfc_update(state,0,33) {return cr_free(p,6144);}
        if !cp256_rfc_next(state) {return cr_free(p,6144);}
        let valid=cp256_candidate(p,d,z,state+32,candidate);
        cp256_select(best,best,candidate,cp256_take_mask(have,valid),128);
        have=have|valid;
        i=i+1;
    }
    ok=ok&have;
    if ok {
        cp256_pack(out,best);
        cp256_pack(out+32,best+64);
    }
    cr_free(p,6144);
    return ok;
}
