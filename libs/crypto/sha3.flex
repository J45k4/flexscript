import "common.flex";

// FIPS 202 SHA3-224/256/384/512 and SHAKE128/256 on byte strings.
// Callers supply readable input and writable output (28/32/48/64 bytes for
// SHA-3, outlen bytes for SHAKE). Input, output and context must be disjoint.
// A zero-length span may be null. All operations except sizes return 1 on
// success or 0 on failure. Rejected calls leave output and state untouched.
// The caller owns an opaque *_size() byte context. Init starts a new message.
// The first SHAKE squeeze (even of zero bytes) ends absorption. Further squeezes
// continue the stream. Final emits the next requested bytes and wipes the
// context. Wipe abandoned contexts explicitly. Streaming needs no allocation.
// One-shot calls allocate, wipe and release one context.

// Lane index x+5*y, with the low bit of each little-endian word first.
fn cr_sha3_column(p) {
    return load64(p)^load64(p+40)^load64(p+80)^load64(p+120)^load64(p+160);
}
fn cr_sha3_theta(left,right) {return left^cr_rotl64(right,1);}
fn cr_sha3_chi(x,y,z) {return x^((~y)&z);}
requires writable_bytes(p,40);
reads bytes(p,40);
modifies bytes(p,40);
ensures load64(p+0)==(a^((~b)&c)^iota);
ensures load64(p+8)==(b^((~c)&d));
ensures load64(p+16)==(c^((~d)&e));
ensures load64(p+24)==(d^((~e)&a));
ensures load64(p+32)==(e^((~a)&b));
fn cr_sha3_row(p,a,b,c,d,e,iota) {
    store64(p,cr_sha3_chi(a,b,c)^iota);
    store64(p+8,cr_sha3_chi(b,c,d));
    store64(p+16,cr_sha3_chi(c,d,e));
    store64(p+24,cr_sha3_chi(d,e,a));
    store64(p+32,cr_sha3_chi(e,a,b));
    return 0;
}

fn cr_sha3_round(s,rc) {
    let c0=cr_sha3_column(s);
    let c1=cr_sha3_column(s+8);
    let c2=cr_sha3_column(s+16);
    let c3=cr_sha3_column(s+24);
    let c4=cr_sha3_column(s+32);
    let d0=cr_sha3_theta(c4,c1);
    let d1=cr_sha3_theta(c0,c2);
    let d2=cr_sha3_theta(c1,c3);
    let d3=cr_sha3_theta(c2,c4);
    let d4=cr_sha3_theta(c3,c0);

    // Apply theta and rho before overwriting any of the 25 input lanes.
    let a0=load64(s)^d0;
    let a1=cr_rotl64(load64(s+8)^d1,1);
    let a2=cr_rotl64(load64(s+16)^d2,62);
    let a3=cr_rotl64(load64(s+24)^d3,28);
    let a4=cr_rotl64(load64(s+32)^d4,27);
    let a5=cr_rotl64(load64(s+40)^d0,36);
    let a6=cr_rotl64(load64(s+48)^d1,44);
    let a7=cr_rotl64(load64(s+56)^d2,6);
    let a8=cr_rotl64(load64(s+64)^d3,55);
    let a9=cr_rotl64(load64(s+72)^d4,20);
    let a10=cr_rotl64(load64(s+80)^d0,3);
    let a11=cr_rotl64(load64(s+88)^d1,10);
    let a12=cr_rotl64(load64(s+96)^d2,43);
    let a13=cr_rotl64(load64(s+104)^d3,25);
    let a14=cr_rotl64(load64(s+112)^d4,39);
    let a15=cr_rotl64(load64(s+120)^d0,41);
    let a16=cr_rotl64(load64(s+128)^d1,45);
    let a17=cr_rotl64(load64(s+136)^d2,15);
    let a18=cr_rotl64(load64(s+144)^d3,21);
    let a19=cr_rotl64(load64(s+152)^d4,8);
    let a20=cr_rotl64(load64(s+160)^d0,18);
    let a21=cr_rotl64(load64(s+168)^d1,2);
    let a22=cr_rotl64(load64(s+176)^d2,61);
    let a23=cr_rotl64(load64(s+184)^d3,56);
    let a24=cr_rotl64(load64(s+192)^d4,14);

    // Pi sends (x,y) to (y,2*x+3*y mod 5). Fuse iota into chi on row zero.
    cr_sha3_row(s,a0,a6,a12,a18,a24,rc);
    cr_sha3_row(s+40,a3,a9,a10,a16,a22,0);
    cr_sha3_row(s+80,a1,a7,a13,a19,a20,0);
    cr_sha3_row(s+120,a4,a5,a11,a17,a23,0);
    cr_sha3_row(s+160,a2,a8,a14,a15,a21,0);
    return 0;
}

// Keccak-f[1600]. Each iota constant is an immediate, with no global table.
fn cr_sha3_permute(s) {
    cr_sha3_round(s,0x0000000000000001);
    cr_sha3_round(s,0x0000000000008082);
    cr_sha3_round(s,0x800000000000808a);
    cr_sha3_round(s,0x8000000080008000);
    cr_sha3_round(s,0x000000000000808b);
    cr_sha3_round(s,0x0000000080000001);
    cr_sha3_round(s,0x8000000080008081);
    cr_sha3_round(s,0x8000000000008009);
    cr_sha3_round(s,0x000000000000008a);
    cr_sha3_round(s,0x0000000000000088);
    cr_sha3_round(s,0x0000000080008009);
    cr_sha3_round(s,0x000000008000000a);
    cr_sha3_round(s,0x000000008000808b);
    cr_sha3_round(s,0x800000000000008b);
    cr_sha3_round(s,0x8000000000008089);
    cr_sha3_round(s,0x8000000000008003);
    cr_sha3_round(s,0x8000000000008002);
    cr_sha3_round(s,0x8000000000000080);
    cr_sha3_round(s,0x000000000000800a);
    cr_sha3_round(s,0x800000008000000a);
    cr_sha3_round(s,0x8000000080008081);
    cr_sha3_round(s,0x8000000000008080);
    cr_sha3_round(s,0x0000000080000001);
    cr_sha3_round(s,0x8000000080008008);
    return 0;
}

// State bytes 0..199 double as the absorb/squeeze buffer. Metadata stores
// the rate, the delimited suffix (negated while squeezing), and byte offset.
fn cr_sha3_size() {return 224;}
fn cr_sha3_init(ctx,rate,suffix) {
    if !cr_span(ctx,cr_sha3_size()) {return 0;}
    cr_fill(ctx,0,200);
    store64(ctx+200,rate);
    store64(ctx+208,suffix);
    store64(ctx+216,0);
    return 1;
}
fn cr_sha3_valid(ctx,rate,suffix,output) {
    if !cr_span(ctx,cr_sha3_size()) || load64(ctx+200)!=rate {return 0;}
    let tag=load64(ctx+208);
    let pos=load64(ctx+216);
    if pos<0 {return 0;}
    if tag==suffix {return pos<rate;}
    return output && suffix==0x1f && tag==-suffix && pos<=rate;
}
// Both directions stop at the rate boundary, before any capacity bytes.
fn cr_sha3_take(rate,pos,n) {
    if n<rate-pos {return n;}
    return rate-pos;
}
fn cr_sha3_update(ctx,rate,suffix,data,n) {
    if !cr_sha3_valid(ctx,rate,suffix,0) || !cr_span(data,n) {return 0;}
    if cr_overlap(ctx,cr_sha3_size(),data,n) {return 0;}
    let pos=load64(ctx+216);
    while n {
        let take=cr_sha3_take(rate,pos,n);
        let i=0;
        while i+8<=take {
            store64(ctx+pos+i,load64(ctx+pos+i)^load64(data+i));
            i=i+8;
        }
        while i<take {
            store8(ctx+pos+i,load8(ctx+pos+i)^load8(data+i));
            i=i+1;
        }
        data=data+take;
        n=n-take;
        pos=pos+take;
        if pos==rate {cr_sha3_permute(ctx);pos=0;}
    }
    store64(ctx+216,pos);
    return 1;
}

// The delimited suffix already includes the first pad bit. The last pad
// bit can occupy the same byte, so the second XOR reads the updated byte.
fn cr_sha3_pad(first,last,suffix) {
    store8(first,load8(first)^suffix);
    store8(last,load8(last)^0x80);
    return 0;
}
fn cr_sha3_output(ctx,rate,suffix,out,n,finish) {
    if !cr_sha3_valid(ctx,rate,suffix,1) || !cr_span(out,n) {return 0;}
    if cr_overlap(ctx,cr_sha3_size(),out,n) {return 0;}
    let pos=load64(ctx+216);
    if load64(ctx+208)==suffix {
        cr_sha3_pad(ctx+pos,ctx+rate-1,suffix);
        cr_sha3_permute(ctx);
        store64(ctx+208,-suffix);
        pos=0;
    }
    while n {
        if pos==rate {cr_sha3_permute(ctx);pos=0;}
        let take=cr_sha3_take(rate,pos,n);
        cr_copy(out,ctx+pos,take);
        pos=pos+take;
        n=n-take;
        out=out+take;
    }
    if finish {return crypto_wipe(ctx,cr_sha3_size());}
    store64(ctx+216,pos);
    return 1;
}
fn cr_sha3_hash(data,n,rate,suffix,out,outlen) {
    if !cr_span(data,n) || !cr_span(out,outlen) || cr_overlap(data,n,out,outlen) {return 0;}
    let ctx=cr_alloc(cr_sha3_size());
    if !ctx {return 0;}
    let ok=cr_sha3_init(ctx,rate,suffix) && cr_sha3_update(ctx,rate,suffix,data,n)
        && cr_sha3_output(ctx,rate,suffix,out,outlen,0);
    cr_free(ctx,cr_sha3_size());
    return ok;
}

fn crypto_sha3_224(data,n,out) {return cr_sha3_hash(data,n,144,6,out,28);}
fn crypto_sha3_224_size() {return cr_sha3_size();}
fn crypto_sha3_224_init(ctx) {return cr_sha3_init(ctx,144,6);}
fn crypto_sha3_224_update(ctx,data,n) {return cr_sha3_update(ctx,144,6,data,n);}
fn crypto_sha3_224_final(ctx,out) {return cr_sha3_output(ctx,144,6,out,28,1);}

fn crypto_sha3_256(data,n,out) {return cr_sha3_hash(data,n,136,6,out,32);}
fn crypto_sha3_256_size() {return cr_sha3_size();}
fn crypto_sha3_256_init(ctx) {return cr_sha3_init(ctx,136,6);}
fn crypto_sha3_256_update(ctx,data,n) {return cr_sha3_update(ctx,136,6,data,n);}
fn crypto_sha3_256_final(ctx,out) {return cr_sha3_output(ctx,136,6,out,32,1);}

fn crypto_sha3_384(data,n,out) {return cr_sha3_hash(data,n,104,6,out,48);}
fn crypto_sha3_384_size() {return cr_sha3_size();}
fn crypto_sha3_384_init(ctx) {return cr_sha3_init(ctx,104,6);}
fn crypto_sha3_384_update(ctx,data,n) {return cr_sha3_update(ctx,104,6,data,n);}
fn crypto_sha3_384_final(ctx,out) {return cr_sha3_output(ctx,104,6,out,48,1);}

fn crypto_sha3_512(data,n,out) {return cr_sha3_hash(data,n,72,6,out,64);}
fn crypto_sha3_512_size() {return cr_sha3_size();}
fn crypto_sha3_512_init(ctx) {return cr_sha3_init(ctx,72,6);}
fn crypto_sha3_512_update(ctx,data,n) {return cr_sha3_update(ctx,72,6,data,n);}
fn crypto_sha3_512_final(ctx,out) {return cr_sha3_output(ctx,72,6,out,64,1);}

fn crypto_shake128(data,n,out,outlen) {return cr_sha3_hash(data,n,168,0x1f,out,outlen);}
fn crypto_shake128_size() {return cr_sha3_size();}
fn crypto_shake128_init(ctx) {return cr_sha3_init(ctx,168,0x1f);}
fn crypto_shake128_update(ctx,data,n) {return cr_sha3_update(ctx,168,0x1f,data,n);}
fn crypto_shake128_squeeze(ctx,out,n) {return cr_sha3_output(ctx,168,0x1f,out,n,0);}
fn crypto_shake128_final(ctx,out,n) {return cr_sha3_output(ctx,168,0x1f,out,n,1);}

fn crypto_shake256(data,n,out,outlen) {return cr_sha3_hash(data,n,136,0x1f,out,outlen);}
fn crypto_shake256_size() {return cr_sha3_size();}
fn crypto_shake256_init(ctx) {return cr_sha3_init(ctx,136,0x1f);}
fn crypto_shake256_update(ctx,data,n) {return cr_sha3_update(ctx,136,0x1f,data,n);}
fn crypto_shake256_squeeze(ctx,out,n) {return cr_sha3_output(ctx,136,0x1f,out,n,0);}
fn crypto_shake256_final(ctx,out,n) {return cr_sha3_output(ctx,136,0x1f,out,n,1);}
