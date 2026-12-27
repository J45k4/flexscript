// OpenBSD bcrypt_pbkdf for the OpenSSH aes256-ctr private-key format.
// Fixed 16-byte salt, 48-byte output, no password truncation. Blowfish
// uses secret-indexed S-boxes. This code makes no constant-time claim.
import "../crypto/kdf.flex";
import "bcrypt-pi.flex";

fn skey_bcrypt_cost(rounds) {return rounds>=1 && rounds<=256;}

// 18 P entries then 4 * 256 S entries, all in 8-byte slots. Blowfish
// uses the four bytes of x from most significant to least significant.
fn skey_bf_f(w,x) {
    let a=load64(w+144+8*((x>>24)&255));
    let b=load64(w+2192+8*((x>>16)&255));
    let c=load64(w+4240+8*((x>>8)&255));
    let d=load64(w+6288+8*(x&255));
    return (((a+b)^c)+d)&0xffffffff;
}

// Pack left in the high 32 bits and right in the low 32 bits. Two
// Feistel rounds per iteration, then exchange the output halves.
fn skey_bf_encipher(w,block) {
    let l=((block>>32)&0xffffffff)^load64(w);
    let r=block&0xffffffff;
    let p=w+8;
    while p<w+136 {
        r=r^skey_bf_f(w,l)^load64(p);
        l=l^skey_bf_f(w,r)^load64(p+8);
        p=p+16;
    }
    return ((r^load64(w+136))<<32)|l;
}

// The key and optional salt are SHA-512 digests. Both streams cycle
// every 64 bytes. One continuous encryption chain updates P then S.
fn skey_bf_expand(w,key,salt) {
    let i=0;
    while i<18 {
        let p=w+i*8;
        store64(p,load64(p)^cr_load32be(key+((4*i)&63)));
        i=i+1;
    }
    let block=0;
    i=0;
    while i<1042 {
        if salt {block=block^cr_load64be(salt+((4*i)&63));}
        block=skey_bf_encipher(w,block);
        store64(w+8*i,(block>>32)&0xffffffff);
        store64(w+8*i+8,block&0xffffffff);
        i=i+2;
    }
    return 0;
}

fn skey_bcrypt_hash(w,pass_hash,salt_hash,out) {
    skey_bf_init(w);
    skey_bf_expand(w,pass_hash,salt_hash);
    let i=0;
    while i<64 {
        skey_bf_expand(w,salt_hash,0);
        skey_bf_expand(w,pass_hash,0);
        i=i+1;
    }
    let text="OxychromaticBlowfishSwatDynamite";
    i=0;
    while i<32 {
        let block=cr_load64be(text+i);
        let j=0;
        while j<64 {block=skey_bf_encipher(w,block);j=j+1;}
        // bcrypt_pbkdf serializes each 32-bit result little-endian.
        cr_store32le(out+i,block>>32);
        cr_store32le(out+i+4,block);
        i=i+8;
    }
    return 0;
}

// The first salt input is salt || BE32(count). Later inputs are the
// previous 32-byte bcrypt result, before folding it into the accumulator.
fn skey_bcrypt_block(w,pass_hash,salt,rounds,count,fold) {
    let digest=w+8336;
    let u=digest+64;
    cr_copy(u,salt,16);
    cr_store32be(u+16,count);
    let n=20;
    crypto_wipe(fold,32);
    let i=0;
    while i<rounds {
        if !crypto_sha512(u,n,digest) {return 0;}
        skey_bcrypt_hash(w,pass_hash,digest,u);
        cr_pbkdf2_xor32(fold,u);
        n=32;
        i=i+1;
    }
    return 1;
}

// For 48 bytes bcrypt_pbkdf has stride 2. Interleave the first 24 bytes
// of the two independently numbered blocks, including the IV bytes.
fn skey_bcrypt_pair(out,blocks,i) {
    store8(out+2*i,load8(blocks+i));
    store8(out+2*i+1,load8(blocks+32+i));
    return 0;
}
fn skey_bcrypt_interleave(out,blocks) {
    let i=0;
    while i<24 {
        skey_bcrypt_pair(out,blocks,i);
        i=i+1;
    }
    return 1;
}

// Scratch holds 8336 bytes of P/S, a 64-byte salt digest, 32 bytes for
// the current result, the password digest and two 32-byte accumulators.
fn skey_bcrypt_pbkdf(pass,pass_n,salt,rounds,out) {
    if !skey_bcrypt_cost(rounds) || pass_n<1 || pass_n>1048576 ||
       !cr_span(pass,pass_n) || !cr_span(salt,16) || !cr_span(out,48) {return 0;}
    let w=cr_alloc(8560);
    if !w {return 0;}
    let pass_hash=w+8432;
    let blocks=pass_hash+64;
    let ok=crypto_sha512(pass,pass_n,pass_hash)
        && skey_bcrypt_block(w,pass_hash,salt,rounds,1,blocks)
        && skey_bcrypt_block(w,pass_hash,salt,rounds,2,blocks+32)
        && skey_bcrypt_interleave(out,blocks);
    cr_free(w,8560);
    return ok;
}
