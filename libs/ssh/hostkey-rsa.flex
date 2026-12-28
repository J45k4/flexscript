// RFC 8332 public verification. Reuse the FIDO verifier's base-2^32
// arithmetic and generalize the word count, exponent and DigestInfo.
// The verifier operates on public inputs. The underlying multiplication
// is also shared by the separate SSH user-identity implementation.
import "../fido/rs256.flex";
import "../crypto/sha2.flex";

// The caller removes the required SSH sign guard. Support 2048..8192
// significant bits, including moduli not divisible into whole limbs.
fn shk_rsa_profile(m,mn,e) {
    return mn>=256 && mn<=1024 && load8(m)>0 && (mn>256 || load8(m)>=128)
        && (load8(m+mn-1)&1) && e>=3 && e<=0xffffffff && (e&1);
}
fn shk_rsa_width(mn) {return ((mn+3)&(~3))*2;}

// width is the number of bytes occupied by 64-bit slots, each holding
// one unsigned 32-bit digit. tmp provides the leading zero padding.
fn shk_rsa_unpack(d,width,p,n,tmp) {
    cr_fill(tmp,0,width/2-n);
    cr_copy(tmp+width/2-n,p,n);
    let i=0;
    while i<width {
        store64(d+i,cr_load32be(tmp+(width-i)/2-4));
        i=i+8;
    }
}
fn shk_rsa_sub(d,x,y,width) {
    let borrow=0;let i=0;
    while i<width {
        let word=frs256_diff(load64(x+i),load64(y+i),borrow);
        store64(d+i,word&0xffffffff);
        borrow=word>>32;
        i=i+8;
    }
    return borrow;
}
// Select the unreduced digits only if the high bit did not repay the
// borrow. Use the same memory accesses and iteration count either way.
fn shk_rsa_mask(top,borrow) {return (top+borrow)>>63;}
fn shk_rsa_select(reduced,raw,mask) {return (reduced&(~mask))|(raw&mask);}
fn shk_rsa_reduce(x,t,n,top,width) {
    let borrow=shk_rsa_sub(x,t,n,width);
    let mask=shk_rsa_mask(top,borrow);
    let i=0;
    while i<width {
        store64(x+i,shk_rsa_select(load64(x+i),load64(t+i),mask));
        i=i+8;
    }
}
fn shk_rsa_double(x,n,t,width) {
    let carry=0;let i=0;
    while i<width {
        let digit=load64(x+i);
        carry=frs256_acc(t+i,digit,digit,carry);
        i=i+8;
    }
    shk_rsa_reduce(x,t,n,carry,width);
}

// Montgomery product x <- x*y/R mod n, R = 2^(4*width).
// The temporary accumulator is disjoint from both inputs, which may
// coincide for squaring. Each round drops one cancelled low digit.
fn shk_rsa_mul(x,y,n,t,factor,width) {
    crypto_wipe(t,width);
    let top=0;let i=0;
    while i<width {
        let digit=load64(y+i);
        let carry=0;let j=0;
        while j<width {
            carry=frs256_acc(t+j,digit*load64(x+j),load64(t+j),carry);
            j=j+8;
        }
        let first=carry;
        let q=(load64(t)*factor)&0xffffffff;
        carry=frs256_high(q*load64(n)+load64(t));
        j=8;
        while j<width {
            carry=frs256_acc(t+j-8,q*load64(n+j),load64(t+j),carry);
            j=j+8;
        }
        top=frs256_acc(t+width-8,top,first,carry);
        i=i+8;
    }
    shk_rsa_reduce(x,t,n,top,width);
}

// The most significant digit of n need not have its top bit set.
// Begin at R/2^32 < n and double 32 times to obtain Montgomery one.
// Then raise two to 4*width in Montgomery form to obtain R^2 mod n.
fn shk_rsa_r2(x,n,t,factor,width) {
    crypto_wipe(x,width);
    store64(x+width-8,1);
    let i=0;
    while i<32 {shk_rsa_double(x,n,t,width);i=i+1;}
    let bit=8192;
    while bit {
        shk_rsa_mul(x,x,n,t,factor,width);
        if (width*4)&bit {shk_rsa_double(x,n,t,width);}
        bit=bit>>1;
    }
}

// Five width-byte arrays. RFC 8332 permits a verifier to accept omitted
// leading zero bytes in the unsigned signature. Reject s >= n before
// exponentiation. The low bit of e is always set, so its final multiply
// by ordinary s also converts the result out of Montgomery form.
fn shk_rsa_recover(w,m,mn,e,sig,sn) {
    if !shk_rsa_profile(m,mn,e) || sn<1 || sn>mn {return 0;}
    let width=shk_rsa_width(mn);
    let n=w;let s=n+width;let x=s+width;let t=x+width;let base=t+width;
    shk_rsa_unpack(n,width,m,mn,t);
    shk_rsa_unpack(s,width,sig,sn,t);
    if !shk_rsa_sub(x,s,n,width) {return 0;}
    let factor=frs256_factor(load64(n));
    shk_rsa_r2(x,n,t,factor,width);
    shk_rsa_mul(x,s,n,t,factor,width);
    cr_copy(base,x,width);
    let bit=1;
    while bit<=e/2 {bit=bit*2;}
    while bit>1 {
        bit=bit>>1;
        shk_rsa_mul(x,x,n,t,factor,width);
        if bit>1 && (bit&e) {shk_rsa_mul(x,base,n,t,factor,width);}
    }
    shk_rsa_mul(x,s,n,t,factor,width);
    let i=0;
    while i<width {
        cr_store32be(t+(width-i)/2-4,load64(x+i));
        i=i+8;
    }
    return t+width/2-mn;
}

// RFC 8017 section 9.2. Check the separator, exact DER DigestInfo
// (including explicit NULL parameters) and every digest byte.
fn shk_rsa_tail(p,digest,id) {
    if id==3 {
        return cr_load64be(p)==0x003051300d060960 && cr_load64be(p+8)==0x8648016503040203
            && cr_load32be(p+16)==0x05000440 && crypto_equal(p+20,digest,64);
    }
    return id==4 && cr_load64be(p)==0x003031300d060960 && cr_load64be(p+8)==0x8648016503040201
        && cr_load32be(p+16)==0x05000420 && crypto_equal(p+20,digest,32);
}
fn shk_rsa_encoded(em,mn,digest,id) {
    if mn<256 || mn>1024 || load8(em)!=0 || load8(em+1)!=1 {return 0;}
    let end=mn-52;
    if id==3 {end=mn-84;}
    let i=2;
    while i<end {if load8(em+i)!=255 {return 0;}i=i+1;}
    return shk_rsa_tail(em+end,digest,id);
}
fn shk_rsa_verify(m,mn,e,id,sig,sn,msg,n) {
    if (id!=3 && id!=4) || mn<256 || mn>1024 || sn<1 || sn>mn {return 0;}
    let size=5*shk_rsa_width(mn)+64;
    let w=cr_alloc(size);if !w {return 0;}
    let em=shk_rsa_recover(w,m,mn,e,sig,sn);
    let ok=0;
    if em {
        let digest=w+size-64;
        if id==3 {ok=crypto_sha512(msg,n,digest);}
        else {ok=crypto_sha256(msg,n,digest);}
        ok=ok && shk_rsa_encoded(em,mn,digest,id);
    }
    cr_free(w,size);
    return ok;
}
