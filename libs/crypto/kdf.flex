// HMAC (RFC 2104), HKDF (RFC 5869) and PBKDF2 (RFC 8018) with SHA-2.
// Lengths are bytes. Callers own readable inputs and writable output.
// Inputs may alias each other. Output must be disjoint from all inputs.
// A null pointer is valid only for an empty span. Calls return 1 on success,
// 0 on failure. Invalid arguments leave output untouched. A hash failure
// partway through a derivation wipes the prefix already written.
//
// d is the digest length (32, 48 or 64) in bytes. One call
// owns at most one temporary allocation. cr_free wipes the whole allocation
// on every exit. The caller retains responsibility for keys and results.

import "sha2.flex";

fn cr_kdf_ctx_size(d) {return cr_sha2_size(cr_sha2_block(d));}
fn cr_kdf_init(d,ctx) {return cr_sha2_start(ctx,d);}
fn cr_kdf_update(d,ctx,p,n) {return cr_sha2_append(ctx,p,n,d);}
fn cr_kdf_final(d,ctx,out) {return cr_sha2_finish(ctx,out,d);}

// Saved inner and outer SHA contexts, working context, one full key pad,
// PRK (or PBKDF2 accumulator) and a four-byte counter. Only after key
// setup can the inner digest and T or U reuse the first 2*d pad bytes.
// In particular the 128-byte SHA-384 pad must never overwrite the PRK.
fn cr_kdf_prk_offset(d) {return 3*cr_kdf_ctx_size(d)+cr_sha2_block(d);}
fn cr_kdf_size(d) {return cr_kdf_prk_offset(d)+d+4;}

// extra counts the other fragments of the longest inner hash. SHA-256
// permits at most 2^61-1 message bytes, including the complete inner pad.
// The SHA-512 length field accommodates all these signed-size fragments.
fn cr_kdf_inputs(d,key,kn,msg,n,extra,out,outlen) {
    if !cr_span(key,kn) || !cr_span(msg,n) || !cr_span(out,outlen) {return 0;}
    if d==32 && (kn>0x1fffffffffffffff || n>0x1fffffffffffffff-64-extra) {return 0;}
    return !cr_overlap(key,kn,out,outlen) && !cr_overlap(msg,n,out,outlen);
}

// First transform K0 to K0 xor ipad, then transform that in place to
// K0 xor opad. Both masks repeat the same byte in every position.
fn cr_hmac_pad_word(p,outer) {
    let mask=0x3636363636363636;
    if outer {mask=mask^0x5c5c5c5c5c5c5c5c;}
    return store64(p,load64(p)^mask);
}

fn cr_hmac_pad_state(d,ctx,pad,outer) {
    let block=cr_sha2_block(d);
    let i=0;
    while i<block {
        cr_hmac_pad_word(pad+i,outer);
        i=i+8;
    }
    return cr_kdf_init(d,ctx) && cr_kdf_update(d,ctx,pad,block);
}

// Precompute both keyed states once per key, including for long passwords.
fn cr_hmac_seed(w,d,key,kn) {
    let s=cr_kdf_ctx_size(d);
    let work=w+2*s;
    let pad=w+3*s;
    let block=cr_sha2_block(d);
    cr_fill(pad,0,block);
    if kn>block {
        if !cr_kdf_init(d,work) || !cr_kdf_update(d,work,key,kn) || !cr_kdf_final(d,work,pad) {return 0;}
    } else {
        cr_copy(pad,key,kn);
    }
    let ok=cr_hmac_pad_state(d,w,pad,0) && cr_hmac_pad_state(d,w+s,pad,1);
    crypto_wipe(pad,block);
    return ok;
}

// HMAC over a || b || c. The working SHA copy consumes every fragment
// before writing out, so an internal call can replace a previous T or U.
fn cr_hmac_run(w,d,a,an,b,bn,c,cn,out) {
    let s=cr_kdf_ctx_size(d);
    let work=w+2*s;
    let inner=w+3*s;
    cr_copy(work,w,s);
    if an && !cr_kdf_update(d,work,a,an) {return 0;}
    if bn && !cr_kdf_update(d,work,b,bn) {return 0;}
    if cn && !cr_kdf_update(d,work,c,cn) {return 0;}
    if !cr_kdf_final(d,work,inner) {return 0;}
    cr_copy(work,w+s,s);
    return cr_kdf_update(d,work,inner,d) && cr_kdf_final(d,work,out);
}

fn cr_hmac(d,key,kn,msg,n,out) {
    if !cr_kdf_inputs(d,key,kn,msg,n,0,out,d) {return 0;}
    let size=cr_kdf_size(d);
    let w=cr_alloc(size);
    if !w {return 0;}
    let ok=cr_hmac_seed(w,d,key,kn) && cr_hmac_run(w,d,msg,n,0,0,0,0,out);
    cr_free(w,size);
    return ok;
}

// Full-length tags.
fn crypto_hmac_sha256(key,kn,msg,n,out) {return cr_hmac(32,key,kn,msg,n,out);}
fn crypto_hmac_sha384(key,kn,msg,n,out) {return cr_hmac(48,key,kn,msg,n,out);}
fn crypto_hmac_sha512(key,kn,msg,n,out) {return cr_hmac(64,key,kn,msg,n,out);}

// Extract writes one full digest. An omitted salt (0,0) gives exactly the
// same HMAC block as the RFC default of d zero bytes after key padding.
fn crypto_hkdf_extract_sha256(salt,sn,ikm,inlen,out) {return cr_hmac(32,salt,sn,ikm,inlen,out);}
fn crypto_hkdf_extract_sha384(salt,sn,ikm,inlen,out) {return cr_hmac(48,salt,sn,ikm,inlen,out);}
fn crypto_hkdf_extract_sha512(salt,sn,ikm,inlen,out) {return cr_hmac(64,salt,sn,ikm,inlen,out);}

// Each output block begins at a nonnegative multiple of d and is numbered
// from one.
fn cr_kdf_index(d,offset) {
    if d==32 {return (offset>>5)+1;}
    if d==48 {return (offset/48)+1;}
    return (offset>>6)+1;
}
fn cr_kdf_take(d,remaining) {
    if remaining<d {return remaining;}
    return d;
}

fn cr_hkdf_length(d,outlen) {return outlen>=0 && outlen<=255*d;}

fn cr_hkdf_counter(p,d,offset) {return store8(p,cr_kdf_index(d,offset));}

fn cr_hkdf_inputs(d,prk,pn,info,infolen,out,outlen) {
    if !cr_hkdf_length(d,outlen) {return 0;}
    let extra=1;
    if outlen>d {extra=extra+d;}
    return cr_kdf_inputs(d,prk,pn,info,infolen,extra,out,outlen);
}

fn cr_hkdf_blocks(w,d,prk,pn,info,infolen,out,outlen) {
    if !cr_hmac_seed(w,d,prk,pn) {return 0;}
    let t=w+3*cr_kdf_ctx_size(d)+d;
    let counter=w+cr_kdf_prk_offset(d)+d;
    let previous=0;
    let offset=0;
    while offset<outlen {
        cr_hkdf_counter(counter,d,offset);
        if !cr_hmac_run(w,d,t,previous,info,infolen,counter,1,t) {
            crypto_wipe(out,offset);
            return 0;
        }
        let take=cr_kdf_take(d,outlen-offset);
        cr_copy(out+offset,t,take);
        offset=offset+take;
        previous=d;
    }
    return 1;
}

fn cr_hkdf_expand(d,prk,pn,info,infolen,out,outlen) {
    if pn<d || !cr_hkdf_inputs(d,prk,pn,info,infolen,out,outlen) {return 0;}
    if !outlen {return 1;}
    let size=cr_kdf_size(d);
    let w=cr_alloc(size);
    if !w {return 0;}
    let ok=cr_hkdf_blocks(w,d,prk,pn,info,infolen,out,outlen);
    cr_free(w,size);
    return ok;
}

// Expand requires a PRK of at least one digest. Both Expand and the
// combined HKDF accept 0 through 255*d bytes of output, inclusive.
fn crypto_hkdf_expand_sha256(prk,pn,info,infolen,out,outlen) {
    return cr_hkdf_expand(32,prk,pn,info,infolen,out,outlen);
}
fn crypto_hkdf_expand_sha384(prk,pn,info,infolen,out,outlen) {
    return cr_hkdf_expand(48,prk,pn,info,infolen,out,outlen);
}
fn crypto_hkdf_expand_sha512(prk,pn,info,infolen,out,outlen) {
    return cr_hkdf_expand(64,prk,pn,info,infolen,out,outlen);
}

fn cr_hkdf(d,salt,sn,ikm,inlen,info,infolen,out,outlen) {
    // The PRK will be internal. Validate all three external inputs first.
    if !cr_hkdf_inputs(d,0,0,info,infolen,out,outlen) {return 0;}
    if !cr_kdf_inputs(d,salt,sn,ikm,inlen,0,out,outlen) {return 0;}
    if !outlen {return 1;}
    let size=cr_kdf_size(d);
    let w=cr_alloc(size);
    if !w {return 0;}
    let prk=w+cr_kdf_prk_offset(d);
    let ok=cr_hmac_seed(w,d,salt,sn) && cr_hmac_run(w,d,ikm,inlen,0,0,0,0,prk)
        && cr_hkdf_blocks(w,d,prk,d,info,infolen,out,outlen);
    cr_free(w,size);
    return ok;
}

fn crypto_hkdf_sha256(salt,sn,ikm,inlen,info,infolen,out,outlen) {
    return cr_hkdf(32,salt,sn,ikm,inlen,info,infolen,out,outlen);
}
fn crypto_hkdf_sha384(salt,sn,ikm,inlen,info,infolen,out,outlen) {
    return cr_hkdf(48,salt,sn,ikm,inlen,info,infolen,out,outlen);
}
fn crypto_hkdf_sha512(salt,sn,ikm,inlen,info,infolen,out,outlen) {
    return cr_hkdf(64,salt,sn,ikm,inlen,info,infolen,out,outlen);
}

fn cr_pbkdf2_length(d,iterations,outlen) {
    return iterations>0 && outlen>0 && outlen<=0xffffffff*d;
}

fn cr_pbkdf2_counter(p,d,offset) {return cr_store32be(p,cr_kdf_index(d,offset));}

// Fold a 32-byte part of U into T. The two slices are disjoint.
fn cr_pbkdf2_xor32(t,u) {
    store64(t,load64(t)^load64(u));
    store64(t+8,load64(t+8)^load64(u+8));
    store64(t+16,load64(t+16)^load64(u+16));
    store64(t+24,load64(t+24)^load64(u+24));
    return 0;
}

// RFC 8018 F(P,S,c,i). Return a borrowed T in the workspace or 0.
fn cr_pbkdf2_block(w,d,salt,sn,iterations,offset) {
    let u=w+3*cr_kdf_ctx_size(d)+d;
    let t=w+cr_kdf_prk_offset(d);
    let counter=t+d;
    cr_pbkdf2_counter(counter,d,offset);
    if !cr_hmac_run(w,d,salt,sn,counter,4,0,0,u) {return 0;}
    cr_copy(t,u,d);
    let j=1;
    while j<iterations {
        if !cr_hmac_run(w,d,u,d,0,0,0,0,u) {return 0;}
        cr_pbkdf2_xor32(t,u);
        if d==48 {
            store64(t+32,load64(t+32)^load64(u+32));
            store64(t+40,load64(t+40)^load64(u+40));
        }
        if d==64 {cr_pbkdf2_xor32(t+32,u+32);}
        j=j+1;
    }
    return t;
}

fn cr_pbkdf2(d,password,pn,salt,sn,iterations,out,outlen) {
    if !cr_pbkdf2_length(d,iterations,outlen) {return 0;}
    if !cr_kdf_inputs(d,password,pn,salt,sn,4,out,outlen) {return 0;}
    let size=cr_kdf_size(d);
    let w=cr_alloc(size);
    if !w {return 0;}
    let ok=cr_hmac_seed(w,d,password,pn);
    let offset=0;
    while ok && offset<outlen {
        let t=cr_pbkdf2_block(w,d,salt,sn,iterations,offset);
        if !t {
            crypto_wipe(out,offset);
            ok=0;
        } else {
            let take=cr_kdf_take(d,outlen-offset);
            cr_copy(out+offset,t,take);
            offset=offset+take;
        }
    }
    cr_free(w,size);
    return ok;
}

// PBKDF2 requires a positive iteration count and 1..(2^32-1)*d bytes.
// Callers should apply their own work limit to untrusted iteration counts.
fn crypto_pbkdf2_sha256(password,pn,salt,sn,iterations,out,outlen) {
    return cr_pbkdf2(32,password,pn,salt,sn,iterations,out,outlen);
}
fn crypto_pbkdf2_sha384(password,pn,salt,sn,iterations,out,outlen) {
    return cr_pbkdf2(48,password,pn,salt,sn,iterations,out,outlen);
}
fn crypto_pbkdf2_sha512(password,pn,salt,sn,iterations,out,outlen) {
    return cr_pbkdf2(64,password,pn,salt,sn,iterations,out,outlen);
}
