// ML-KEM-768, FIPS 203. The three crypto_mlkem768_* entry points take
// disjoint, fixed-size native buffers. See mlkem.md for the wire layout,
// failure semantics and the caller's responsibilities.
import "mlkem-poly.flex";

// One private workspace per operation, including the SHA-3 context.
//   0..2047       NTT roots and base multiplication factors
//   2048..8191    vector s, y or u in the NTT domain
//   8192..10239   polynomial accumulator
//   10240..12287  one matrix entry, packed input or noise polynomial
//   12288..12799  SHA-3 context, rate block, suffix and hash results
fn cr_mlkem_work_size() {return 12800;}

// H(ek), G(a || b), J(z || c). G takes a 32-byte first argument.
fn cr_mlkem_h(ctx,ek,h) {
    return crypto_sha3_256_init(ctx) && crypto_sha3_256_update(ctx,ek,1184)
        && crypto_sha3_256_final(ctx,h);
}
fn cr_mlkem_g(ctx,a,b,n,out) {
    return crypto_sha3_512_init(ctx) && crypto_sha3_512_update(ctx,a,32)
        && crypto_sha3_512_update(ctx,b,n) && crypto_sha3_512_final(ctx,out);
}
fn cr_mlkem_j(ctx,z,ct,out) {
    return crypto_shake256_init(ctx) && crypto_shake256_update(ctx,z,32)
        && crypto_shake256_update(ctx,ct,1088) && crypto_shake256_final(ctx,out,32);
}

// K-PKE (Algorithms 13-15). Matrix generation uses the public seed
// rho || column || row. Retain one matrix entry at a time.
fn cr_mlkem_vector(w,seed) {
    let i=0;
    while i<3 {
        let p=w+2048+2048*i;
        if !cr_mlkem_noise(w+12288,p,seed,i) {return 0;}
        cr_mlkem_ntt(p,w);
        i=i+1;
    }
    return 1;
}
fn cr_mlkem_row(w,rho,i,transpose) {
    let acc=w+8192;let entry=w+10240;
    crypto_wipe(acc,2048);
    let j=0;
    while j<3 {
        let x=j;let y=i;
        if transpose {x=i;y=j;}
        if !cr_mlkem_sample(w+12288,entry,rho,x,y) {return 0;}
        cr_mlkem_mac(acc,entry,w+2048+2048*j,w);
        j=j+1;
    }
    return 1;
}

// Inverse NTT of the dot product with a checked 12-bit key vector.
fn cr_mlkem_dot(w,key) {
    let acc=w+8192;let p=w+10240;
    crypto_wipe(acc,2048);
    let i=0;
    while i<3 {
        cr_mlkem_unpack12(p,key+384*i);
        cr_mlkem_mac(acc,p,w+2048+2048*i,w);
        i=i+1;
    }
    return cr_mlkem_inverse(acc,w);
}

// Algorithm 16, deterministic ML-KEM.KeyGen_internal. dz is d || z.
// Stage the expanded key, including the copy of ek, in private memory.
fn cr_mlkem_keygen(dz,dk,w) {
    let ek=dk+1152;let acc=w+8192;let e=w+10240;
    let ctx=w+12288;let domain=ctx+392;let rho=ctx+400;let sigma=rho+32;
    store8(domain,3);
    if !cr_mlkem_g(ctx,dz,domain,1,rho) {return 0;}
    cr_mlkem_roots(w);
    if !cr_mlkem_vector(w,sigma) {return 0;}
    let i=0;
    while i<3 {
        cr_mlkem_pack12(dk+384*i,w+2048+2048*i);
        if !cr_mlkem_row(w,rho,i,0) || !cr_mlkem_noise(ctx,e,sigma,3+i) {return 0;}
        cr_mlkem_ntt(e,w);
        cr_mlkem_add_poly(acc,e);
        cr_mlkem_pack12(ek+384*i,acc);
        i=i+1;
    }
    cr_copy(ek+1152,rho,32);
    if !cr_mlkem_h(ctx,ek,dk+2336) {return 0;}
    cr_copy(dk+2368,dz+32,32);
    return 1;
}

fn cr_mlkem_encrypt(w,ek,m,coins,ct) {
    let acc=w+8192;let p=w+10240;let ctx=w+12288;
    if !cr_mlkem_vector(w,coins) {return 0;}
    let i=0;
    while i<3 {
        if !cr_mlkem_row(w,ek+1152,i,1) || !cr_mlkem_noise(ctx,p,coins,3+i) {return 0;}
        cr_mlkem_inverse(acc,w);
        cr_mlkem_add_poly(acc,p);
        cr_mlkem_encode(ct+320*i,acc,10);
        i=i+1;
    }
    cr_mlkem_dot(w,ek);
    if !cr_mlkem_noise(ctx,p,coins,6) {return 0;}
    cr_mlkem_add_poly(acc,p);
    cr_mlkem_decode(p,m,1);
    cr_mlkem_add_poly(acc,p);
    cr_mlkem_encode(ct+960,acc,4);
    return 1;
}
fn cr_mlkem_decrypt(w,dk,ct,m) {
    let acc=w+8192;let v=w+10240;
    let i=0;
    while i<3 {
        let u=w+2048+2048*i;
        cr_mlkem_decode(u,ct+320*i,10);
        cr_mlkem_ntt(u,w);
        i=i+1;
    }
    cr_mlkem_dot(w,dk);
    cr_mlkem_decode(v,ct+960,4);
    i=0;
    while i<256 {
        store64(v+8*i,cr_mlkem_sub(load64(v+8*i),load64(acc+8*i)));
        i=i+1;
    }
    return cr_mlkem_encode(m,v,1);
}

// Algorithm 17, deterministic ML-KEM.Encaps_internal for a checked ek.
// kr is a private 64-byte buffer for the candidate key and encryption coins.
fn cr_mlkem_encaps(ek,m,ct,kr,w) {
    let ctx=w+12288;let h=ctx+400;
    if !cr_mlkem_h(ctx,ek,h) || !cr_mlkem_g(ctx,m,h,32,kr) {return 0;}
    cr_mlkem_roots(w);
    return cr_mlkem_encrypt(w,ek,m,kr+32,ct);
}

// Compare all 1088 bytes. Select J(z || c) on any difference without
// exposing the comparison as an error or branching on its result.
fn cr_mlkem_reject_mask(diff) {return (diff|(-diff))>>63;}
fn cr_mlkem_pick(good,bad,mask) {return good^((good^bad)&mask);}
fn cr_mlkem_ciphertext_diff(ct,check) {
    let diff=0;let i=0;
    while i<1088 {
        diff=cr_diff32(diff,ct+i,check+i);
        i=i+32;
    }
    return diff;
}
fn cr_mlkem_select(ss,kr,fallback,diff) {
    let mask=cr_mlkem_reject_mask(diff);
    store64(ss,cr_mlkem_pick(load64(kr),load64(fallback),mask));
    store64(ss+8,cr_mlkem_pick(load64(kr+8),load64(fallback+8),mask));
    store64(ss+16,cr_mlkem_pick(load64(kr+16),load64(fallback+16),mask));
    store64(ss+24,cr_mlkem_pick(load64(kr+24),load64(fallback+24),mask));
    return 1;
}

// Verify H(ek) and require canonical encodings of both key vectors.
// All key material is checked before processing the ciphertext.
fn cr_mlkem_dk_valid(ctx,dk) {
    let h=ctx+400;
    if !cr_mlkem_h(ctx,dk+1152,h) {return 0;}
    return cr_mlkem_canonical(dk)&cr_mlkem_canonical(dk+1152)&crypto_equal(h,dk+2336,32);
}

// Algorithm 18. The 1216 bytes following the polynomial workspace hold
// m', (K',r'), the implicit rejection key, and the re-encrypted ciphertext.
fn cr_mlkem_decaps(dk,ct,ss,w) {
    let ctx=w+12288;let m=w+cr_mlkem_work_size();
    let kr=m+32;let fallback=kr+64;let check=fallback+32;
    if !cr_mlkem_dk_valid(ctx,dk) {return 0;}
    cr_mlkem_roots(w);
    cr_mlkem_decrypt(w,dk,ct,m);
    if !cr_mlkem_g(ctx,m,dk+2336,32,kr) || !cr_mlkem_j(ctx,dk+2368,ct,fallback)
        || !cr_mlkem_encrypt(w,dk+1152,m,kr+32,check) {return 0;}
    return cr_mlkem_select(ss,kr,fallback,cr_mlkem_ciphertext_diff(ct,check));
}

fn cr_mlkem_buffers(key,n,ct,ss) {
    return cr_span(key,n) && cr_span(ct,1088) && cr_span(ss,32)
        && !cr_overlap(key,n,ct,1088) && !cr_overlap(key,n,ss,32) && !cr_overlap(ct,1088,ss,32);
}

// Algorithms 19-21. Caller-visible writes occur only after all fallible
// operations. cr_free wipes the entire allocation on every exit path.
fn crypto_mlkem768_keypair(ek,dk) {
    if !cr_span(ek,1184) || !cr_span(dk,2400) || cr_overlap(ek,1184,dk,2400) {return 0;}
    let size=cr_mlkem_work_size()+64+2400;
    let w=cr_alloc(size);
    if !w {return 0;}
    let dz=w+cr_mlkem_work_size();let staged=dz+64;
    let ok=crypto_random(dz,64) && cr_mlkem_keygen(dz,staged,w);
    if ok {
        cr_copy(ek,staged+1152,1184);
        cr_copy(dk,staged,2400);
    }
    cr_free(w,size);
    return ok;
}
fn crypto_mlkem768_encaps(ek,ct,ss) {
    if !cr_mlkem_buffers(ek,1184,ct,ss) || !cr_mlkem_canonical(ek) {return 0;}
    let size=cr_mlkem_work_size()+32+64+1088;
    let w=cr_alloc(size);
    if !w {return 0;}
    let m=w+cr_mlkem_work_size();let kr=m+32;let staged=kr+64;
    let ok=crypto_random(m,32) && cr_mlkem_encaps(ek,m,staged,kr,w);
    if ok {
        cr_copy(ct,staged,1088);
        cr_copy(ss,kr,32);
    }
    cr_free(w,size);
    return ok;
}
fn crypto_mlkem768_decaps(dk,ct,ss) {
    if !cr_mlkem_buffers(dk,2400,ct,ss) {return 0;}
    let size=cr_mlkem_work_size()+1216;
    let w=cr_alloc(size);
    if !w {return 0;}
    let ok=cr_mlkem_decaps(dk,ct,ss,w);
    cr_free(w,size);
    return ok;
}
