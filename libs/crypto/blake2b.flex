// Unkeyed BLAKE2b in sequential mode (RFC 7693). The private streaming
// operations let Argon2 absorb separate fields without assembling a copy.
import "common.flex";

// Each 4-bit digit selects one 64-bit message word, least significant
// digit first. Rounds 10 and 11 repeat the first two permutations.
fn cr_b2b_sigma(round) {
    if round==0 || round==10 {return 0xfedcba9876543210;}
    if round==1 || round==11 {return 0x357b20c16df984ae;}
    if round==2 {return 0x491763eadf250c8b;}
    if round==3 {return 0x8f04a562ebcd1397;}
    if round==4 {return 0xd386cb1efa427509;}
    if round==5 {return 0x91ef57d438b0a6c2;}
    if round==6 {return 0xb8293670a4def15c;}
    if round==7 {return 0xa2684f05931ce7bd;}
    if round==8 {return 0x5a417d2c803b9ef6;}
    return 0x0dc3e9bf5167482a;
}

fn cr_b2b_word(m,s,i) {
    return load64(m+8*((s>>(4*i))&15));
}

fn cr_b2b_iv(p) {
    store64(p,0x6a09e667f3bcc908);
    store64(p+8,0xbb67ae8584caa73b);
    store64(p+16,0x3c6ef372fe94f82b);
    store64(p+24,0xa54ff53a5f1d36f1);
    store64(p+32,0x510e527fade682d1);
    store64(p+40,0x9b05688c2b3e6c1f);
    store64(p+48,0x1f83d9abfb41bd6b);
    store64(p+56,0x5be0cd19137e2179);
    return 0;
}

fn cr_b2b_g(pa,pb,pc,pd,x,y) {
    let a=load64(pa);
    let b=load64(pb);
    let c=load64(pc);
    let d=load64(pd);
    a=a+b+x;
    d=cr_rotr64(d^a,32);
    c=c+d;
    b=cr_rotr64(b^c,24);
    a=a+b+y;
    d=cr_rotr64(d^a,16);
    c=c+d;
    b=cr_rotr64(b^c,63);
    store64(pa,a);
    store64(pb,b);
    store64(pc,c);
    store64(pd,d);
    return 0;
}

// ctx owns 352 bytes. h[8], v[16], the pending 128-byte block, total
// bytes absorbed, pending length, digest length, then one staging word.
// The total input fits in a signed word so the high counter word is zero.
fn cr_b2b_start(ctx,outlen) {
    cr_b2b_iv(ctx);
    store64(ctx,load64(ctx)^0x01010000^outlen);
    store64(ctx+320,0);
    store64(ctx+328,0);
    store64(ctx+336,outlen);
    return 0;
}

fn cr_b2b_compress(ctx,m,count,last) {
    let v=ctx+64;
    cr_copy(v,ctx,64);
    cr_b2b_iv(v+64);
    store64(v+96,load64(v+96)^count);
    store64(v+112,load64(v+112)^last);
    let r=0;
    while r<12 {
        let s=cr_b2b_sigma(r);
        cr_b2b_g(v,v+32,v+64,v+96,cr_b2b_word(m,s,0),cr_b2b_word(m,s,1));
        cr_b2b_g(v+8,v+40,v+72,v+104,cr_b2b_word(m,s,2),cr_b2b_word(m,s,3));
        cr_b2b_g(v+16,v+48,v+80,v+112,cr_b2b_word(m,s,4),cr_b2b_word(m,s,5));
        cr_b2b_g(v+24,v+56,v+88,v+120,cr_b2b_word(m,s,6),cr_b2b_word(m,s,7));
        cr_b2b_g(v,v+40,v+80,v+120,cr_b2b_word(m,s,8),cr_b2b_word(m,s,9));
        cr_b2b_g(v+8,v+48,v+88,v+96,cr_b2b_word(m,s,10),cr_b2b_word(m,s,11));
        cr_b2b_g(v+16,v+56,v+64,v+104,cr_b2b_word(m,s,12),cr_b2b_word(m,s,13));
        cr_b2b_g(v+24,v+32,v+72,v+112,cr_b2b_word(m,s,14),cr_b2b_word(m,s,15));
        r=r+1;
    }
    let i=0;
    while i<64 {
        store64(ctx+i,load64(ctx+i)^load64(v+i)^load64(v+64+i));
        i=i+8;
    }
    return 0;
}

// Keep even a full last block pending until another byte arrives. The
// final-block flag must apply to the actual last block, including at n=0.
fn cr_b2b_update(ctx,p,n) {
    let total=load64(ctx+320);
    let used=load64(ctx+328);
    while n>0 {
        if used==128 {
            cr_b2b_compress(ctx,ctx+192,total,0);
            used=0;
        }
        if used==0 && n>128 {
            total=total+128;
            cr_b2b_compress(ctx,p,total,0);
            p=p+128;
            n=n-128;
        } else {
            let take=128-used;
            if take>n {take=n;}
            cr_copy(ctx+192+used,p,take);
            total=total+take;
            used=used+take;
            p=p+take;
            n=n-take;
        }
    }
    store64(ctx+320,total);
    store64(ctx+328,used);
    return 0;
}

fn cr_b2b_final(ctx,out) {
    let used=load64(ctx+328);
    cr_fill(ctx+192+used,0,128-used);
    cr_b2b_compress(ctx,ctx+192,load64(ctx+320),-1);
    cr_copy(out,ctx,load64(ctx+336));
    return 0;
}

// Hash n readable bytes into a disjoint, writable outlen-byte buffer.
// outlen is 1..64 and selects a distinct digest. A null empty input is
// allowed. The caller owns both buffers. Wipe and release all 352 scratch
// bytes here. Return 1 on success or 0 without touching out on failure.
fn crypto_blake2b(data,n,out,outlen) {
    if outlen<1 || outlen>64 {return 0;}
    if !cr_span(data,n) || !cr_span(out,outlen) || cr_overlap(data,n,out,outlen) {return 0;}
    let ctx=cr_alloc(352);
    if !ctx {return 0;}
    cr_b2b_start(ctx,outlen);
    cr_b2b_update(ctx,data,n);
    cr_b2b_final(ctx,out);
    cr_free(ctx,352);
    return 1;
}
