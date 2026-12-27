// Proofs of individual implementation steps, not an end-to-end proof of
// either protocol. All roots call executable helpers with arbitrary inputs.
import "../curve25519.flex";

// The mask used by both ladders gives the exact XOR difference on a swap,
// and zero when both words must stay in place. Check both resulting words.
requires bit==0 || bit==1;
reads nothing;
modifies nothing;
fn c25519_prove_swap(a,b,bit) {
    let delta=c25519_swap_delta(a,b,bit);
    assert bit!=0 || delta==0;
    assert bit!=1 || delta==(a^b);
    let x=a^delta;let y=b^delta;
    if bit==0 {
        assert x==a;
        assert y==b;
    } else {
        assert x==b;
        assert y==a;
    }
    return 0;
}

// Pruning must leave the middle 30 bytes untouched and set exactly the
// specified scalar bits. Also check the bit order the ladders will read.
requires writable_bytes(k,32);
reads bytes(k,32);
modifies bytes(k,1),bytes(k+31,1);
ensures load64(k)==(old(load64(k))&0xfffffffffffffff8);
ensures load64(k+24)==((old(load64(k+24))&0x3fffffffffffffff)|0x4000000000000000);
fn c25519_prove_clamp(k) {
    c25519_clamp(k);
    let b255=c25519_bit(k,255);let b254=c25519_bit(k,254);
    let b0=c25519_bit(k,0);let b1=c25519_bit(k,1);let b2=c25519_bit(k,2);
    assert b255==0 && b254==1;
    assert b0==0 && b1==0 && b2==0;
    return 0;
}

// Every bit position in a ladder scalar or a wide reduction input is
// addressable. Extraction gives exactly its little-endian bit value.
requires n==32 || n==64;
requires i>=0 && i<8*n;
requires readable_bytes(k,n);
reads bytes(k,n);
modifies nothing;
ensures result==0 || result==1;
ensures result==((load8(k+(i>>3))&(1<<(i&7)))!=0);
fn c25519_prove_index(k,i,n) {return c25519_bit(k,i);}

// The all-zero shared secret check inspects all 256 bits.
requires readable_bytes(p,32);
reads bytes(p,32);
modifies nothing;
ensures !result==(load64(p)==0 && load64(p+8)==0 && load64(p+16)==0 && load64(p+24)==0);
fn c25519_prove_nonzero(p) {return c25519_nonzero(p);}

// Recompose the decoded limbs. Every bit of the little-endian input is
// preserved except bit 255, even across a word/limb boundary.
requires writable_bytes(p,80);
reads bytes(p,80);
modifies bytes(p,80);
fn c25519_prove_unpack(p,a,b,c,d) {
    c25519_words(p,a,b,c,d);
    let x0=load64(p);let x1=load64(p+8);let x2=load64(p+16);let x3=load64(p+24);let x4=load64(p+32);
    let x5=load64(p+40);let x6=load64(p+48);let x7=load64(p+56);let x8=load64(p+64);let x9=load64(p+72);
    assert ((x0|x2|x4|x6|x8)>>26)==0;
    assert ((x1|x3|x5|x7|x9)>>25)==0;
    assert (x0|(x1<<26)|(x2<<51))==a;
    assert ((x2>>13)|(x3<<13)|(x4<<38))==b;
    assert (x5|(x6<<25)|(x7<<51))==c;
    assert ((x7>>13)|(x8<<12)|(x9<<38))==(d&0x7fffffffffffffff);
    return 0;
}

// The top carry folds back with coefficient 19, with enough slack that
// the deferred carry to limb 1 cannot reach magnitude 4096.
requires h9>-(1<<58) && h9<(1<<58);
reads nothing;
modifies nothing;
ensures (result&0x3ffffff)+((result>>26)<<26)==(h0&0x3ffffff)+19*(h9>>25);
ensures (result>>26)>-4096 && (result>>26)<4096;
fn c25519_prove_fold(h0,h9) {return c25519_fold(h0,h9);}

// Each base-2^32 subtraction step in scalar reduction yields exactly the
// next signed borrow.
requires x>=0 && x<=0xffffffff && y>=0 && y<=0xffffffff;
requires borrow==0 || borrow==-1;
reads nothing;
modifies nothing;
ensures (result>>32)==-(x<y-borrow);
ensures (result&0xffffffff)+((result>>32)<<32)==x-(y-borrow);
fn c25519_prove_subtract(x,y,borrow) {return c25519_sc_diff(x,y,borrow);}

// Every multiply-add digit and its carry are representable in base 256.
reads nothing;
modifies nothing;
ensures (result>>8)>=0 && (result>>8)<=255;
ensures (result&255)+((result>>8)<<8)==(x&255)*(y&255)+(v&255)+(carry&255);
fn c25519_prove_muladd(x,y,v,carry) {
    return c25519_sc_acc(x&255,y&255,v&255,carry&255);
}

// For either x sign, the only forbidden y encodings end in 30 bytes of
// 0xff and a high byte of 0x7f (sign excluded), with first byte >= 237.
requires readable_bytes(enc,32);
reads bytes(enc,32);
modifies nothing;
fn c25519_prove_y(enc) {
    let valid=c25519_ed_y_canonical(enc);
    let top=(load64(enc+24)&0x7fffffffffffffff)==0x7fffffffffffffff;
    let tail=(load64(enc)>>8)==-1 && load64(enc+8)==-1 && load64(enc+16)==-1;
    assert valid==(!top || !tail || load8(enc)<237);
    return 0;
}

// For every 256-bit S, compare the runtime check to a high-word-first
// strict comparison with 2^252+27742317777372353535851937790883648493.
requires readable_bytes(s,32);
reads bytes(s,32);
modifies nothing;
fn c25519_prove_s(s) {
    let valid=c25519_sc_canonical(s);
    let w3=load64(s+24);let w2=load64(s+16);let w1=load64(s+8);let w0=load64(s);
    let cmp1=w1>=0 && w1<0x14def9dea2f79cd6;
    let cmp0=w0>=0 && w0<0x5812631a5cf5d3ed;
    let low=cmp1 || (w1==0x14def9dea2f79cd6 && cmp0);
    assert valid==(w3>=0 && (w3<0x1000000000000000 || (w3==0x1000000000000000 && w2==0 && low)));
    return 0;
}

// The order used for subgroup checks and reduction has the same wire
// representation as the exclusive upper bound used in verification.
requires writable_bytes(p,32);
reads bytes(p,32);
modifies bytes(p,32);
ensures load64(p)==0x5812631a5cf5d3ed;
ensures load64(p+8)==0x14def9dea2f79cd6;
ensures load64(p+16)==0;
ensures load64(p+24)==0x1000000000000000;
fn c25519_prove_order(p) {
    c25519_order(p);
    let valid=c25519_sc_canonical(p);
    assert !valid;
    return 0;
}
