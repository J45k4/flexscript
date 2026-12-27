// Compare the executable mixing functions against the two specifications
// for arbitrary 64-bit inputs. Expand the rotates independently as shifts
// and logical masks and check all four stores, including their byte frames.
import "../argon2id.flex";

// Digest size is part of the unkeyed parameter block. Check that the
// chaining state, counters and output length are initialized independently
// of the previous hash, without modifying the pending block or scratch.
requires writable_bytes(ctx,352);
requires size>=1 && size<=64;
reads bytes(ctx,64),bytes(ctx+320,24);
modifies bytes(ctx,64),bytes(ctx+320,24);
ensures load64(ctx)==(0x6a09e667f3bcc908^(0x01010000|size));
ensures load64(ctx+8)==0xbb67ae8584caa73b;
ensures load64(ctx+16)==0x3c6ef372fe94f82b;
ensures load64(ctx+24)==0xa54ff53a5f1d36f1;
ensures load64(ctx+32)==0x510e527fade682d1;
ensures load64(ctx+40)==0x9b05688c2b3e6c1f;
ensures load64(ctx+48)==0x1f83d9abfb41bd6b;
ensures load64(ctx+56)==0x5be0cd19137e2179;
ensures load64(ctx+320)==0 && load64(ctx+328)==0 && load64(ctx+336)==size;
fn argon2_proof_blake2b_start(ctx,size) {
    return cr_b2b_start(ctx,size);
}

// RFC 7693 section 3.1.
requires writable_bytes(p,32);
reads bytes(p,32);
modifies bytes(p,32);
fn argon2_proof_blake2b_g(p,x,y) {
    let a=load64(p);
    let b=load64(p+8);
    let c=load64(p+16);
    let d=load64(p+24);
    a=a+b+x;
    d=((d^a)<<32)|(((d^a)>>32)&0xffffffff);
    c=c+d;
    b=((b^c)<<40)|(((b^c)>>24)&0xffffffffff);
    a=a+b+y;
    d=((d^a)<<48)|(((d^a)>>16)&0xffffffffffff);
    c=c+d;
    b=((b^c)<<1)|(((b^c)>>63)&1);
    cr_b2b_g(p,p+8,p+16,p+24,x,y);
    assert load64(p)==a && load64(p+8)==b;
    assert load64(p+16)==c && load64(p+24)==d;
    return 0;
}

// RFC 9106 section 3.6. Each multiplication uses the low 32 bits of
// the current words, including after the first two rotations.
requires writable_bytes(p,32);
reads bytes(p,32);
modifies bytes(p,32);
fn argon2_proof_blamka_g(p) {
    let a=load64(p);
    let b=load64(p+8);
    let c=load64(p+16);
    let d=load64(p+24);
    a=a+b+((a&0xffffffff)*(b&0xffffffff))*2;
    d=((d^a)<<32)|(((d^a)>>32)&0xffffffff);
    c=c+d+((c&0xffffffff)*(d&0xffffffff))*2;
    b=((b^c)<<40)|(((b^c)>>24)&0xffffffffff);
    a=a+b+((a&0xffffffff)*(b&0xffffffff))*2;
    d=((d^a)<<48)|(((d^a)>>16)&0xffffffffffff);
    c=c+d+((c&0xffffffff)*(d&0xffffffff))*2;
    b=((b^c)<<1)|(((b^c)>>63)&1);
    cr_argon2_g(p,p+8,p+16,p+24);
    assert load64(p)==a && load64(p+8)==b;
    assert load64(p+16)==c && load64(p+24)==d;
    return 0;
}

// Each schedule selects all 16 words exactly once.
requires r>=0 && r<12 && i>=0 && i<j && j<16;
ensures ((result>>(4*i))&15)!=((result>>(4*j))&15);
fn argon2_proof_blake2b_sigma(r,i,j) {
    return cr_b2b_sigma(r);
}

// Any schedule stays within the 128-byte block, even with its sign bit set.
requires readable_bytes(m,128);
requires i>=0 && i<16;
reads bytes(m,128);
modifies nothing;
ensures result==load64(m+(((s>>(4*i))&15)<<3));
fn argon2_proof_blake2b_word(m,s,i) {
    return cr_b2b_word(m,s,i);
}
