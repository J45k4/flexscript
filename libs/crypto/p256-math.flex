// P-256 arithmetic. A number occupies 64 bytes: eight little-endian
// base-2^32 digits, each stored in a full word. A point is three numbers
// X,Y,Z representing (X/Z,Y/Z) with infinity (0:1:0).
import "common.flex";

fn cp256_unpack(d,src) {
    cp256_set(d,cr_load64be(src+24),cr_load64be(src+16),cr_load64be(src+8),cr_load64be(src));
}
fn cp256_get_pair(a) {return load64(a)|(load64(a+8)<<32);}
fn cp256_pack(dst,a) {
    cr_store64be(dst+24,cp256_get_pair(a));
    cr_store64be(dst+16,cp256_get_pair(a+16));
    cr_store64be(dst+8,cp256_get_pair(a+32));
    cr_store64be(dst,cp256_get_pair(a+48));
}
fn cp256_pair(d,w) {
    store64(d,w&0xffffffff);
    store64(d+8,(w>>32)&0xffffffff);
}
fn cp256_set(d,w0,w1,w2,w3) {
    cp256_pair(d,w0);cp256_pair(d+16,w1);
    cp256_pair(d+32,w2);cp256_pair(d+48,w3);
}

// Each 512-byte modulus context holds m, R^2, R, 1, two scratch numbers,
// m-2 and the Montgomery factor -1/m mod 2^32. R=2^256. The low digit of
// both moduli is >=2, so m-2 does not borrow from the next digit.
fn cp256_mod_init(m,factor) {
    cp256_set(m+192,1,0,0,0);
    cr_copy(m+384,m,64);
    store64(m+384,load64(m)-2);
    store64(m+448,factor);
}
// SP 800-186, secp256r1. Install the exact modulus and return its
// Montgomery factor together so the checker can verify their relation.
fn cp256_modulus(m,order) {
    if order {
        cp256_set(m,0xf3b9cac2fc632551,0xbce6faada7179e84,0xffffffffffffffff,0xffffffff00000000);
        return 0xee00bc4f;
    }
    cp256_set(m,0xffffffffffffffff,0x00000000ffffffff,0,0xffffffff00000001);
    return 1;
}
// The curve context starts with p and the subgroup order n, then b and
// G in Montgomery representation.
fn cp256_init(p) {
    cp256_mod_init(p,cp256_modulus(p,0));
    cp256_set(p+64,3,0xfffffffbffffffff,0xfffffffffffffffe,0x00000004fffffffd);
    cp256_set(p+128,1,0xffffffff00000000,0xffffffffffffffff,0x00000000fffffffe);
    let n=p+512;
    cp256_mod_init(n,cp256_modulus(n,1));
    cp256_set(n+64,0x83244c95be79eea2,0x4699799c49bd6fa6,0x2845b2392b6bec59,0x66e12d94f3d95620);
    cp256_set(n+128,0x0c46353d039cdaaf,0x4319055258e8617b,0,0x00000000ffffffff);
    cp256_set(p+1024,0xd89cdf6229c4bddf,0xacf005cd78843090,0xe5a220abf7212ed6,0xdc30061d04874834);
    cp256_set(p+1088,0x79e730d418a9143c,0x75ba95fc5fedb601,0x79fb732b77622510,0x18905f76a53755c6);
    cp256_set(p+1152,0xddf25357ce95560a,0x8b4ab8e4ba19e45c,0xd2e88688dd21f325,0x8571ff1825885d85);
    cr_copy(p+1216,p+128,64);
}

// mask is 0 or -1. Source and destination may coincide exactly.
fn cp256_pick(a,b,mask) {return a^((a^b)&mask);}
fn cp256_select(d,a,b,mask,size) {
    let i=0;
    while i<size {
        store64(d+i,cp256_pick(load64(a+i),load64(b+i),mask));
        i=i+8;
    }
}
fn cp256_nonzero(a) {
    let v=load64(a)|load64(a+8)|load64(a+16)|load64(a+24);
    v=v|load64(a+32)|load64(a+40)|load64(a+48)|load64(a+56);
    return ((v|-v)>>63)&1;
}
fn cp256_sub_digit(x,y,borrow) {return x-(y-borrow);}
fn cp256_add_digit(x,y,mask,carry) {return x+(y&mask)+carry;}
// Return the signed carry, -1 or 0 for subtraction and 0 or 1 for addition.
fn cp256_sub_words(d,a,b) {
    let borrow=0;
    let i=0;
    while i<64 {
        let w=cp256_sub_digit(load64(a+i),load64(b+i),borrow);
        store64(d+i,w&0xffffffff);
        borrow=w>>32;
        i=i+8;
    }
    return borrow;
}
fn cp256_add_words(d,a,b,mask) {
    let carry=0;
    let i=0;
    while i<64 {
        let w=cp256_add_digit(load64(a+i),load64(b+i),mask,carry);
        store64(d+i,w&0xffffffff);
        carry=w>>32;
        i=i+8;
    }
    return carry;
}
fn cp256_less(a,m) {return cp256_sub_words(m+320,a,m)&1;}
fn cp256_scalar_ok(a,n) {return cp256_nonzero(a)&cp256_less(a,n);}

// Given 0 <= top*R+a < 2m, subtract m exactly when the full value is
// >=m. An outstanding borrow may be paid by the extra top digit.
fn cp256_keep_mask(top,borrow) {return top+borrow;}
fn cp256_reduce(d,a,top,m) {
    let diff=m+320;
    let mask=cp256_keep_mask(top,cp256_sub_words(diff,a,m));
    cp256_select(d,diff,a,mask,64);
}
fn cp256_add(d,a,b,m) {
    let carry=cp256_add_words(d,a,b,-1);
    cp256_reduce(d,d,carry,m);
}
fn cp256_sub(d,a,b,m) {
    let borrow=cp256_sub_words(d,a,b);
    cp256_add_words(d,d,m,borrow);
}
fn cp256_factor(low,inv) {return (low*inv)&0xffffffff;}
fn cp256_high(w) {return (w>>32)&0xffffffff;}

// Coarsely integrated operand scanning, d = a*b/R mod m. Each product
// plus a digit and carry fits an unsigned word, even at (2^32-1)^2 +
// 2*(2^32-1). The shift must discard sign extension. Each round adds
// a*b_i and q*m, then drops the cancelled low digit. For reduced inputs
// the accumulator stays below a+m. The extra digit lives in top.
// As for add/sub, d may alias either operand but never modulus scratch.
fn cp256_mul(d,a,b,m) {
    let t=m+256;
    cp256_set(t,0,0,0,0);
    let top=0;
    let i=0;
    while i<64 {
        let digit=load64(b+i);
        let carry=0;
        let j=0;
        while j<64 {
            let w=digit*load64(a+j)+load64(t+j)+carry;
            store64(t+j,w&0xffffffff);
            carry=cp256_high(w);
            j=j+8;
        }
        top=top+carry;
        let q=cp256_factor(load64(t),load64(m+448));
        carry=cp256_high(q*load64(m)+load64(t));
        j=8;
        while j<64 {
            let w=q*load64(m+j)+load64(t+j)+carry;
            store64(t+j-8,w&0xffffffff);
            carry=cp256_high(w);
            j=j+8;
        }
        top=top+carry;
        store64(t+56,top&0xffffffff);
        top=top>>32;
        i=i+8;
    }
    cp256_reduce(d,t,top,m);
}
// k is a 256-bit integer. The requested window must fit in one digit.
fn cp256_window(k,bit,width) {
    return (load64(k+8*(bit>>5))>>(bit&31))&((1<<width)-1);
}
// Fermat inversion in Montgomery representation. The operand and output
// must be distinct. Only bits of the fixed public exponent affect control.
fn cp256_inv(d,a,m) {
    cr_copy(d,m+128,64);
    let bit=256;
    while bit>0 {
        bit=bit-1;
        cp256_mul(d,d,d,m);
        if cp256_window(m+384,bit,1) {cp256_mul(d,d,a,m);}
    }
}

// Check the SEC 1 affine encoding before converting it. There is no
// infinity encoding among raw x||y pairs. P-256 has cofactor one, so
// curve membership also establishes membership of the prime-order group.
// The caller supplies 192 bytes for q and 128 for scratch t, disjoint.
fn cp256_decode(q,pub,t,p) {
    cp256_unpack(q,pub);
    cp256_unpack(q+64,pub+32);
    if !cp256_less(q,p) || !cp256_less(q+64,p) {return 0;}
    cp256_mul(q,q,p+64,p);
    cp256_mul(q+64,q+64,p+64,p);
    cr_copy(q+128,p+128,64);
    cp256_mul(t,q,q,p);
    cp256_mul(t,t,q,p);
    cp256_add(t+64,q,q,p);
    cp256_add(t+64,t+64,q,p);
    cp256_sub(t,t,t+64,p);
    cp256_add(t,t,p+1024,p);
    cp256_mul(t+64,q+64,q+64,p);
    return crypto_equal(t,t+64,64);
}
fn cp256_infinity(d,p) {
    cp256_set(d,0,0,0,0);
    cr_copy(d+64,p+128,64);
    cp256_set(d+128,0,0,0,0);
}
fn cp256_triple(d,a,t,p) {
    cp256_add(t,a,a,p);
    cp256_add(d,t,a,p);
}
// Compute x1*y2+y1*x2. The address test is fixed by the caller's
// doubling/addition schedule and never compares coordinate values.
fn cp256_cross(d,x1,y1,x2,y2,t,p) {
    cp256_mul(d,x1,y2,p);
    if x1==x2 {cp256_add(d,d,d,p);}
    else {
        cp256_mul(t,y1,x2,p);
        cp256_add(d,d,t,p);
    }
}
// Complete projective addition for a=-3 (Renes, Costello and Batina,
// ePrint 2015/1060, Algorithm 4). Includes equal inputs, inverses and
// infinity. All input products precede writes to d, allowing d=l or d=r.
fn cp256_point_add(d,l,r,p) {
    let b=p+1024;
    let xx=p+1280;let yy=p+1344;let zz=p+1408;
    let xy=p+1472;let xz=p+1536;let yz=p+1600;
    let plus=p+1664;let minus=p+1728;let h=p+1792;let t=p+1856;
    cp256_mul(xx,l,r,p);
    cp256_mul(yy,l+64,r+64,p);
    cp256_mul(zz,l+128,r+128,p);
    cp256_cross(xy,l,l+64,r,r+64,t,p);
    cp256_cross(xz,l,l+128,r,r+128,t,p);
    cp256_cross(yz,l+64,l+128,r+64,r+128,t,p);
    // plus,minus = yy +/- 3(xz-b*zz)
    cp256_mul(h,b,zz,p);
    cp256_sub(h,xz,h,p);
    cp256_triple(h,h,t,p);
    cp256_add(plus,yy,h,p);
    cp256_sub(minus,yy,h,p);
    // h = 3(b*xz-3zz-xx), then replace xx by 3(xx-zz).
    cp256_triple(zz,zz,t,p);
    cp256_mul(h,b,xz,p);
    cp256_sub(h,h,zz,p);
    cp256_sub(h,h,xx,p);
    cp256_triple(h,h,t,p);
    cp256_triple(xx,xx,t,p);
    cp256_sub(xx,xx,zz,p);
    cp256_mul(d,plus,xy,p);
    cp256_mul(t,yz,h,p);
    cp256_sub(d,d,t,p);
    cp256_mul(d+64,plus,minus,p);
    cp256_mul(t,xx,h,p);
    cp256_add(d+64,d+64,t,p);
    cp256_mul(d+128,minus,yz,p);
    cp256_mul(t,xy,xx,p);
    cp256_add(d+128,d+128,t,p);
}
// The scalar digit never addresses memory. Every table slot is read in
// the same order irrespective of digit, including the infinity slot.
fn cp256_gather(d,table,digit) {
    cr_copy(d,table,192);
    let i=1;
    while i<16 {
        cp256_select(d,d,table+192*i,-(i==digit),192);
        i=i+1;
    }
}
// k*point, or k*point + u*peer if u is non-null (signature verification).
// Scalars are ordinary little-endian digit arrays. The one-scalar path
// processes 64 four-bit windows. The joint path uses 128 pairs of two-bit
// windows. Both schedules include all leading zero windows.
fn cp256_mult(d,k,point,u,peer,p) {
    let chosen=p+1920;
    let table=p+2112;
    let width=4;
    if u {width=2;}
    cp256_infinity(table,p);
    cr_copy(table+192,point,192);
    let i=2;
    while i<16 {
        let slot=table+i*192;
        if u && i>=4 {cp256_point_add(slot,slot-4*192,peer,p);}
        else {cp256_point_add(slot,slot-192,point,p);}
        i=i+1;
    }
    cp256_infinity(d,p);
    let bit=256;
    while bit>0 {
        bit=bit-width;
        let digit=cp256_window(k,bit,width);
        if u {digit=digit|(cp256_window(u,bit,width)<<2);}
        let j=0;
        while j<width {
            cp256_point_add(d,d,d,p);
            j=j+1;
        }
        cp256_gather(chosen,table,digit);
        cp256_point_add(d,d,chosen,p);
    }
}
// Convert a result in place to ordinary affine coordinates. A zero Z
// still follows the fixed exponentiation schedule and reports failure.
fn cp256_affine(q,with_y,t,p) {
    let ok=cp256_nonzero(q+128);
    cp256_inv(t,q+128,p);
    cp256_mul(t,t,p+192,p);
    cp256_mul(q,q,t,p);
    if with_y {cp256_mul(q+64,q+64,t,p);}
    return ok;
}
