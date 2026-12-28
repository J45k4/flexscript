// RSA private operations for OpenSSH user authentication. The input is
// the complete RFC 8017 (n,e,d,p,q,qInv) record. Use only with a checked
// public blob. The caller verifies the exact SSH signature with that blob
// before releasing it. All temporary integers live in one wiped allocation.
import "hostkey.flex";

// Each base-2^32 digit occupies eight bytes, least significant first.
// b is the storage in bytes for ONE factor, rounded up to a whole digit.
// The product has 2*b storage and b bytes of wire capacity.
fn sir_width(k) {
    if k<256 || k>1024 {return 0;}
    return (k+7)&~7;
}
fn sir_unpack(d,b,p,n) {
    let i=0;
    while i<b {
        let word=0;let shift=0;
        while shift<32 && n>0 {
            n=n-1;word=word|(load8(p+n)<<shift);shift=shift+8;
        }
        store64(d+i,word);i=i+8;
    }
}
fn sir_pack(dst,n,a) {
    let i=0;
    while i<n {
        store8(dst+n-1-i,load64(a+8*(i>>2))>>(8*(i&3)));i=i+1;
    }
}
fn sir_is_one(a,b) {
    let diff=load64(a)^1;let i=8;
    while i<b {diff=diff|load64(a+i);i=i+8;}
    return !diff;
}
fn sir_restore_digit(x,m,mask,carry) {return x+(m&mask)+carry;}
fn sir_restore(d,m,b,mask) {
    let carry=0;let i=0;
    while i<b {
        let v=sir_restore_digit(load64(d+i),load64(m+i),mask,carry);
        store64(d+i,v&0xffffffff);carry=v>>32;
        i=i+8;
    }
}
// Shift in one bit. For x<m the full value is below 2m. Restore m
// exactly if subtracting it borrowed and the extra bit did not repay it.
fn sir_shift_digit(x,carry) {return 2*x+carry;}
fn sir_shift(x,m,b,bit) {
    let carry=bit;let i=0;
    while i<b {
        let v=sir_shift_digit(load64(x+i),carry);
        store64(x+i,v&0xffffffff);carry=v>>32;
        i=i+8;
    }
    sir_restore(x,m,b,carry+shk_rsa_sub(x,x,m,b));
}
fn sir_mod(x,a,size,m,b) {
    crypto_wipe(x,b);
    while size {
        size=size-8;let word=load64(a+size);let j=32;
        while j {j=j-1;sir_shift(x,m,b,(word>>j)&1);}
    }
}
// Add x*y to a b-byte low addend in d. Each successive high digit is
// assigned before being read. The full product fits in b+size bytes.
fn sir_product_digit(d,x,y,carry) {return frs256_acc(d,x*y,load64(d),carry);}
fn sir_product(d,x,b,y,size) {
    let i=0;
    while i<size {
        let digit=load64(y+i);let carry=0;let j=0;
        while j<b {
            carry=sir_product_digit(d+i+j,load64(x+j),digit,carry);
            j=j+8;
        }
        store64(d+i+b,carry);i=i+8;
    }
}

// EMSA-PKCS1-v1_5 for rsa-sha2-512 and rsa-sha2-256 only. Both DER
// DigestInfo headers have 19 bytes, including the NULL parameters.
fn sir_digest_info(p,h) {
    cr_store64be(p,0x003031300d060960+((h-32)<<40));
    cr_store64be(p+8,0x8648016503040201+((h-32)>>4));
    cr_store32be(p+16,0x05000400+h);
}
fn sir_em(p,k,id,msg,n) {
    if !sir_width(k) || (id!=3 && id!=4) {return 0;}
    let h=32;if id==3 {h=64;}
    store8(p,0);store8(p+1,1);cr_fill(p+2,255,k-h-22);
    sir_digest_info(p+k-h-20,h);
    if id==3 {return crypto_sha512(msg,n,p+k-h);}
    return crypto_sha256(msg,n,p+k-h);
}

// Each secret window reads all 16 entries. Only the public exponent,
// public storage width and fixed loop counters control the schedules.
fn sir_mask(digit,index) {return ((digit^index)-1)>>63;}
fn sir_window(k,bit) {return (load64(k+8*(bit>>5))>>(bit&31))&15;}
fn sir_gather(d,table,digit,b) {
    crypto_wipe(d,b);
    let i=0;
    while i<16 {
        let mask=sir_mask(digit,i);let j=0;
        while j<b {
            store64(d+j,load64(d+j)|(load64(table+j)&mask));j=j+8;
        }
        table=table+b;i=i+1;
    }
}
// x and table[0] enter in Montgomery form, table[0] is one. Include
// all 128 extra bits of k, including any leading zero windows.
fn sir_pow(x,k,m,t,factor,b,table) {
    let selected=table+16*b;
    let i=1;
    while i<16 {
        let entry=table+i*b;
        cr_copy(entry,entry-b,b);
        shk_rsa_mul(entry,x,m,t,factor,b);i=i+1;
    }
    cr_copy(x,table,b);
    let bit=4*(b+32);
    while bit {
        bit=bit-4;
        let digit=sir_window(k,bit);
        sir_gather(selected,table,digit,b);
        i=0;
        while i<4 {shk_rsa_mul(x,x,m,t,factor,b);i=i+1;}
        shk_rsa_mul(x,selected,m,t,factor,b);
    }
}
fn sir_random(d,b) {
    if !crypto_random(d,b) {return 0;}
    let i=0;let nonzero=0;
    while i<b {
        let v=load64(d+i)&0xffffffff;
        store64(d+i,v);nonzero=nonzero|v;i=i+8;
    }
    return nonzero!=0;
}
fn sir_blind(k,order,b,r) {
    if !sir_random(r,32) {return 0;}
    sir_product(k,order,b,r,32);
    return 1;
}
// m may have leading zero digits if the modulus has an odd bit count.
// Accumulate R and R^2 with one subtraction per bit, starting at one.
fn sir_radix(one,rr,m,b) {
    crypto_wipe(one,b);store64(one,1);
    let j=0;
    while j<4*b {sir_shift(one,m,b,0);j=j+1;}
    cr_copy(rr,one,b);j=0;
    while j<4*b {sir_shift(rr,m,b,0);j=j+1;}
}
// One CRT branch, m=p or q. First establish e*(d mod (m-1)) == 1
// modulo m-1. Blind the message by r^e and both secret exponents by
// independent 128-bit multiples of m-1. The random input to reduction
// has at least 128 extra bits. Verify the inverse before using it.
// Scratch: eleven factor widths plus sixteen table entries and a gather.
fn sir_branch(out,em,d,e,m,b,w) {
    let one=w;let order=w+b;let rr=w+2*b;let t=w+3*b;
    let x=w+4*b;let inv=w+5*b;let r=w+6*b;let k=w+7*b;
    let u=w+9*b;let table=w+11*b;
    crypto_wipe(one,b);store64(one,1);
    shk_rsa_sub(order,m,one,b);
    sir_mod(k,d,2*b,order,b);
    store64(t,e);crypto_wipe(u,b);sir_product(u,k,b,t,8);
    sir_mod(x,u,b+8,order,b);
    if !sir_is_one(x,b) || !sir_blind(k,order,b,t) {return 0;}

    let factor=frs256_factor(load64(m));
    sir_radix(table,rr,m,b);
    if !sir_random(u,b+32) {return 0;}
    sir_mod(r,u,b+32,m,b);
    shk_rsa_mul(r,rr,m,t,factor,b);
    // r^((m-2)+z*(m-1)) is the inverse in the prime field.
    shk_rsa_sub(u,order,one,b);
    if !sir_blind(u,order,b,t) {return 0;}
    cr_copy(inv,r,b);sir_pow(inv,u,m,t,factor,b,table);
    cr_copy(x,r,b);shk_rsa_mul(x,inv,m,t,factor,b);
    if !crypto_equal(x,table,b) {return 0;}

    // x is Montgomery one. The public exponent may use ordinary bits.
    let bit=0x80000000;
    while bit {
        shk_rsa_mul(x,x,m,t,factor,b);
        if e&bit {shk_rsa_mul(x,r,m,t,factor,b);}
        bit=bit>>1;
    }
    sir_mod(out,em,2*b,m,b);
    shk_rsa_mul(out,rr,m,t,factor,b);
    shk_rsa_mul(out,x,m,t,factor,b);
    sir_pow(out,k,m,t,factor,b,table);
    shk_rsa_mul(out,inv,m,t,factor,b);
    shk_rsa_mul(out,one,m,t,factor,b);
    return 1;
}

// Key storage: k, b, e, one spare word, then p, q, qInv, d, n.
// The inner sequence is n,e,d,qInv,p,q while the public blob carries
// e before n. Require both copies to match, including canonical mpints.
fn sir_size() {return 32+7*1024;}
fn sir_field(c,d,b) {
    let p=shk_mpint(c);if !p || sw_length(c)>b/2 {return 0;}
    sir_unpack(d,b,p,sw_length(c));
    return 1;
}
fn sir_match(c,p,n) {
    let got=shk_mpint(c);
    return got && sw_length(c)==n && crypto_equal(got,p,n);
}
fn sir_key(c,blob,bn,key) {
    sw_begin(key,blob,bn);
    if !sw_match(key,"ssh-rsa") || !sw_match(c,"ssh-rsa") {return 0;}
    let e=shk_exponent(key);
    let modulus=shk_mpint(key);let k=sw_length(key);
    if !modulus || sw_left(key)!=0 || !shk_rsa_profile(modulus,k,e)
        || !sir_match(c,modulus,k) || shk_exponent(c)!=e {return 0;}
    let b=sir_width(k);
    store64(key,k);store64(key+8,b);store64(key+16,e);
    let p=key+32;let q=p+b;let iq=q+b;let d=iq+b;let n=d+2*b;
    sir_unpack(n,2*b,modulus,k);
    return sir_field(c,d,2*b) && sir_field(c,iq,b) && sir_field(c,p,b) && sir_field(c,q,b)
        && (load64(p)&1) && (load64(q)&1) && (load64(d)&1);
}
// Validate n=p*q, d<n, qInv<p and q*qInv mod p == 1. The input parser
// already required nonzero positive odd factors and a full-size modulus.
fn sir_consistent(p,q,iq,d,n,b,w) {
    if !shk_rsa_sub(w,d,n,2*b) || !shk_rsa_sub(w,iq,p,b) {return 0;}
    crypto_wipe(w,b);sir_product(w,p,b,q,b);
    if !crypto_equal(w,n,2*b) {return 0;}
    crypto_wipe(w,b);sir_product(w,iq,b,q,b);
    sir_mod(w+2*b,w,2*b,p,b);
    return sir_is_one(w+2*b,b);
}
// RFC 8017 section 5.2.1: h = (s1-s2)*qInv mod p, s = s2 + q*h.
// Neither the factors nor the CRT residues are assumed to be ordered.
fn sir_combine(s,a,z,p,q,iq,b,w) {
    let h=w;let product=w+b;
    sir_mod(h,z,b,p,b);
    sir_restore(h,p,b,shk_rsa_sub(h,a,h,b));
    crypto_wipe(product,b);sir_product(product,h,b,iq,b);
    sir_mod(h,product,2*b,p,b);
    cr_copy(s,z,b);sir_product(s,h,b,q,b);
}
fn sir_compute(key,id,msg,n,raw,w) {
    let k=load64(key);let b=load64(key+8);let e=load64(key+16);
    let p=key+32;let q=p+b;let iq=q+b;let d=iq+b;let modulus=d+2*b;
    let em=w;let a=w+2*b;let z=w+3*b;let scratch=w+4*b;
    if !sir_consistent(p,q,iq,d,modulus,b,w) || !sir_em(scratch,k,id,msg,n) {return 0;}
    sir_unpack(em,2*b,scratch,k);
    if !sir_branch(a,em,d,e,p,b,scratch) || !sir_branch(z,em,d,e,q,b,scratch) {return 0;}
    sir_combine(em,a,z,p,q,iq,b,scratch);
    sir_pack(raw,k,em);
    return k;
}
// Internal, unverified candidate only. Do not copy to an SSH packet
// until the independent public operation has verified every byte.
fn sir_candidate(key,id,msg,n,raw) {
    let b=sir_width(load64(key));
    if !b || b!=load64(key+8) || (id!=3 && id!=4) {return 0;}
    let w=cr_alloc(32*b);if !w {return 0;}
    let k=sir_compute(key,id,msg,n,raw,w);
    cr_free(w,32*b);
    return k;
}
