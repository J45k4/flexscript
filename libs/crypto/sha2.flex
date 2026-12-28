// SHA-256, SHA-384 and SHA-512, FIPS 180-4, for byte strings. All lengths are in
// bytes. Supply readable input (null allowed for length zero) and writable
// output of 32, 48 or 64 bytes respectively. One-shot output may overlap input.
// The maximum cumulative input lengths are 2^61-1 and 2^125-1 bytes.
// Except for the size queries, public functions return 1 on success or 0
// on invalid arguments, length overflow or temporary allocation failure.
//
// For streaming, supply crypto_sha*_size() writable bytes. Init starts or
// restarts a hash. Each update and final requires a live context disjoint
// from its input or output. A byte copy of the whole context can be used to
// branch a hash. Successful final wipes the context. Wipe abandoned copies
// with crypto_wipe. Rejected calls leave context and output unchanged.
// One-shot uses one temporary context. Streaming needs no other allocation.

import "common.flex";

// Context layout in bytes, with block = 64 (SHA-256) or 128 (SHA-384/512).
//   0  variant tag, 8 and 16  low and high words of the byte count
//  24  H[0..7], each stored in a 64-bit slot
//  88  partial block, followed by 16 schedule slots then the round constants
fn cr_sha2_rounds(block) {
    if block==64 {return 64;}
    return 80;
}

fn cr_sha2_size(block) {return 88+block+128+8*cr_sha2_rounds(block);}
fn crypto_sha256_size() {return cr_sha2_size(64);}
fn crypto_sha384_size() {return cr_sha2_size(128);}
fn crypto_sha512_size() {return cr_sha2_size(128);}

fn cr_sha2_block(d) {
    if d==32 {return 64;}
    return 128;
}

// Keep the SHA-256/512 tags stable. The block size alone cannot identify
// SHA-384, which uses a separate IV and publishes only the first six words.
fn cr_sha2_tag(d) {return 0x5348413200000000|(d*2);}
fn cr_sha384_iv(p) {
    store64(p,0xcbbb9d5dc1059ed8); store64(p+8,0x629a292a367cd507);
    store64(p+16,0x9159015a3070dd17); store64(p+24,0x152fecd8f70e5939);
    store64(p+32,0x67332667ffc00b31); store64(p+40,0x8eb44a8768581511);
    store64(p+48,0xdb0c2e0d64f98fa7); store64(p+56,0x47b5481dbefa4fa4);
    return 0;
}

// K is the fractional part of the cube roots of the first primes. SHA-256
// takes the upper 32 bits of the first 64 entries. Keep the table local to
// each context so independent hashes share no writable memory.
fn cr_sha2_constants(k,block) {
    store64(k+0,0x428a2f98d728ae22); store64(k+8,0x7137449123ef65cd);
    store64(k+16,0xb5c0fbcfec4d3b2f); store64(k+24,0xe9b5dba58189dbbc);
    store64(k+32,0x3956c25bf348b538); store64(k+40,0x59f111f1b605d019);
    store64(k+48,0x923f82a4af194f9b); store64(k+56,0xab1c5ed5da6d8118);
    store64(k+64,0xd807aa98a3030242); store64(k+72,0x12835b0145706fbe);
    store64(k+80,0x243185be4ee4b28c); store64(k+88,0x550c7dc3d5ffb4e2);
    store64(k+96,0x72be5d74f27b896f); store64(k+104,0x80deb1fe3b1696b1);
    store64(k+112,0x9bdc06a725c71235); store64(k+120,0xc19bf174cf692694);
    store64(k+128,0xe49b69c19ef14ad2); store64(k+136,0xefbe4786384f25e3);
    store64(k+144,0x0fc19dc68b8cd5b5); store64(k+152,0x240ca1cc77ac9c65);
    store64(k+160,0x2de92c6f592b0275); store64(k+168,0x4a7484aa6ea6e483);
    store64(k+176,0x5cb0a9dcbd41fbd4); store64(k+184,0x76f988da831153b5);
    store64(k+192,0x983e5152ee66dfab); store64(k+200,0xa831c66d2db43210);
    store64(k+208,0xb00327c898fb213f); store64(k+216,0xbf597fc7beef0ee4);
    store64(k+224,0xc6e00bf33da88fc2); store64(k+232,0xd5a79147930aa725);
    store64(k+240,0x06ca6351e003826f); store64(k+248,0x142929670a0e6e70);
    store64(k+256,0x27b70a8546d22ffc); store64(k+264,0x2e1b21385c26c926);
    store64(k+272,0x4d2c6dfc5ac42aed); store64(k+280,0x53380d139d95b3df);
    store64(k+288,0x650a73548baf63de); store64(k+296,0x766a0abb3c77b2a8);
    store64(k+304,0x81c2c92e47edaee6); store64(k+312,0x92722c851482353b);
    store64(k+320,0xa2bfe8a14cf10364); store64(k+328,0xa81a664bbc423001);
    store64(k+336,0xc24b8b70d0f89791); store64(k+344,0xc76c51a30654be30);
    store64(k+352,0xd192e819d6ef5218); store64(k+360,0xd69906245565a910);
    store64(k+368,0xf40e35855771202a); store64(k+376,0x106aa07032bbd1b8);
    store64(k+384,0x19a4c116b8d2d0c8); store64(k+392,0x1e376c085141ab53);
    store64(k+400,0x2748774cdf8eeb99); store64(k+408,0x34b0bcb5e19b48a8);
    store64(k+416,0x391c0cb3c5c95a63); store64(k+424,0x4ed8aa4ae3418acb);
    store64(k+432,0x5b9cca4f7763e373); store64(k+440,0x682e6ff3d6b2b8a3);
    store64(k+448,0x748f82ee5defb2fc); store64(k+456,0x78a5636f43172f60);
    store64(k+464,0x84c87814a1f0ab72); store64(k+472,0x8cc702081a6439ec);
    store64(k+480,0x90befffa23631e28); store64(k+488,0xa4506cebde82bde9);
    store64(k+496,0xbef9a3f7b2c67915); store64(k+504,0xc67178f2e372532b);
    if block==64 {return 0;}
    store64(k+512,0xca273eceea26619c); store64(k+520,0xd186b8c721c0c207);
    store64(k+528,0xeada7dd6cde0eb1e); store64(k+536,0xf57d4f7fee6ed178);
    store64(k+544,0x06f067aa72176fba); store64(k+552,0x0a637dc5a2c898a6);
    store64(k+560,0x113f9804bef90dae); store64(k+568,0x1b710b35131c471b);
    store64(k+576,0x28db77f523047d84); store64(k+584,0x32caab7b40c72493);
    store64(k+592,0x3c9ebe0a15c9bebc); store64(k+600,0x431d67c49c100d4c);
    store64(k+608,0x4cc5d4becb3e42b6); store64(k+616,0x597f299cfc657e2a);
    store64(k+624,0x5fcb6fab3ad6faec); store64(k+632,0x6c44198c4a475817);
    return 0;
}

fn cr_sha2_start(ctx,d) {
    let block=cr_sha2_block(d);
    if !cr_span(ctx,cr_sha2_size(block)) {return 0;}
    store64(ctx,cr_sha2_tag(d));
    store64(ctx+8,0);
    store64(ctx+16,0);
    if block==64 {
        store64(ctx+24,0x6a09e667); store64(ctx+32,0xbb67ae85);
        store64(ctx+40,0x3c6ef372); store64(ctx+48,0xa54ff53a);
        store64(ctx+56,0x510e527f); store64(ctx+64,0x9b05688c);
        store64(ctx+72,0x1f83d9ab); store64(ctx+80,0x5be0cd19);
    } else if d==48 {
        cr_sha384_iv(ctx+24);
    } else {
        store64(ctx+24,0x6a09e667f3bcc908); store64(ctx+32,0xbb67ae8584caa73b);
        store64(ctx+40,0x3c6ef372fe94f82b); store64(ctx+48,0xa54ff53a5f1d36f1);
        store64(ctx+56,0x510e527fade682d1); store64(ctx+64,0x9b05688c2b3e6c1f);
        store64(ctx+72,0x1f83d9abfb41bd6b); store64(ctx+80,0x5be0cd19137e2179);
    }
    cr_fill(ctx+88,0,block+128);
    cr_sha2_constants(ctx+88+block+128,block);
    return 1;
}

fn cr_sha2_init(ctx,block) {return cr_sha2_start(ctx,block>>1);}
fn crypto_sha256_init(ctx) {return cr_sha2_start(ctx,32);}
fn crypto_sha384_init(ctx) {return cr_sha2_start(ctx,48);}
fn crypto_sha512_init(ctx) {return cr_sha2_start(ctx,64);}

// FIPS 180-4 section 4.1. The SHA-256 path keeps each word zero extended.
fn cr_sha2_ch(x,y,z) {return (x&y)^((~x)&z);}
fn cr_sha2_maj(x,y,z) {return (x&y)^(x&z)^(y&z);}

fn cr_sha256_schedule(u,x,v,y) {
    let s0=cr_rotr32(x,7)^cr_rotr32(x,18)^(x>>3);
    let s1=cr_rotr32(y,17)^cr_rotr32(y,19)^(y>>10);
    return (u+s0+v+s1)&0xffffffff;
}

fn cr_sha512_schedule(u,x,v,y) {
    let s0=cr_rotr64(x,1)^cr_rotr64(x,8)^cr_shr64(x,7);
    let s1=cr_rotr64(y,19)^cr_rotr64(y,61)^cr_shr64(y,6);
    return u+s0+v+s1;
}

fn cr_sha256_sigma0(x) {return cr_rotr32(x,2)^cr_rotr32(x,13)^cr_rotr32(x,22);}
fn cr_sha256_sigma1(x) {return cr_rotr32(x,6)^cr_rotr32(x,11)^cr_rotr32(x,25);}
fn cr_sha512_sigma0(x) {return cr_rotr64(x,28)^cr_rotr64(x,34)^cr_rotr64(x,39);}
fn cr_sha512_sigma1(x) {return cr_rotr64(x,14)^cr_rotr64(x,18)^cr_rotr64(x,41);}

// Section 6. Only the low 32 bits of T1 and T2 enter the working state
// for SHA-256, so the two reductions can wait until the updates of a and e.
fn cr_sha2_t1(block,h,e,f,g,k,word) {
    let s1=0;
    if block==64 {
        k=(k>>32)&0xffffffff;
        s1=cr_sha256_sigma1(e);
    } else {s1=cr_sha512_sigma1(e);}
    return h+s1+cr_sha2_ch(e,f,g)+k+word;
}

fn cr_sha2_t2(block,a,b,c) {
    let s0=0;
    if block==64 {s0=cr_sha256_sigma0(a);}
    else {s0=cr_sha512_sigma0(a);}
    return s0+cr_sha2_maj(a,b,c);
}

fn cr_sha2_slot(t) {return (t&15)*8;}

// Read the first 16 words directly from the block. Subsequent words
// replace W[t-16] only after its last use.
fn cr_sha2_word(w,p,t,block) {
    let slot=w+cr_sha2_slot(t);
    let word=0;
    if t<16 {
        if block==64 {word=cr_load32be(p+t*4);}
        else {word=cr_load64be(p+t*8);}
    } else {
        let u=load64(slot);
        let x=load64(w+cr_sha2_slot(t-15));
        let v=load64(w+cr_sha2_slot(t-7));
        let y=load64(w+cr_sha2_slot(t-2));
        if block==64 {word=cr_sha256_schedule(u,x,v,y);}
        else {word=cr_sha512_schedule(u,x,v,y);}
    }
    store64(slot,word);
    return word;
}

fn cr_sha2_compress(ctx,p,block) {
    let w=ctx+88+block;
    let k=w+128;
    let rounds=cr_sha2_rounds(block);
    let mask=-1;
    if block==64 {mask=0xffffffff;}
    let a=load64(ctx+24); let b=load64(ctx+32);
    let c=load64(ctx+40); let d=load64(ctx+48);
    let e=load64(ctx+56); let f=load64(ctx+64);
    let g=load64(ctx+72); let h=load64(ctx+80);
    let t=0;
    while t<rounds {
        let word=cr_sha2_word(w,p,t,block);
        let t1=cr_sha2_t1(block,h,e,f,g,load64(k+t*8),word);
        let t2=cr_sha2_t2(block,a,b,c);
        h=g; g=f; f=e; e=(d+t1)&mask;
        d=c; c=b; b=a; a=(t1+t2)&mask;
        t=t+1;
    }
    store64(ctx+24,(load64(ctx+24)+a)&mask);
    store64(ctx+32,(load64(ctx+32)+b)&mask);
    store64(ctx+40,(load64(ctx+40)+c)&mask);
    store64(ctx+48,(load64(ctx+48)+d)&mask);
    store64(ctx+56,(load64(ctx+56)+e)&mask);
    store64(ctx+64,(load64(ctx+64)+f)&mask);
    store64(ctx+72,(load64(ctx+72)+g)&mask);
    store64(ctx+80,(load64(ctx+80)+h)&mask);
    return 0;
}

// n is a nonnegative signed word. An unsigned carry is possible only
// when adding n crosses from the upper half of the word range to the lower.
fn cr_sha2_carry(lo,n) {return lo<0 && lo+n>=0;}

// FIPS length fields hold bits. Limit total bytes to 2^61-1 or 2^125-1.
fn cr_sha2_fits(block,hi,lo,n) {
    if n<0 {return 0;}
    if block==64 {return hi==0 && lo>=0 && n<=0x1fffffffffffffff-lo;}
    return hi>=0 && hi<=0x1fffffffffffffff-cr_sha2_carry(lo,n);
}

fn cr_sha2_live_digest(ctx,d) {
    return cr_span(ctx,cr_sha2_size(cr_sha2_block(d))) && load64(ctx)==cr_sha2_tag(d);
}
fn cr_sha2_live(ctx,block) {return cr_sha2_live_digest(ctx,block>>1);}

fn cr_sha2_take(block,used,n) {
    if n<block-used {return n;}
    return block-used;
}

fn cr_sha2_append(ctx,p,n,d) {
    let block=cr_sha2_block(d);
    if !cr_sha2_live_digest(ctx,d) || !cr_span(p,n) || cr_overlap(ctx,cr_sha2_size(block),p,n) {return 0;}
    let lo=load64(ctx+8);
    let hi=load64(ctx+16);
    if !cr_sha2_fits(block,hi,lo,n) {return 0;}
    if !n {return 1;}
    store64(ctx+8,lo+n);
    store64(ctx+16,hi+cr_sha2_carry(lo,n));
    let buf=ctx+88;
    let used=lo&(block-1);
    if used {
        let take=cr_sha2_take(block,used,n);
        cr_copy(buf+used,p,take);
        if used+take<block {return 1;}
        cr_sha2_compress(ctx,buf,block);
        p=p+take;
        n=n-take;
    }
    while n>=block {
        cr_sha2_compress(ctx,p,block);
        p=p+block;
        n=n-block;
    }
    if n {cr_copy(buf,p,n);}
    return 1;
}

fn cr_sha2_update(ctx,p,n,block) {return cr_sha2_append(ctx,p,n,block>>1);}
fn crypto_sha256_update(ctx,p,n) {return cr_sha2_append(ctx,p,n,32);}
fn crypto_sha384_update(ctx,p,n) {return cr_sha2_append(ctx,p,n,48);}
fn crypto_sha512_update(ctx,p,n) {return cr_sha2_append(ctx,p,n,64);}

// One marker byte precedes the zero padding and the big-endian bit length.
fn cr_sha2_extra_block(block,used) {return used>=block-(block>>3);}

fn cr_sha2_length(end,block,hi,lo) {
    if block==128 {cr_store64be(end-16,(hi<<3)|cr_shr64(lo,61));}
    cr_store64be(end-8,lo<<3);
    return 0;
}

fn cr_sha2_wide_pair(state,out) {
    cr_store64be(out,load64(state));
    cr_store64be(out+8,load64(state+8));
    return 0;
}
fn cr_sha2_emit(state,out,d) {
    if d==32 {
        let i=0;
        while i<8 {
            cr_store32be(out+i*4,load64(state+i*8));
            i=i+1;
        }
        return 32;
    }
    cr_sha2_wide_pair(state,out);
    cr_sha2_wide_pair(state+16,out+16);
    cr_sha2_wide_pair(state+32,out+32);
    if d==48 {return 48;}
    cr_sha2_wide_pair(state+48,out+48);
    return 64;
}

fn cr_sha2_finish(ctx,out,digest) {
    let block=cr_sha2_block(digest);
    let size=cr_sha2_size(block);
    if !cr_sha2_live_digest(ctx,digest) || !cr_span(out,digest) || cr_overlap(ctx,size,out,digest) {return 0;}
    let lo=load64(ctx+8);
    let hi=load64(ctx+16);
    if !cr_sha2_fits(block,hi,lo,0) {return 0;}
    let buf=ctx+88;
    let used=lo&(block-1);
    store8(buf+used,128);
    cr_fill(buf+used+1,0,block-used-1);
    if cr_sha2_extra_block(block,used) {
        cr_sha2_compress(ctx,buf,block);
        cr_fill(buf,0,block);
    }
    cr_sha2_length(buf+block,block,hi,lo);
    cr_sha2_compress(ctx,buf,block);
    cr_sha2_emit(ctx+24,out,digest);
    crypto_wipe(ctx,size);
    return 1;
}

fn cr_sha2_final(ctx,out,block) {return cr_sha2_finish(ctx,out,block>>1);}
fn crypto_sha256_final(ctx,out) {return cr_sha2_finish(ctx,out,32);}
fn crypto_sha384_final(ctx,out) {return cr_sha2_finish(ctx,out,48);}
fn crypto_sha512_final(ctx,out) {return cr_sha2_finish(ctx,out,64);}

fn cr_sha2_digest(data,n,out,d) {
    let block=cr_sha2_block(d);
    if !cr_span(data,n) || !cr_span(out,d) || !cr_sha2_fits(block,0,0,n) {return 0;}
    let size=cr_sha2_size(block);
    let ctx=cr_alloc(size);
    if !ctx {return 0;}
    let ok=cr_sha2_start(ctx,d) && cr_sha2_append(ctx,data,n,d) && cr_sha2_finish(ctx,out,d);
    cr_free(ctx,size);
    return ok;
}

fn cr_sha2_hash(data,n,out,block) {return cr_sha2_digest(data,n,out,block>>1);}
fn crypto_sha256(data,n,out) {return cr_sha2_digest(data,n,out,32);}
fn crypto_sha384(data,n,out) {return cr_sha2_digest(data,n,out,48);}
fn crypto_sha512(data,n,out) {return cr_sha2_digest(data,n,out,64);}
