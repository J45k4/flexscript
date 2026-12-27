// Native X25519 (RFC 7748) and pure Ed25519 (RFC 8032, no context/prehash).
// No shared mutable state. Callers own all input/output buffers and provide
// the stated lengths. Each operation allocates, wipes and frees its own
// fixed-size scratch, independent of message length. The scalar ladders
// and reduction have fixed loop counts and use masked swaps. This is a
// source-level property, not a guarantee of hardware constant-time behavior.
import "curve25519-x.flex";
import "curve25519-ed.flex";
import "sha2.flex";

// Hash a mandatory 32-byte prefix, optional second 32-byte prefix and
// message without concatenation or an allocation proportional to n.
fn c25519_ed_hash(ctx,first,second,msg,n,out) {
    return crypto_sha512_init(ctx)
        && crypto_sha512_update(ctx,first,32)
        && (!second || crypto_sha512_update(ctx,second,32))
        && crypto_sha512_update(ctx,msg,n)
        && crypto_sha512_final(ctx,out);
}

fn c25519_ed_expand(seed,h,p,pub,t,ctx) {
    if !c25519_ed_hash(ctx,seed,0,0,0,h) {return 0;}
    c25519_clamp(h);
    c25519_ed_base(p);
    c25519_ed_mul(p,p,h,t);
    c25519_ed_encode(pub,p,t);
    return 1;
}

// Both seed and output are 32 bytes and must be disjoint. Scratch holds
// 64 hash bytes, a point, 1040 ladder bytes and one SHA-512 context.
// Return 1 on success or 0 without changing the output on error.
fn crypto_ed25519_public(seed,out) {
    if !cr_span(seed,32) || !cr_span(out,32) || cr_overlap(seed,32,out,32) {return 0;}
    let size=1424+crypto_sha512_size();
    let w=cr_alloc(size);
    if !w {return 0;}
    let ok=c25519_ed_expand(seed,w,w+64,out,w+384,w+1424);
    cr_free(w,size);
    return ok;
}

// A 32-byte seed, an n-byte message (NULL allowed for n=0), and a disjoint
// 64-byte signature output. Return 1 on success or 0 with output untouched.
// Scratch is 1680 bytes plus one SHA-512 context.
fn crypto_ed25519_sign(seed,msg,n,out) {
    if !cr_span(seed,32) || !cr_span(msg,n) || !cr_span(out,64) {return 0;}
    if cr_overlap(seed,32,out,64) || cr_overlap(msg,n,out,64) {return 0;}
    let size=1680+crypto_sha512_size();
    let w=cr_alloc(size);
    if !w {return 0;}
    let l=w;let h=w+32;let pub=w+96;let sig=w+128;let r=w+192;let k=w+256;
    let p=w+320;let t=w+640;let ctx=w+1680;
    c25519_order(l);
    let ok=c25519_ed_expand(seed,h,p,pub,t,ctx) && c25519_ed_hash(ctx,h+32,0,msg,n,r);
    if ok {
        c25519_sc_reduce(r,r,l,t);
        c25519_ed_base(p);
        c25519_ed_mul(p,p,r,t);
        c25519_ed_encode(sig,p,t);
        ok=c25519_ed_hash(ctx,sig,pub,msg,n,k);
    }
    if ok {
        c25519_sc_reduce(k,k,l,t);
        c25519_sc_muladd(sig+32,r,k,h,l,t);
        cr_copy(out,sig,64);
    }
    cr_free(w,size);
    return ok;
}

// Return 1 only for a canonical 32-byte encoding of a nonidentity point of
// exact order L. Scratch is 32 order bytes, a point and 1360 check bytes.
fn crypto_ed25519_validate(pub) {
    if !cr_span(pub,32) {return 0;}
    let w=cr_alloc(1712);
    if !w {return 0;}
    c25519_order(w);
    let ok=c25519_ed_checked(w+32,pub,w,w+352);
    cr_free(w,1712);
    return ok;
}

// Strict verification. A (32-byte public key) and R (first 32 signature
// bytes) must both pass full validation. S must be less than L. Check the
// uncofactored equation [S]B = R + [H(R||A||M)]A. The signature is 64
// bytes, msg may be NULL for n=0. Return 1 only on success. All inputs are
// read-only. Scratch is 2416 bytes plus one SHA-512 context.
fn crypto_ed25519_verify(pub,msg,n,sig) {
    if !cr_span(pub,32) || !cr_span(msg,n) || !cr_span(sig,64) {return 0;}
    let size=2416+crypto_sha512_size();
    let w=cr_alloc(size);
    if !w {return 0;}
    let l=w;let k=w+32;let a=w+96;let b=w+416;let r=w+736;let t=w+1056;let ctx=w+2416;
    c25519_order(l);
    let ok=c25519_sc_canonical(sig+32)
        && c25519_ed_checked(a,pub,l,t)
        && c25519_ed_checked(r,sig,l,t)
        && c25519_ed_hash(ctx,sig,pub,msg,n,k);
    if ok {
        c25519_sc_reduce(k,k,l,t);
        c25519_ed_mul(a,a,k,t);
        c25519_ed_twod(t);
        c25519_ed_add(a,a,r,t,t+80);
        c25519_ed_base(b);
        c25519_ed_mul(b,b,sig+32,t);
        ok=c25519_ed_equal(a,b,t);
    }
    cr_free(w,size);
    return ok;
}
