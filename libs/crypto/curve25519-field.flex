// GF(2^255 - 19), shared by RFC 7748 and RFC 8032. As in ref10, a field
// element occupies ten words (80 bytes), weighted by 2^ceil(25.5*i).
// The even limbs have 26 bits, the odd limbs 25. After multiplication
// limb 1 may additionally have a small signed carry (absolute value
// below 4096). Elementary operations permit exact input/output aliasing.
// All scratch is supplied by the caller and disjoint from the operands.
import "common.flex";

fn c25519_small(out,x) {
    cr_fill(out,0,80);
    store64(out,x);
    return out;
}

// Ignore bit 255, the sign bit for Ed25519 and masked per RFC 7748.
fn c25519_words(out,a,b,c,d) {
    store64(out,a&0x3ffffff);
    store64(out+8,(a>>26)&0x1ffffff);
    store64(out+16,((a>>51)&8191)|((b&8191)<<13));
    store64(out+24,(b>>13)&0x1ffffff);
    store64(out+32,(b>>38)&0x3ffffff);
    store64(out+40,c&0x1ffffff);
    store64(out+48,(c>>25)&0x3ffffff);
    store64(out+56,((c>>51)&8191)|((d&4095)<<13));
    store64(out+64,(d>>12)&0x3ffffff);
    store64(out+72,(d>>38)&0x1ffffff);
    return out;
}

fn c25519_unpack(out,p) {
    return c25519_words(out,load64(p),load64(p+8),load64(p+16),load64(p+24));
}

fn c25519_nonzero(p) {
    return (load64(p)|load64(p+8)|load64(p+16)|load64(p+24))!=0;
}

// Canonical little-endian representative of an unpacked element or product.
// The approximate correction is zero near 0 and 19 near 2^255. Propagating
// it through the limbs yields floor(h/p), including a possible borrow from
// limb 1. Adding 19*q and discarding the top carry subtracts exactly q*p.
fn c25519_pack(out,h) {
    let q=(19*load64(h+72)+(1<<24))>>25;
    let i=0;
    while i<10 {
        q=(load64(h+8*i)+q)>>(26-(i&1));
        i=i+1;
    }
    let h0=load64(h)+19*q;
    let h1=load64(h+8)+(h0>>26);
    let h2=load64(h+16)+(h1>>25);
    let h3=load64(h+24)+(h2>>26);
    let h4=load64(h+32)+(h3>>25);
    let h5=load64(h+40)+(h4>>26);
    let h6=load64(h+48)+(h5>>25);
    let h7=load64(h+56)+(h6>>26);
    let h8=load64(h+64)+(h7>>25);
    let h9=load64(h+72)+(h8>>26);
    store64(out,(h0&0x3ffffff)|((h1&0x1ffffff)<<26)|(h2<<51));
    store64(out+8,((h2>>13)&8191)|((h3&0x1ffffff)<<13)|(h4<<38));
    store64(out+16,(h5&0x1ffffff)|((h6&0x3ffffff)<<25)|(h7<<51));
    store64(out+24,((h7>>13)&4095)|((h8&0x3ffffff)<<12)|((h9&0x1ffffff)<<38));
    return out;
}

// One sum or difference of two reduced elements may feed a product.
fn c25519_add(out,x,y) {
    let i=0;
    while i<80 {
        store64(out+i,load64(x+i)+load64(y+i));
        i=i+8;
    }
    return out;
}

fn c25519_sub(out,x,y) {
    let i=0;
    while i<80 {
        store64(out+i,load64(x+i)-load64(y+i));
        i=i+8;
    }
    return out;
}

fn c25519_fold(h0,h9) {return (h0&0x3ffffff)+19*(h9>>25);}

// Schoolbook product. Two odd indices give one extra bit of weight, and
// indices >= 10 wrap by 2^255 = 19 mod p. All input magnitudes are < 2^27.
// Even the loose bound 10*38*2^54 plus a carry fits a signed 64-bit word.
// The top coefficient has no doubled or wrapped terms and is < 2^58 in
// magnitude after carrying. The final fold thus contributes < 4096 to h1.
fn c25519_mul(out,x,y) {
    let x0=load64(x);let x1=load64(x+8);let x2=load64(x+16);let x3=load64(x+24);let x4=load64(x+32);
    let x5=load64(x+40);let x6=load64(x+48);let x7=load64(x+56);let x8=load64(x+64);let x9=load64(x+72);
    let y0=load64(y);let y1=load64(y+8);let y2=load64(y+16);let y3=load64(y+24);let y4=load64(y+32);
    let y5=load64(y+40);let y6=load64(y+48);let y7=load64(y+56);let y8=load64(y+64);let y9=load64(y+72);
    let x1d=2*x1;let x3d=2*x3;let x5d=2*x5;let x7d=2*x7;let x9d=2*x9;
    let y1p=19*y1;let y2p=19*y2;let y3p=19*y3;let y4p=19*y4;let y5p=19*y5;
    let y6p=19*y6;let y7p=19*y7;let y8p=19*y8;let y9p=19*y9;

    let h0=x0*y0 + x1d*y9p + x2*y8p + x3d*y7p + x4*y6p + x5d*y5p + x6*y4p + x7d*y3p + x8*y2p + x9d*y1p;
    let h1=x0*y1 + x1*y0 + x2*y9p + x3*y8p + x4*y7p + x5*y6p + x6*y5p + x7*y4p + x8*y3p + x9*y2p;
    let h2=x0*y2 + x1d*y1 + x2*y0 + x3d*y9p + x4*y8p + x5d*y7p + x6*y6p + x7d*y5p + x8*y4p + x9d*y3p;
    let h3=x0*y3 + x1*y2 + x2*y1 + x3*y0 + x4*y9p + x5*y8p + x6*y7p + x7*y6p + x8*y5p + x9*y4p;
    let h4=x0*y4 + x1d*y3 + x2*y2 + x3d*y1 + x4*y0 + x5d*y9p + x6*y8p + x7d*y7p + x8*y6p + x9d*y5p;
    let h5=x0*y5 + x1*y4 + x2*y3 + x3*y2 + x4*y1 + x5*y0 + x6*y9p + x7*y8p + x8*y7p + x9*y6p;
    let h6=x0*y6 + x1d*y5 + x2*y4 + x3d*y3 + x4*y2 + x5d*y1 + x6*y0 + x7d*y9p + x8*y8p + x9d*y7p;
    let h7=x0*y7 + x1*y6 + x2*y5 + x3*y4 + x4*y3 + x5*y2 + x6*y1 + x7*y0 + x8*y9p + x9*y8p;
    let h8=x0*y8 + x1d*y7 + x2*y6 + x3d*y5 + x4*y4 + x5d*y3 + x6*y2 + x7d*y1 + x8*y0 + x9d*y9p;
    let h9=x0*y9 + x1*y8 + x2*y7 + x3*y6 + x4*y5 + x5*y4 + x6*y3 + x7*y2 + x8*y1 + x9*y0;

    h1=h1+(h0>>26);h2=h2+(h1>>25);h3=h3+(h2>>26);h4=h4+(h3>>25);
    h5=h5+(h4>>26);h6=h6+(h5>>25);h7=h7+(h6>>26);h8=h8+(h7>>25);h9=h9+(h8>>26);
    h0=c25519_fold(h0,h9);
    store64(out,h0&0x3ffffff);
    store64(out+8,(h1&0x1ffffff)+(h0>>26));
    store64(out+16,h2&0x3ffffff);store64(out+24,h3&0x1ffffff);
    store64(out+32,h4&0x3ffffff);store64(out+40,h5&0x1ffffff);
    store64(out+48,h6&0x3ffffff);store64(out+56,h7&0x1ffffff);
    store64(out+64,h8&0x3ffffff);store64(out+72,h9&0x1ffffff);
    return out;
}

fn c25519_squares(out,x,n) {
    c25519_mul(out,x,x);
    let i=1;
    while i<n {c25519_mul(out,out,out);i=i+1;}
    return out;
}

// ref10 addition chain for z^(2^252 - 3). The output is distinct from z.
// Three temporary field elements (240 bytes).
fn c25519_pow22523(out,z,t) {
    let a=t;let b=t+80;let c=t+160;
    c25519_mul(a,z,z);
    c25519_squares(b,a,2);
    c25519_mul(b,b,z);
    c25519_mul(a,b,a);
    c25519_mul(a,a,a);
    c25519_mul(a,b,a);              // 2^5 - 1
    c25519_squares(b,a,5);
    c25519_mul(a,b,a);              // 2^10 - 1
    c25519_squares(b,a,10);
    c25519_mul(b,b,a);              // 2^20 - 1
    c25519_squares(c,b,20);
    c25519_mul(b,c,b);              // 2^40 - 1
    c25519_squares(b,b,10);
    c25519_mul(a,b,a);              // 2^50 - 1
    c25519_squares(b,a,50);
    c25519_mul(b,b,a);              // 2^100 - 1
    c25519_squares(c,b,100);
    c25519_mul(b,c,b);
    c25519_squares(b,b,50);
    c25519_mul(a,b,a);              // 2^250 - 1
    c25519_squares(out,a,2);
    return c25519_mul(out,out,z);
}

// z^(p-2), defined here as zero for z=0. Same alias and scratch rules.
fn c25519_inv(out,z,t) {
    c25519_pow22523(out,z,t);
    c25519_squares(out,out,3);
    c25519_mul(t,z,z);
    c25519_mul(t,t,z);
    return c25519_mul(out,out,t);
}

// Shared scalar pruning in RFC 7748 section 5 and RFC 8032 section 5.1.5.
fn c25519_clamp(k) {
    store8(k,load8(k)&248);
    store8(k+31,(load8(k+31)&63)|64);
    return k;
}

fn c25519_bit(k,i) {return (load8(k+(i>>3))>>(i&7))&1;}
fn c25519_swap_delta(a,b,bit) {return (a^b)&(-bit);}

// Conditional swap of disjoint equal-length arrays of words, bit in {0,1}.
fn c25519_swap(a,b,n,bit) {
    let i=0;
    while i<n {
        let x=load64(a+i);let y=load64(b+i);
        let delta=c25519_swap_delta(x,y,bit);
        store64(a+i,x^delta);
        store64(b+i,y^delta);
        i=i+8;
    }
    return 0;
}
