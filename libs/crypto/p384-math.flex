// Public P-384 arithmetic. Each integer holds twelve little-endian base-2^32
// digits in 96 bytes. A point is (X:Y:Z) for (X/Z,Y/Z) in 288 bytes.
import "common.flex";

fn cp384_unpack(d,src) {
    cp384_set(d,cr_load64be(src+40),cr_load64be(src+32),cr_load64be(src+24),
        cr_load64be(src+16),cr_load64be(src+8),cr_load64be(src));
}
fn cp384_high(w) {return (w>>32)&0xffffffff;}
fn cp384_pair(d,w) {
    store64(d,w&0xffffffff);
    store64(d+8,cp384_high(w));
}
fn cp384_set(d,w0,w1,w2,w3,w4,w5) {
    cp384_pair(d,w0);cp384_pair(d+16,w1);cp384_pair(d+32,w2);
    cp384_pair(d+48,w3);cp384_pair(d+64,w4);cp384_pair(d+80,w5);
}

// SP 800-186, secp384r1. Install m and return -1/m mod 2^32.
fn cp384_modulus(m,order) {
    if order {
        cp384_set(m,0xecec196accc52973,0x581a0db248b0a77a,0xc7634d81f4372ddf,
            0xffffffffffffffff,0xffffffffffffffff,0xffffffffffffffff);
        return 0xe88fdc45;
    }
    cp384_set(m,0x00000000ffffffff,0xffffffff00000000,0xfffffffffffffffe,
        0xffffffffffffffff,0xffffffffffffffff,0xffffffffffffffff);
    return 1;
}
// With R=2^384, each 768-byte context contains m, R^2 mod m, R mod m,
// 1, two scratch integers, m-2 and the Montgomery factor. Neither
// exponent needs a borrow from its second digit.
fn cp384_mod_init(m,order) {
    let factor=cp384_modulus(m,order);
    cp384_set(m+288,1,0,0,0,0,0);
    cr_copy(m+576,m,96);
    store64(m+576,load64(m)-2);
    store64(m+672,factor);
}
// Install p, the subgroup order n, then b and G in Montgomery form.
fn cp384_init(p) {
    cp384_mod_init(p,0);
    cp384_set(p+96,0xfffffffe00000001,0x0000000200000000,0xfffffffe00000000,
        0x0000000200000000,1,0);
    cp384_set(p+192,0xffffffff00000001,0x00000000ffffffff,1,0,0,0);
    let n=p+768;
    cp384_mod_init(n,1);
    cp384_set(n+96,0x2d319b2419b409a9,0xff3d81e5df1aa419,0xbc3e483afcb82947,
        0xd40d49174aab1cc5,0x3fb05b7a28266895,0x0c84ee012b39bf21);
    cp384_set(n+192,0x1313e695333ad68d,0xa7e5f24db74f5885,0x389cb27e0bc8d220,0,0,0);
    cp384_set(p+1536,0x081188719d412dcc,0xf729add87a4c32ec,0x77f2209b1920022e,
        0xe3374bee94938ae2,0xb62b21f41f022094,0xcd08114b604fbff9);
    cp384_set(p+1632,0x3dd0756649c0b528,0x20e378e2a0d6ce38,0x879c3afc541b4d6e,
        0x6454868459a30eff,0x812ff723614ede2b,0x4d3aadc2299e1513);
    cp384_set(p+1728,0x23043dad4b03a4fe,0xa1bfa8bf7bb4a9ac,0x8bade7562e83b050,
        0xc6c3521968f4ffd9,0xdd8002263969a840,0x2b78abc25a15c5e9);
    cr_copy(p+1824,p+192,96);
}

fn cp384_nonzero(a) {
    let v=load64(a)|load64(a+8)|load64(a+16)|load64(a+24);
    v=v|load64(a+32)|load64(a+40)|load64(a+48)|load64(a+56);
    v=v|load64(a+64)|load64(a+72)|load64(a+80)|load64(a+88);
    return v!=0;
}
fn cp384_equal(a,b) {
    let diff=cr_diff32(0,a,b);
    diff=cr_diff32(diff,a+32,b+32);
    return cr_diff32(diff,a+64,b+64)==0;
}
fn cp384_sub_digit(x,y,borrow) {return x-(y-borrow);}
fn cp384_add_digit(x,y,carry) {return x+y+carry;}
// Subtraction returns a signed borrow (-1 or 0), addition a carry (0 or 1).
fn cp384_sub_words(d,a,b) {
    let borrow=0;
    let i=0;
    while i<96 {
        let w=cp384_sub_digit(load64(a+i),load64(b+i),borrow);
        store64(d+i,w&0xffffffff);
        borrow=w>>32;
        i=i+8;
    }
    return borrow;
}
fn cp384_add_words(d,a,b) {
    let carry=0;
    let i=0;
    while i<96 {
        let w=cp384_add_digit(load64(a+i),load64(b+i),carry);
        store64(d+i,w&0xffffffff);
        carry=w>>32;
        i=i+8;
    }
    return carry;
}
fn cp384_less(a,m) {return cp384_sub_words(m+480,a,m)&1;}
fn cp384_scalar_ok(a,n) {return cp384_nonzero(a) && cp384_less(a,n);}

// Reduce 0 <= top*R+a < 2m. An extra high bit pays the borrow from a-m.
// The destination may coincide with either operand throughout add/sub/mul.
fn cp384_keep(top,borrow) {return top+borrow<0;}
fn cp384_reduce(d,a,top,m) {
    let diff=m+480;
    let borrow=cp384_sub_words(diff,a,m);
    if cp384_keep(top,borrow) {
        if d==a {return 0;}
        diff=a;
    }
    let i=0;
    while i<96 {store64(d+i,load64(diff+i));i=i+8;}
    return 0;
}
fn cp384_add(d,a,b,m) {
    let carry=cp384_add_words(d,a,b);
    cp384_reduce(d,d,carry,m);
}
fn cp384_sub(d,a,b,m) {
    if cp384_sub_words(d,a,b) {cp384_add_words(d,d,m);}
}
fn cp384_factor(low,inv) {return (low*inv)&0xffffffff;}
// (2^32-1)^2 + 2*(2^32-1) fits an unsigned word. The high digit
// must discard sign extension from the arithmetic right shift.
fn cp384_acc(d,product,digit,carry) {
    let w=product+digit+carry;
    store64(d,w&0xffffffff);
    return cp384_high(w);
}
// Coarsely integrated operand scanning, d = a*b/R mod m. Each round
// adds a*b_i and q*m, then drops the cancelled low digit. For reduced
// operands the accumulator stays below a+m, with one extra bit in top.
fn cp384_mul(d,a,b,m) {
    let t=m+384;
    cp384_set(t,0,0,0,0,0,0);
    let top=0;
    let i=0;
    while i<96 {
        let digit=load64(b+i);
        let carry=0;
        let j=0;
        while j<96 {
            carry=cp384_acc(t+j,digit*load64(a+j),load64(t+j),carry);
            j=j+8;
        }
        let first=carry;
        let q=cp384_factor(load64(t),load64(m+672));
        carry=cp384_high(q*load64(m)+load64(t));
        j=8;
        while j<96 {
            carry=cp384_acc(t+j-8,q*load64(m+j),load64(t+j),carry);
            j=j+8;
        }
        top=cp384_acc(t+88,top,first,carry);
        i=i+8;
    }
    cp384_reduce(d,t,top,m);
}
// The window lies within a single digit of an ordinary 384-bit integer.
fn cp384_window(k,bit,width) {
    return (load64(k+8*(bit>>5))>>(bit&31))&((1<<width)-1);
}
// Fermat inversion in Montgomery representation. Require d distinct from a.
fn cp384_inv(d,a,m) {
    cr_copy(d,m+192,96);
    let bit=384;
    while bit>0 {
        bit=bit-1;
        cp384_mul(d,d,d,m);
        if cp384_window(m+576,bit,1) {cp384_mul(d,d,a,m);}
    }
}

// Check canonical coordinates before conversion and y^2=x^3-3x+b after.
// Raw x||y cannot encode infinity. The curve has cofactor one.
fn cp384_decode(q,pub,t,p) {
    cp384_unpack(q,pub);
    cp384_unpack(q+96,pub+48);
    if !cp384_less(q,p) || !cp384_less(q+96,p) {return 0;}
    cp384_mul(q,q,p+96,p);
    cp384_mul(q+96,q+96,p+96,p);
    cr_copy(q+192,p+192,96);
    cp384_mul(t,q,q,p);
    cp384_mul(t,t,q,p);
    cp384_add(t+96,q,q,p);
    cp384_add(t+96,t+96,q,p);
    cp384_sub(t,t,t+96,p);
    cp384_add(t,t,p+1536,p);
    cp384_mul(t+96,q+96,q+96,p);
    return cp384_equal(t,t+96);
}
fn cp384_infinity(d,p) {
    cp384_set(d,0,0,0,0,0,0);
    cr_copy(d+96,p+192,96);
    cp384_set(d+192,0,0,0,0,0,0);
}
fn cp384_triple(d,a,t,p) {
    cp384_add(t,a,a,p);
    cp384_add(d,t,a,p);
}
// x1*y2+y1*x2. Equal input addresses select doubling.
fn cp384_cross(d,x1,y1,x2,y2,t,p) {
    cp384_mul(d,x1,y2,p);
    if x1==x2 {cp384_add(d,d,d,p);}
    else {
        cp384_mul(t,y1,x2,p);
        cp384_add(d,d,t,p);
    }
}
// Renes, Costello and Batina, ePrint 2015/1060, Algorithm 4 for a=-3.
// Complete projective addition includes equal inputs, inverses and infinity.
// Compute all input products before overwriting either point.
fn cp384_point_add(d,l,r,p) {
    let b=p+1536;
    let xx=p+1920;let yy=p+2016;let zz=p+2112;
    let xy=p+2208;let xz=p+2304;let yz=p+2400;
    let plus=p+2496;let minus=p+2592;let h=p+2688;let t=p+2784;
    cp384_mul(xx,l,r,p);
    cp384_mul(yy,l+96,r+96,p);
    cp384_mul(zz,l+192,r+192,p);
    cp384_cross(xy,l,l+96,r,r+96,t,p);
    cp384_cross(xz,l,l+192,r,r+192,t,p);
    cp384_cross(yz,l+96,l+192,r+96,r+192,t,p);
    // plus,minus = yy +/- 3(xz-b*zz)
    cp384_mul(h,b,zz,p);
    cp384_sub(h,xz,h,p);
    cp384_triple(h,h,t,p);
    cp384_add(plus,yy,h,p);
    cp384_sub(minus,yy,h,p);
    // h = 3(b*xz-3zz-xx), then replace xx by 3(xx-zz).
    cp384_triple(zz,zz,t,p);
    cp384_mul(h,b,xz,p);
    cp384_sub(h,h,zz,p);
    cp384_sub(h,h,xx,p);
    cp384_triple(h,h,t,p);
    cp384_triple(xx,xx,t,p);
    cp384_sub(xx,xx,zz,p);
    cp384_mul(d,plus,xy,p);
    cp384_mul(t,yz,h,p);
    cp384_sub(d,d,t,p);
    cp384_mul(d+96,plus,minus,p);
    cp384_mul(t,xx,h,p);
    cp384_add(d+96,d+96,t,p);
    cp384_mul(d+192,minus,yz,p);
    cp384_mul(t,xy,xx,p);
    cp384_add(d+192,d+192,t,p);
}
// Two public two-bit windows select i*G+j*peer at slot i+4*j.
// Table indexing and branches depend on public verification data.
fn cp384_slot(table,i,j) {return table+288*(i+4*j);}
fn cp384_joint(d,u1,u2,peer,p) {
    let g=p+1632;
    let table=p+2880;
    cp384_infinity(table,p);
    cr_copy(table+288,g,288);
    let i=2;
    while i<16 {
        let slot=table+i*288;
        if i>=4 {cp384_point_add(slot,slot-4*288,peer,p);}
        else {cp384_point_add(slot,slot-288,g,p);}
        i=i+1;
    }
    cp384_infinity(d,p);
    let bit=384;
    while bit>0 {
        bit=bit-2;
        let slot=cp384_slot(table,cp384_window(u1,bit,2),cp384_window(u2,bit,2));
        cp384_point_add(d,d,d,p);
        cp384_point_add(d,d,d,p);
        cp384_point_add(d,d,slot,p);
    }
}
