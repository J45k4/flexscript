// WebAuthn RS256 only. The caller checks the COSE type, algorithm, field
// widths and exponent 65537, and supplies the SHA-256 digest of the message.
// The three input buffers are read-only and use big-endian wire order.
import "../crypto/common.flex";

// Require an odd, full-width 2048-bit public modulus. This checks the
// wire profile, without attempting to establish how the key was generated.
fn fido_rs256_valid(modulus) {
    if !cr_span(modulus,256) {return 0;}
    return load8(modulus)>=128 && (load8(modulus+255)&1)==1;
}

// Each integer has 64 little-endian base-2^32 digits in 512 bytes.
fn frs256_unpack_digit(d,src,i) {store64(d+8*i,cr_load32be(src+252-4*i));}
fn frs256_pack_digit(dst,a,i) {cr_store32be(dst+252-4*i,load64(a+8*i));}
fn frs256_unpack(d,src) {
    let i=0;
    while i<64 {frs256_unpack_digit(d,src,i);i=i+1;}
}
fn frs256_pack(dst,a) {
    let i=0;
    while i<64 {frs256_pack_digit(dst,a,i);i=i+1;}
}
fn frs256_diff(x,y,borrow) {return x-(y-borrow);}
fn frs256_sub(d,a,b) {
    let borrow=0;
    let i=0;
    while i<512 {
        let w=frs256_diff(load64(a+i),load64(b+i),borrow);
        store64(d+i,w&0xffffffff);
        borrow=w>>32;
        i=i+8;
    }
    return borrow;
}

// R = 2^2048. For 0 <= top*R+t < 2n a single subtraction suffices.
// A carry beyond R pays any borrow from the low 64 digits. d and t
// must be disjoint so the unreduced digits can be retained when needed.
fn frs256_keep(top,borrow) {return top+borrow<0;}
fn frs256_reduce(d,t,n,top) {
    let borrow=frs256_sub(d,t,n);
    if frs256_keep(top,borrow) {
        let i=0;
        while i<512 {store64(d+i,load64(t+i));i=i+8;}
    }
}

// Newton iteration doubles the number of correct inverse bits at each
// step, starting with the inverse of an odd digit modulo 2.
fn frs256_factor(low) {
    let inv=1;
    let i=0;
    while i<5 {
        inv=(inv*(2-low*inv))&0xffffffff;
        i=i+1;
    }
    return (-inv)&0xffffffff;
}
// (2^32-1)^2 + 2*(2^32-1) = 2^64-1. Retain the unsigned high half
// even when the arithmetic right shift propagates a set sign bit.
fn frs256_high(w) {return (w>>32)&0xffffffff;}
fn frs256_acc(d,product,digit,carry) {
    let w=product+digit+carry;
    store64(d,w&0xffffffff);
    return frs256_high(w);
}

// Coarsely integrated operand scanning, x <- x*y/R mod n. Both inputs
// are reduced and may coincide. Each round adds x*y_i, then q*n to
// cancel the low digit, then drops it. The accumulator stays below x+n.
fn frs256_mul(x,y,n,t,factor) {
    crypto_wipe(t,512);
    let top=0;
    let i=0;
    while i<512 {
        let digit=load64(y+i);
        let carry=0;
        let j=0;
        while j<512 {
            carry=frs256_acc(t+j,digit*load64(x+j),load64(t+j),carry);
            j=j+8;
        }
        let first=carry;
        let q=(load64(t)*factor)&0xffffffff;
        carry=frs256_high(q*load64(n)+load64(t));
        j=8;
        while j<512 {
            carry=frs256_acc(t+j-8,q*load64(n+j),load64(t+j),carry);
            j=j+8;
        }
        top=frs256_acc(t+504,top,first,carry);
        i=i+8;
    }
    frs256_reduce(x,t,n,top);
}

// Start with R mod n = R-n since R/2 < n < R. After 32 doublings
// x represents 2^32 in Montgomery form. Six Montgomery squarings
// give 2^(32*64) * R = R^2 mod n for conversion of the signature.
fn frs256_r2(x,n,t,factor) {
    crypto_wipe(t,512);
    frs256_sub(x,t,n);
    let i=0;
    while i<32 {
        let carry=0;
        let j=0;
        while j<512 {
            let digit=load64(x+j);
            carry=frs256_acc(t+j,digit,digit,carry);
            j=j+8;
        }
        frs256_reduce(x,t,n,carry);
        i=i+1;
    }
    i=0;
    while i<6 {frs256_mul(x,x,n,t,factor);i=i+1;}
}

// RFC 8017 section 5.2.2, fixed e = 2^16+1. Return the recovered
// 256-byte encoding in the 2048-byte workspace or zero for s >= n.
fn frs256_recover(p,modulus,sig) {
    let n=p;let s=p+512;let x=p+1024;let t=p+1536;
    frs256_unpack(n,modulus);
    frs256_unpack(s,sig);
    if !frs256_sub(x,s,n) {return 0;}
    let factor=frs256_factor(load64(n));
    frs256_r2(x,n,t,factor);
    frs256_mul(x,s,n,t,factor);
    let i=0;
    while i<16 {frs256_mul(x,x,n,t,factor);i=i+1;}
    // Multiplying by the original, ordinary s also removes the factor R.
    frs256_mul(x,s,n,t,factor);
    frs256_pack(t,x);
    return t;
}

// RFC 8017 section 9.2. Compare all bytes of 00 01 FF*202 00,
// the SHA-256 DigestInfo prefix (including NULL), and the digest.
fn frs256_pad64(p) {
    let a=load64(p)&load64(p+8)&load64(p+16)&load64(p+24);
    return a&load64(p+32)&load64(p+40)&load64(p+48)&load64(p+56);
}
fn frs256_match(em,digest,pad0,pad1,pad2) {
    let diff=cr_load32be(em)^0x0001ffff;
    diff=cr_diff(diff,pad0&pad1&pad2,-1);
    diff=cr_diff(diff,load64(em+196),-1);
    diff=cr_diff(diff,cr_load64be(em+204),0x003031300d060960);
    diff=cr_diff(diff,cr_load64be(em+212),0x8648016503040201);
    diff=cr_diff(diff,cr_load32be(em+220),0x05000420);
    return cr_diff32(diff,em+224,digest)==0;
}
fn frs256_encoded(em,digest) {
    return frs256_match(em,digest,frs256_pad64(em+4),frs256_pad64(em+68),frs256_pad64(em+132));
}

fn fido_rs256_verify(modulus,digest,sig) {
    if !fido_rs256_valid(modulus) || !cr_span(digest,32) || !cr_span(sig,256) {return 0;}
    let p=cr_alloc(2048);
    if !p {return 0;}
    let em=frs256_recover(p,modulus,sig);
    let ok=em && frs256_encoded(em,digest);
    cr_free(p,2048);
    return ok;
}
