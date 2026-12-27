// RFC 8439. Callers own all buffers and must supply accessible storage of
// the indicated lengths. A zero-length byte string may have address zero.
// Public functions return 1 on success. On failure they return 0 and leave
// all caller storage untouched. Scratch is private to one call and wiped.
import "common.flex";

// Each 64-byte block consumes one IETF ChaCha20 counter. Calculate the
// remaining capacity before processing any bytes, including a partial block.
fn cr_chacha_fits(counter,n) {
    return counter>=0 && counter<=0xffffffff && n>=0 && n<=((0x100000000-counter)<<6);
}

fn cr_chacha_args(key,nonce,counter,input,n,out) {
    if !cr_chacha_fits(counter,n) || !cr_span(key,32) || !cr_span(nonce,12) {return 0;}
    if !cr_span(input,n) || !cr_span(out,n) {return 0;}
    if cr_overlap(out,n,key,32) || cr_overlap(out,n,nonce,12) {return 0;}
    return input==out || !cr_overlap(input,n,out,n);
}

// The first 64 bytes of scratch hold the input state, the next 64 hold
// the working state and then the serialized block. Words are little endian.
fn cr_chacha_init(s,key,nonce) {
    cr_store32le(s,0x61707865);
    cr_store32le(s+4,0x3320646e);
    cr_store32le(s+8,0x79622d32);
    cr_store32le(s+12,0x6b206574);
    cr_copy(s+16,key,32);
    cr_copy(s+52,nonce,12);
    return s;
}

fn cr_chacha_quarter(pa,pb,pc,pd) {
    let a=cr_load32le(pa);
    let b=cr_load32le(pb);
    let c=cr_load32le(pc);
    let d=cr_load32le(pd);
    a=(a+b)&0xffffffff;
    d=cr_rotl32(d^a,16);
    c=(c+d)&0xffffffff;
    b=cr_rotl32(b^c,12);
    a=(a+b)&0xffffffff;
    d=cr_rotl32(d^a,8);
    c=(c+d)&0xffffffff;
    b=cr_rotl32(b^c,7);
    cr_store32le(pa,a);
    cr_store32le(pb,b);
    cr_store32le(pc,c);
    cr_store32le(pd,d);
    return 0;
}

fn cr_chacha_double(x) {
    cr_chacha_quarter(x,   x+16,x+32,x+48);
    cr_chacha_quarter(x+4, x+20,x+36,x+52);
    cr_chacha_quarter(x+8, x+24,x+40,x+56);
    cr_chacha_quarter(x+12,x+28,x+44,x+60);
    cr_chacha_quarter(x,   x+20,x+40,x+60);
    cr_chacha_quarter(x+4, x+24,x+44,x+48);
    cr_chacha_quarter(x+8, x+28,x+32,x+52);
    cr_chacha_quarter(x+12,x+16,x+36,x+56);
    return 0;
}

fn cr_chacha_block(s,counter) {
    cr_store32le(s+48,counter);
    let x=cr_copy(s+64,s,64);
    let i=0;
    while i<10 {
        cr_chacha_double(x);
        i=i+1;
    }
    i=0;
    while i<64 {
        cr_store32le(x+i,cr_load32le(x+i)+cr_load32le(s+i));
        i=i+4;
    }
    return x;
}

fn cr_chacha_xor(s,counter,input,n,out) {
    while n>0 {
        let block=cr_chacha_block(s,counter);
        let take=n;
        if take>64 {take=64;}
        let i=0;
        while i+8<=take {
            store64(out+i,load64(input+i)^load64(block+i));
            i=i+8;
        }
        while i<take {
            store8(out+i,load8(input+i)^load8(block+i));
            i=i+1;
        }
        counter=counter+1;
        input=input+take;
        out=out+take;
        n=n-take;
    }
    return 1;
}

// Unauthenticated stream cipher. Use a unique (32-byte key, 12-byte nonce,
// 32-bit block counter) for every block. The n-byte output may be exactly
// input, otherwise it must be disjoint from all inputs. Uses 128 bytes.
fn crypto_chacha20_xor(key,nonce,counter,input,n,out) {
    if !cr_chacha_args(key,nonce,counter,input,n,out) {return 0;}
    let s=cr_alloc(128);
    if !s {return 0;}
    cr_chacha_init(s,key,nonce);
    cr_chacha_xor(s,counter,input,n,out);
    cr_free(s,128);
    return 1;
}

// Poly1305 scratch layout in bytes, initially zeroed by cr_alloc:
// 0..39 clamped r, 40..79 accumulator h, 80..95 pad, 96..111 final block.
// Both r and h use five little-endian 26-bit limbs, one per 64-bit word.
fn cr_poly_init(p,key) {
    let lo=load64(key)&0x0ffffffc0fffffff;
    let hi=load64(key+8)&0x0ffffffc0ffffffc;
    store64(p,lo&0x3ffffff);
    store64(p+8,(lo>>26)&0x3ffffff);
    store64(p+16,((lo>>52)|(hi<<12))&0x3ffffff);
    store64(p+24,(hi>>14)&0x3ffffff);
    store64(p+32,hi>>40);
    store64(p+80,load64(key+16));
    store64(p+88,load64(key+24));
    return p;
}

// Carry in radix B=2^26. B^5 = 5 modulo 2^130-5. Propagate the
// folded carry once more into h1, which may then exceed 26 bits.
fn cr_poly_carry(p,d0,d1,d2,d3,d4) {
    d1=d1+(d0>>26);
    d2=d2+(d1>>26);
    d3=d3+(d2>>26);
    d4=d4+(d3>>26);
    let h0=(d0&0x3ffffff)+5*(d4>>26);
    store64(p+40,h0&0x3ffffff);
    store64(p+48,(d1&0x3ffffff)+(h0>>26));
    store64(p+56,d2&0x3ffffff);
    store64(p+64,d3&0x3ffffff);
    store64(p+72,d4&0x3ffffff);
    return 0;
}

// m is a full 16-byte buffer. The implicit 1 of a full block is bit
// 128 (bit 24 in limb 4). Short, unpadded messages encode it inside m.
fn cr_poly_block(p,m,hibit) {
    let h0=load64(p+40)+(cr_load32le(m)&0x3ffffff);
    let h1=load64(p+48)+((cr_load32le(m+3)>>2)&0x3ffffff);
    let h2=load64(p+56)+((cr_load32le(m+6)>>4)&0x3ffffff);
    let h3=load64(p+64)+((cr_load32le(m+9)>>6)&0x3ffffff);
    let h4=load64(p+72)+((cr_load32le(m+12)>>8)|hibit);
    let r0=load64(p);
    let r1=load64(p+8);
    let r2=load64(p+16);
    let r3=load64(p+24);
    let r4=load64(p+32);
    let s1=5*r1;
    let s2=5*r2;
    let s3=5*r3;
    let s4=5*r4;
    // h_i < 3B and r_i < B, so each sum is below 63 B^2 < 2^58.
    let d0=h0*r0+h1*s4+h2*s3+h3*s2+h4*s1;
    let d1=h0*r1+h1*r0+h2*s4+h3*s3+h4*s2;
    let d2=h0*r2+h1*r1+h2*r0+h3*s4+h4*s3;
    let d3=h0*r3+h1*r2+h2*r1+h3*r0+h4*s4;
    let d4=h0*r4+h1*r3+h2*r2+h3*r1+h4*r0;
    return cr_poly_carry(p,d0,d1,d2,d3,d4);
}

// Process one complete string. RFC 8439 AEAD pads each string separately
// to a multiple of 16. Standalone Poly1305 instead appends a 1 immediately
// after its last partial block's data. Neither adds a block for empty input.
fn cr_poly_update(p,input,n,pad16) {
    while n>=16 {
        cr_poly_block(p,input,0x1000000);
        input=input+16;
        n=n-16;
    }
    if n {
        let last=p+96;
        cr_fill(last,0,16);
        cr_copy(last,input,n);
        store8(last+n,1-pad16);
        cr_poly_block(p,last,pad16<<24);
    }
    return 0;
}

// h is below twice the modulus. The carry out of h+5 is exactly the bit
// indicating h >= 2^130-5. Adding 5 times that bit implements subtraction
// of the modulus when only the low 128 result bits will be retained.
fn cr_poly_reduce_bit(h0,h1,h2,h3,h4) {
    let c=(h0+5)>>26;
    c=(h1+c)>>26;
    c=(h2+c)>>26;
    c=(h3+c)>>26;
    return (h4+c)>>26;
}

// Carry out of an unsigned word addition, using only bit operations.
fn cr_poly_add_carry(a,b) {
    let sum=a+b;
    return (((a&b)|((a|b)&(~sum)))>>63)&1;
}

fn cr_poly_finish(p,tag) {
    let h0=load64(p+40);
    let h1=load64(p+48);
    let h2=load64(p+56);
    let h3=load64(p+64);
    let h4=load64(p+72);
    let c=cr_poly_reduce_bit(h0,h1,h2,h3,h4);
    // Merge pairs of limbs, carrying the excess from h1 at bit 52.
    // Pack the low 128 bits and add the pad modulo 2^128.
    let low=h0+(h1<<26)+5*c;
    let mid=h2+(h3<<26)+(low>>52);
    let a=(low&0xfffffffffffff)|(mid<<52);
    let b=(mid>>12)+(h4<<40);
    let pad=load64(p+80);
    let carry=cr_poly_add_carry(a,pad);
    store64(tag,a+pad);
    store64(tag+8,b+load64(p+88)+carry);
    return 0;
}

// Standalone Poly1305. The caller must never reuse the 32-byte one-time
// key. The 16-byte tag must be disjoint from key and msg. Uses 112 bytes.
fn crypto_poly1305(key,msg,n,tag) {
    if !cr_span(key,32) || !cr_span(msg,n) || !cr_span(tag,16) {return 0;}
    if cr_overlap(tag,16,key,32) || cr_overlap(tag,16,msg,n) {return 0;}
    let p=cr_alloc(112);
    if !p {return 0;}
    cr_poly_init(p,key);
    cr_poly_update(p,msg,n,0);
    cr_poly_finish(p,tag);
    cr_free(p,112);
    return 1;
}

fn cr_chacha_aead_args(key,nonce,aad,an,text,n,out,tag) {
    if !cr_chacha_args(key,nonce,1,text,n,out) {return 0;}
    if !cr_span(aad,an) || !cr_span(tag,16) {return 0;}
    if cr_overlap(tag,16,key,32) || cr_overlap(tag,16,nonce,12) {return 0;}
    if cr_overlap(tag,16,aad,an) || cr_overlap(tag,16,text,n) {return 0;}
    return !cr_overlap(out,n,aad,an) && !cr_overlap(out,n,tag,16);
}

// One allocation for both private states. Only block zero supplies the
// Poly1305 key. All payload processing starts at block one.
fn cr_chacha_aead_init(key,nonce) {
    let s=cr_alloc(240);
    if !s {return 0;}
    cr_chacha_init(s,key,nonce);
    cr_poly_init(s+128,cr_chacha_block(s,0));
    return s;
}

fn cr_chacha_aead_tag(p,aad,an,cipher,n,tag) {
    cr_poly_update(p,aad,an,1);
    cr_poly_update(p,cipher,n,1);
    store64(p+96,an);
    store64(p+104,n);
    cr_poly_block(p,p+96,0x1000000);
    return cr_poly_finish(p,tag);
}

// Detached ChaCha20-Poly1305. Use a unique 12-byte nonce per 32-byte key.
// At most (2^32-1)*64 payload bytes. The 16-byte tag must be disjoint
// from every other buffer. The n-byte out may equal msg exactly and must
// otherwise be disjoint from all inputs, including the an bytes of AAD.
// Both AEAD functions use 240 bytes of temporary storage.
fn crypto_chacha20poly1305_seal(key,nonce,aad,an,msg,n,out,tag) {
    if !cr_chacha_aead_args(key,nonce,aad,an,msg,n,out,tag) {return 0;}
    let s=cr_chacha_aead_init(key,nonce);
    if !s {return 0;}
    cr_chacha_xor(s,1,msg,n,out);
    cr_chacha_aead_tag(s+128,aad,an,out,n,tag);
    cr_free(s,240);
    return 1;
}

// Same sizes and overlap rules as seal, with cipher in place of msg.
// Authenticate the entire ciphertext first. Failed authentication leaves
// even an in-place ciphertext unchanged. The comparison covers all 16 bytes.
fn crypto_chacha20poly1305_open(key,nonce,aad,an,cipher,n,tag,out) {
    if !cr_chacha_aead_args(key,nonce,aad,an,cipher,n,out,tag) {return 0;}
    let s=cr_chacha_aead_init(key,nonce);
    if !s {return 0;}
    let expected=s+224;
    cr_chacha_aead_tag(s+128,aad,an,cipher,n,expected);
    let ok=crypto_equal(expected,tag,16);
    if ok {cr_chacha_xor(s,1,cipher,n,out);}
    cr_free(s,240);
    return ok;
}
