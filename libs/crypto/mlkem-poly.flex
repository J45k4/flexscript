// FIPS 203 polynomial operations. ML-KEM-768 uses 256 coefficients modulo
// q=3329, stored as canonical 64-bit words. One polynomial is 2048 bytes.
import "sha3.flex";

// Exact floor(x/q) for 0 <= x < 2^25 without a data-dependent division.
// 20642679*q = 2^36 + 1655. The excess in the quotient is strictly less
// than 1/q even at the upper bound. This covers two products plus a carry.
fn cr_mlkem_quotient(x) {return (x*20642679)>>36;}
fn cr_mlkem_reduce(x) {return x-3329*cr_mlkem_quotient(x);}
fn cr_mlkem_positive(x) {return x+((x>>63)&3329);}
fn cr_mlkem_add(x,y) {return cr_mlkem_positive(x+y-3329);}
fn cr_mlkem_sub(x,y) {return cr_mlkem_positive(x-y);}

// Compress_d rounds ties up and wraps at 2^d. Decompress_d maps a
// one-bit message coefficient of 1 to 1665. d is public (1, 4 or 10).
fn cr_mlkem_compress(x,d) {
    return cr_mlkem_quotient((x<<d)+1664)&((1<<d)-1);
}
fn cr_mlkem_decompress(x,d) {return (3329*x+(1<<(d-1)))>>d;}

// ByteEncode/ByteDecode for packed ciphertexts and messages. Each
// polynomial occupies exactly 32*d bytes, low bit of each coefficient first.
fn cr_mlkem_encode(out,p,d) {
    let bits=0;let word=0;let i=0;
    while i<256 {
        word=word|(cr_mlkem_compress(load64(p+8*i),d)<<bits);
        bits=bits+d;
        while bits>=8 {
            store8(out,word);
            out=out+1;word=word>>8;bits=bits-8;
        }
        i=i+1;
    }
    return 0;
}
fn cr_mlkem_decode(p,input,d) {
    let bits=0;let word=0;let i=0;
    let mask=(1<<d)-1;
    while i<256 {
        while bits<d {
            word=word|(load8(input)<<bits);
            input=input+1;bits=bits+8;
        }
        store64(p+8*i,cr_mlkem_decompress(word&mask,d));
        word=word>>d;bits=bits-d;
        i=i+1;
    }
    return 0;
}

// Two 12-bit key coefficients per three bytes. Reject noncanonical
// encodings before decoding so no input aliases a smaller coefficient.
fn cr_mlkem_load_pair(p) {return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16);}
fn cr_mlkem_store_pair(p,a,b) {
    store8(p,a);store8(p+1,(a>>8)|(b<<4));store8(p+2,b>>4);
    return 0;
}
fn cr_mlkem_pair_invalid(pair) {
    return ((3328-(pair&4095))|(3328-(pair>>12)))>>63;
}
fn cr_mlkem_canonical(vec) {
    let invalid=0;let i=0;
    while i<1152 {
        invalid=invalid|cr_mlkem_pair_invalid(cr_mlkem_load_pair(vec+i));
        i=i+3;
    }
    return invalid==0;
}
fn cr_mlkem_pack12(out,p) {
    let i=0;
    while i<128 {
        cr_mlkem_store_pair(out+3*i,load64(p+16*i),load64(p+16*i+8));
        i=i+1;
    }
    return 0;
}
fn cr_mlkem_unpack12(p,input) {
    let i=0;
    while i<128 {
        let pair=cr_mlkem_load_pair(input+3*i);
        store64(p+16*i,pair&4095);store64(p+16*i+8,pair>>12);
        i=i+1;
    }
    return 0;
}

// Generate the two public tables zeta^BitRev7(i) and
// zeta^(2*BitRev7(i)+1) in ordinary residues, with zeta=17.
fn cr_mlkem_reverse(i) {
    return ((i&1)<<6)|((i&2)<<4)|((i&4)<<2)|(i&8)|((i&16)>>2)|((i&32)>>4)|((i&64)>>6);
}
fn cr_mlkem_roots(roots) {
    let omega=1;let i=0;
    while i<128 {
        let at=8*cr_mlkem_reverse(i);
        store64(roots+at,omega);
        store64(roots+1024+at,cr_mlkem_reduce(17*cr_mlkem_reduce(omega*omega)));
        omega=cr_mlkem_reduce(omega*17);
        i=i+1;
    }
    return 0;
}

fn cr_mlkem_ntt(p,roots) {
    let k=1;let span=128;
    while span>=2 {
        let start=0;
        while start<256 {
            let z=load64(roots+8*k);
            k=k+1;
            let j=start;
            while j<start+span {
                let a=load64(p+8*j);
                let t=cr_mlkem_reduce(z*load64(p+8*(j+span)));
                store64(p+8*j,cr_mlkem_add(a,t));
                store64(p+8*(j+span),cr_mlkem_sub(a,t));
                j=j+1;
            }
            start=start+2*span;
        }
        span=span>>1;
    }
    return 0;
}
fn cr_mlkem_inverse(p,roots) {
    let k=127;let span=2;
    while span<=128 {
        let start=0;
        while start<256 {
            let z=load64(roots+8*k);
            k=k-1;
            let j=start;
            while j<start+span {
                let a=load64(p+8*j);let b=load64(p+8*(j+span));
                store64(p+8*j,cr_mlkem_add(a,b));
                store64(p+8*(j+span),cr_mlkem_reduce(z*cr_mlkem_sub(b,a)));
                j=j+1;
            }
            start=start+2*span;
        }
        span=span<<1;
    }
    // 3303 is 128^(-1) mod q.
    let i=0;
    while i<256 {
        store64(p+8*i,cr_mlkem_reduce(3303*load64(p+8*i)));
        i=i+1;
    }
    return 0;
}

// acc += a*b in the NTT domain, reducing each pair modulo X^2-gamma.
fn cr_mlkem_mac(acc,a,b,roots) {
    let i=0;
    while i<128 {
        let j=16*i;let gamma=load64(roots+1024+8*i);
        let a0=load64(a+j);let a1=load64(a+j+8);
        let b0=load64(b+j);let b1=load64(b+j+8);
        let low=a0*b0+gamma*cr_mlkem_reduce(a1*b1);
        let high=a0*b1+a1*b0;
        store64(acc+j,cr_mlkem_reduce(load64(acc+j)+low));
        store64(acc+j+8,cr_mlkem_reduce(load64(acc+j+8)+high));
        i=i+1;
    }
    return 0;
}
fn cr_mlkem_add_poly(acc,p) {
    let i=0;
    while i<256 {
        store64(acc+8*i,cr_mlkem_add(load64(acc+8*i),load64(p+8*i)));
        i=i+1;
    }
    return 0;
}

// SampleNTT streams whole SHAKE128 rate blocks. The two indices and
// rejection decisions depend only on public data. A block ends on a
// three-byte group boundary, so no partial pair crosses a squeeze.
fn cr_mlkem_sample(ctx,p,rho,x,y) {
    let buf=ctx+224;let suffix=buf+168;
    store8(suffix,x);store8(suffix+1,y);
    if !crypto_shake128_init(ctx) || !crypto_shake128_update(ctx,rho,32)
        || !crypto_shake128_update(ctx,suffix,2) {return 0;}
    let n=0;
    while n<256 {
        if !crypto_shake128_squeeze(ctx,buf,168) {return 0;}
        let i=0;
        while i<168 && n<256 {
            let pair=cr_mlkem_load_pair(buf+i);
            let a=pair&4095;let b=pair>>12;
            if a<3329 {store64(p+8*n,a);n=n+1;}
            if b<3329 && n<256 {store64(p+8*n,b);n=n+1;}
            i=i+3;
        }
    }
    return 1;
}

// Both noise parameters equal 2. Each four-bit group gives the
// difference between the Hamming weights of its low and high halves.
fn cr_mlkem_cbd2(x) {
    return cr_mlkem_positive((x&1)+((x>>1)&1)-((x>>2)&1)-((x>>3)&1));
}
fn cr_mlkem_noise(ctx,p,seed,nonce) {
    let buf=ctx+224;let suffix=buf+168;
    store8(suffix,nonce);
    if !crypto_shake256_init(ctx) || !crypto_shake256_update(ctx,seed,32)
        || !crypto_shake256_update(ctx,suffix,1) || !crypto_shake256_final(ctx,buf,128) {return 0;}
    let i=0;
    while i<128 {
        let x=load8(buf+i);
        store64(p+16*i,cr_mlkem_cbd2(x));
        store64(p+16*i+8,cr_mlkem_cbd2(x>>4));
        i=i+1;
    }
    return 1;
}
