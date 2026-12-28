// Public P-521 arithmetic. An integer uses seventeen little-endian 32-bit
// digits in 136 bytes. A projective point (X:Y:Z) stores (X/Z,Y/Z) in 408.
// Share the low twelve digits and the width-independent digit operations
// with P-384. All moduli, Montgomery constants and point offsets are local.
import "p384-math.flex";

fn cp521_set(d,w0,w1,w2,w3,w4,w5,w6,w7,hi) {
    cp384_set(d,w0,w1,w2,w3,w4,w5);
    cp384_pair(d+96,w6);
    cp384_pair(d+112,w7);
    store64(d+128,hi);
}
// A digest is exactly 64 bytes. Coordinates and signature integers have
// two more bytes. Preserve all 16 high bits until the range check.
fn cp521_load(d,src,hi) {
    cp384_unpack(d,src+16);
    cp384_pair(d+96,cr_load64be(src+8));
    cp384_pair(d+112,cr_load64be(src));
    store64(d+128,hi);
}
fn cp521_digest(d,src) {cp521_load(d,src,0);}
fn cp521_unpack(d,src) {
    cp521_load(d,src+2,(load8(src)<<8)|load8(src+1));
}

// SP 800-186, secp521r1. Return the Montgomery factor -1/m mod 2^32.
fn cp521_modulus(m,order) {
    if order {
        cp521_set(m,0xbb6fb71e91386409,0x3bb5c9b8899c47ae,0x7fcc0148f709a5d0,0x51868783bf2f966b,
            0xfffffffffffffffa,0xffffffffffffffff,0xffffffffffffffff,0xffffffffffffffff,0x1ff);
        return 0x79a995c7;
    }
    cp521_set(m,-1,-1,-1,-1,-1,-1,-1,-1,0x1ff);
    return 1;
}
// With R=2^544, each 1088-byte context holds m, R^2 mod m, R mod m,
// 1, two scratch integers, m-2 and the factor. Neither m-2 borrows.
fn cp521_mod_init(m,order) {
    let factor=cp521_modulus(m,order);
    cp521_set(m+408,1,0,0,0,0,0,0,0,0);
    cr_copy(m+816,m,136);
    store64(m+816,load64(m)-2);
    store64(m+952,factor);
}
// Field p, order n, then curve coefficient b and G in Montgomery form.
fn cp521_init(p) {
    cp521_mod_init(p,0);
    cp521_set(p+136,1<<46,0,0,0,0,0,0,0,0);
    cp521_set(p+272,1<<23,0,0,0,0,0,0,0,0);
    let n=p+1088;
    cp521_mod_init(n,1);
    cp521_set(n+136,0x1163115a61c64ca7,0x18354a564374a642,0x5d4dd6d30791d9dc,0x4fb35b72d3402705,
        0xcff3d142b7756e3a,0x5bcc6d61a8e567bc,0x2d8e03d1492d0d45,0x5b5a3afe8c44383d,0x19a);
    cp521_set(n+272,0x70b763cdfb800000,0x23bb31dc28a24824,0x5b847b2d17e2251b,0x3e206834ca4019ff,
        0x2d73cbc,0,0,0,0);
    cp521_set(p+2176,0xea35a81f8014654f,0xc41e961a78f7a28f,0x5e9dd8df839ab9ef,0xa8f63f49bd8b2960,
        0xc8c77884f0ab0c9c,0x2dccd98af9dc5a44,0xd05b42a077516d39,0xb0c70e4d0fc94d10,0x15c);
    cp521_set(p+2312,0x18e172deb331a163,0xe0c2b5214dfcbf3f,0x93d17fd46f19a459,0x3bf7f3ac947f0ee0,
        0xb035a69edd50a5af,0x9c829fda90fc1457,0xb311cada214e3240,0x5b820274e6cf1f65,0x103);
    cp521_set(p+2448,0x3b4fe8b328460e4a,0x4351396120445f4a,0x809fd683b09a9e38,0x4caf7a132062a85c,
        0x8b939f33164bf739,0x24abcda2340bd7de,0xda163e8deccc7aa2,0x3c4d1de0022e452f,0xb5);
    cr_copy(p+2584,p+272,136);
}

fn cp521_nonzero(a) {
    let v=load64(a+96)|load64(a+104)|load64(a+112)|load64(a+120)|load64(a+128);
    return v!=0 || cp384_nonzero(a);
}
fn cp521_equal(a,b) {
    let diff=cr_diff32(0,a+96,b+96);
    return cr_diff(diff,load64(a+128),load64(b+128))==0 && cp384_equal(a,b);
}
fn cp521_sub_words(d,a,b) {
    let borrow=cp384_sub_words(d,a,b);
    let i=96;
    while i<136 {
        let w=cp384_sub_digit(load64(a+i),load64(b+i),borrow);
        store64(d+i,w&0xffffffff);
        borrow=w>>32;
        i=i+8;
    }
    return borrow;
}
fn cp521_add_words(d,a,b) {
    let carry=cp384_add_words(d,a,b);
    let i=96;
    while i<136 {
        let w=cp384_add_digit(load64(a+i),load64(b+i),carry);
        store64(d+i,w&0xffffffff);
        carry=w>>32;
        i=i+8;
    }
    return carry;
}
fn cp521_less(a,m) {return cp521_sub_words(m+680,a,m)&1;}
fn cp521_scalar_ok(a,n) {return cp521_nonzero(a) && cp521_less(a,n);}

// For either modulus, 0 <= a < 2m fits in 522 bits. A single conditional
// subtraction suffices. The destination may coincide with either operand.
fn cp521_reduce(d,a,m) {
    let diff=m+680;
    if cp521_sub_words(diff,a,m) {
        if d==a {return 0;}
        diff=a;
    }
    let i=0;
    while i<136 {store64(d+i,load64(diff+i));i=i+8;}
    return 0;
}
fn cp521_add(d,a,b,m) {
    cp521_add_words(d,a,b);
    cp521_reduce(d,d,m);
}
fn cp521_sub(d,a,b,m) {
    if cp521_sub_words(d,a,b) {cp521_add_words(d,d,m);}
}

// Coarsely integrated operand scanning, d = a*b/R mod m. Each round
// adds a*b_i and q*m, then drops the cancelled low digit. For reduced
// operands the accumulator stays below a+m < 2^522, so the two final
// carries fit together in the seventeenth digit without a further word.
fn cp521_mul(d,a,b,m) {
    let t=m+544;
    cp521_set(t,0,0,0,0,0,0,0,0,0);
    let i=0;
    while i<136 {
        let digit=load64(b+i);
        let carry=0;
        let j=0;
        while j<136 {
            carry=cp384_acc(t+j,digit*load64(a+j),load64(t+j),carry);
            j=j+8;
        }
        let first=carry;
        let q=cp384_factor(load64(t),load64(m+952));
        carry=cp384_high(q*load64(m)+load64(t));
        j=8;
        while j<136 {
            carry=cp384_acc(t+j-8,q*load64(m+j),load64(t+j),carry);
            j=j+8;
        }
        store64(t+128,first+carry);
        i=i+8;
    }
    cp521_reduce(d,t,m);
}
// Fermat inversion in Montgomery representation. Require d distinct from a.
fn cp521_inv(d,a,m) {
    cr_copy(d,m+272,136);
    let bit=521;
    while bit>0 {
        bit=bit-1;
        cp521_mul(d,d,d,m);
        if cp384_window(m+816,bit,1) {cp521_mul(d,d,a,m);}
    }
}

// Check canonical coordinates before conversion and y^2=x^3-3x+b after.
// Raw x||y cannot encode infinity. The curve has cofactor one.
fn cp521_decode(q,pub,t,p) {
    cp521_unpack(q,pub);
    cp521_unpack(q+136,pub+66);
    if !cp521_less(q,p) || !cp521_less(q+136,p) {return 0;}
    cp521_mul(q,q,p+136,p);
    cp521_mul(q+136,q+136,p+136,p);
    cr_copy(q+272,p+272,136);
    cp521_mul(t,q,q,p);
    cp521_mul(t,t,q,p);
    cp521_add(t+136,q,q,p);
    cp521_add(t+136,t+136,q,p);
    cp521_sub(t,t,t+136,p);
    cp521_add(t,t,p+2176,p);
    cp521_mul(t+136,q+136,q+136,p);
    return cp521_equal(t,t+136);
}
fn cp521_infinity(d,p) {
    cp521_set(d,0,0,0,0,0,0,0,0,0);
    cr_copy(d+136,p+272,136);
    cp521_set(d+272,0,0,0,0,0,0,0,0,0);
}
fn cp521_triple(d,a,t,p) {
    cp521_add(t,a,a,p);
    cp521_add(d,t,a,p);
}
// x1*y2+y1*x2. Equal input addresses select doubling.
fn cp521_cross(d,x1,y1,x2,y2,t,p) {
    cp521_mul(d,x1,y2,p);
    if x1==x2 {cp521_add(d,d,d,p);}
    else {
        cp521_mul(t,y1,x2,p);
        cp521_add(d,d,t,p);
    }
}
// Renes, Costello and Batina, ePrint 2015/1060, Algorithm 4 for a=-3.
// Complete projective addition includes equal inputs, inverses and infinity.
// Compute all input products before overwriting either point.
fn cp521_point_add(d,l,r,p) {
    let b=p+2176;
    let xx=p+2720;let yy=p+2856;let zz=p+2992;
    let xy=p+3128;let xz=p+3264;let yz=p+3400;
    let plus=p+3536;let minus=p+3672;let h=p+3808;let t=p+3944;
    cp521_mul(xx,l,r,p);
    cp521_mul(yy,l+136,r+136,p);
    cp521_mul(zz,l+272,r+272,p);
    cp521_cross(xy,l,l+136,r,r+136,t,p);
    cp521_cross(xz,l,l+272,r,r+272,t,p);
    cp521_cross(yz,l+136,l+272,r+136,r+272,t,p);
    // plus,minus = yy +/- 3(xz-b*zz)
    cp521_mul(h,b,zz,p);
    cp521_sub(h,xz,h,p);
    cp521_triple(h,h,t,p);
    cp521_add(plus,yy,h,p);
    cp521_sub(minus,yy,h,p);
    // h = 3(b*xz-3zz-xx), then replace xx by 3(xx-zz).
    cp521_triple(zz,zz,t,p);
    cp521_mul(h,b,xz,p);
    cp521_sub(h,h,zz,p);
    cp521_sub(h,h,xx,p);
    cp521_triple(h,h,t,p);
    cp521_triple(xx,xx,t,p);
    cp521_sub(xx,xx,zz,p);
    cp521_mul(d,plus,xy,p);
    cp521_mul(t,yz,h,p);
    cp521_sub(d,d,t,p);
    cp521_mul(d+136,plus,minus,p);
    cp521_mul(t,xx,h,p);
    cp521_add(d+136,d+136,t,p);
    cp521_mul(d+272,minus,yz,p);
    cp521_mul(t,xy,xx,p);
    cp521_add(d+272,d+272,t,p);
}
// Two public two-bit windows select i*G+j*peer at slot i+4*j.
// Table indexing and branches depend on public verification data.
fn cp521_slot(table,i,j) {return table+408*(i+4*j);}
fn cp521_joint(d,u1,u2,peer,p) {
    let g=p+2312;
    let table=p+4080;
    cp521_infinity(table,p);
    cr_copy(table+408,g,408);
    let i=2;
    while i<16 {
        let slot=table+i*408;
        if i>=4 {cp521_point_add(slot,slot-4*408,peer,p);}
        else {cp521_point_add(slot,slot-408,g,p);}
        i=i+1;
    }
    cp521_infinity(d,p);
    // Pad the top two-bit window with one leading zero.
    let bit=522;
    while bit>0 {
        bit=bit-2;
        let slot=cp521_slot(table,cp384_window(u1,bit,2),cp384_window(u2,bit,2));
        cp521_point_add(d,d,d,p);
        cp521_point_add(d,d,d,p);
        cp521_point_add(d,d,slot,p);
    }
}
