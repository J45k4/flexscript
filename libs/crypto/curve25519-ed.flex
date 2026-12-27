// Ed25519 group and scalar operations, RFC 8032 sections 5.1.2-5.1.4.
// Internal helpers take valid, disjoint storage except where noted. Points
// occupy 320 bytes in extended (X,Y,Z,T) coordinates, x=X/Z, y=Y/Z, XY=ZT.
import "curve25519-field.flex";

// L = 2^252 + 27742317777372353535851937790883648493, little endian.
fn c25519_order_lo() {return 0x5812631a5cf5d3ed;}
fn c25519_order_mid() {return 0x14def9dea2f79cd6;}
fn c25519_order_hi() {return 0x1000000000000000;}
fn c25519_order(l) {
    store64(l,c25519_order_lo());
    store64(l+8,c25519_order_mid());
    store64(l+16,0);
    store64(l+24,c25519_order_hi());
    return l;
}

// A subtraction digit is signed. Its high word is the next borrow, 0 or
// -1. The low 32 bits are the corresponding digit of the difference.
fn c25519_sc_diff(x,y,borrow) {return x-(y-borrow);}

// Unsigned comparison of a higher word, retaining the lower words' result
// on equality. Flipping the sign bit maps unsigned order to signed order.
fn c25519_sc_less(a,b,low) {
    return ((a^0x8000000000000000)<(b^0x8000000000000000))|((a==b)&low);
}

fn c25519_sc_canonical(s) {
    let less=c25519_sc_less(load64(s),c25519_order_lo(),0);
    less=c25519_sc_less(load64(s+8),c25519_order_mid(),less);
    less=c25519_sc_less(load64(s+16),0,less);
    return c25519_sc_less(load64(s+24),c25519_order_hi(),less);
}

// Reduce a 64-byte scalar modulo L by fixed-work binary long division.
// For each incoming bit 0 <= 2*r+bit < 2*L, so one conditional subtraction
// suffices. The two 32-byte candidates share 64 scratch bytes. out (32
// bytes) may alias wide because no output is written before the final step.
fn c25519_sc_reduce(out,wide,l,t) {
    let r=t;let diff=t+32;
    cr_fill(r,0,32);
    let i=511;
    while i>=0 {
        let carry=c25519_bit(wide,i);
        let borrow=0;
        let j=0;
        while j<32 {
            let v=2*cr_load32le(r+j)+carry;
            carry=v>>32;
            let d=c25519_sc_diff(v&0xffffffff,cr_load32le(l+j),borrow);
            borrow=d>>32;
            cr_store32le(r+j,v);
            cr_store32le(diff+j,d);
            j=j+4;
        }
        c25519_swap(r,diff,32,1+borrow);
        i=i-1;
    }
    return cr_copy(out,r,32);
}

fn c25519_sc_acc(x,y,v,carry) {return x*y+v+carry;}

// (r+k*a) mod L, all inputs 32 bytes. Each base-256 digit and the incoming
// carry are <= 255, so every accumulator fits in 16 bits. Scratch 128 bytes.
fn c25519_sc_muladd(out,r,k,a,l,t) {
    cr_copy(t,r,32);
    cr_fill(t+32,0,32);
    let i=0;
    while i<32 {
        let carry=0;
        let j=0;
        while j<32 {
            let v=c25519_sc_acc(load8(k+i),load8(a+j),load8(t+i+j),carry);
            store8(t+i+j,v);
            carry=v>>8;
            j=j+1;
        }
        store8(t+i+32,carry);
        i=i+1;
    }
    return c25519_sc_reduce(out,t,l,t+64);
}

fn c25519_ed_base(p) {
    c25519_words(p,0xc9562d608f25d51a,0x692cc7609525a7b2,0xc0a4e231fdd6dc5c,0x216936d3cd6e53fe);
    c25519_words(p+80,0x6666666666666658,0x6666666666666666,0x6666666666666666,0x6666666666666666);
    c25519_small(p+160,1);
    c25519_mul(p+240,p,p+80);
    return p;
}

fn c25519_ed_twod(out) {
    return c25519_words(out,0xebd69b9426b2f159,0x00e0149a8283b156,0x198e80f2eef3d130,0x2406d9dc56dffce7);
}

// Complete addition for a=-1, including doubling. All input reads finish
// before any output write. 640 bytes of temporary storage, plus 2*d.
fn c25519_ed_add(out,p,q,twod,t) {
    let a=t;let b=t+80;let c=t+160;let d=t+240;
    let e=t+320;let f=t+400;let g=t+480;let h=t+560;
    c25519_sub(e,p+80,p);c25519_sub(f,q+80,q);
    c25519_mul(a,e,f);
    c25519_add(e,p+80,p);c25519_add(f,q+80,q);
    c25519_mul(b,e,f);
    c25519_mul(c,p+240,q+240);c25519_mul(c,c,twod);
    c25519_add(d,p+160,p+160);c25519_mul(d,d,q+160);
    c25519_sub(e,b,a);c25519_sub(f,d,c);
    c25519_add(g,d,c);c25519_add(h,b,a);
    c25519_mul(out,e,f);
    c25519_mul(out+80,g,h);
    c25519_mul(out+160,f,g);
    c25519_mul(out+240,e,h);
    return out;
}

// Fixed 256-step ladder, one complete add and double per bit. No
// secret-indexed tables. out may be p. Scratch 320+80+640 = 1040 bytes.
fn c25519_ed_mul(out,p,k,t) {
    let q=t;let twod=t+320;let work=t+400;
    cr_copy(q,p,320);
    cr_fill(out,0,320);
    store64(out+80,1);store64(out+160,1);
    c25519_ed_twod(twod);
    let prev=0;
    let i=255;
    while i>=0 {
        let bit=c25519_bit(k,i);
        c25519_swap(out,q,320,prev^bit);
        prev=bit;
        c25519_ed_add(q,out,q,twod,work);
        c25519_ed_add(out,out,out,twod,work);
        i=i-1;
    }
    c25519_swap(out,q,320,prev);
    return out;
}

// Compress to the canonical y coordinate and the low bit of x. Scratch 320.
fn c25519_ed_encode(out,p,t) {
    let iz=t;let a=t+80;
    c25519_inv(iz,p+160,a);
    c25519_mul(a,p,iz);
    c25519_pack(out,a);
    let sign=load8(out)&1;
    c25519_mul(a,p+80,iz);
    c25519_pack(out,a);
    store8(out+31,load8(out+31)|(sign<<7));
    return out;
}

fn c25519_ed_check_x(x,u,v,t) {
    c25519_mul(t,x,x);
    c25519_mul(t,t,v);
    c25519_pack(t+80,t);
    c25519_pack(t+112,u);
    return crypto_equal(t+80,t+112,32);
}

// y>=2^255-19 iff all upper 191 bits of y are set and the low unsigned
// word is in [2^64-19,2^64-1]. Bit 255 encodes the sign of x.
fn c25519_ed_y_canonical(enc) {
    let high=load64(enc+8)&load64(enc+16)&(load64(enc+24)|0x8000000000000000);
    let low=load64(enc);
    return high!=-1 || low>=0 || low< -19;
}

// Decode an untrusted public point. Scratch 640 bytes. Reject y>=p,
// nonsquares, and both encodings of x=0 (identity and order two). Public
// inputs only. The prime-subgroup check in c25519_ed_checked follows.
fn c25519_ed_decode(p,enc,t) {
    if !c25519_ed_y_canonical(enc) {return 0;}
    let x=p;let y=p+80;let z=p+160;let xy=p+240;
    let u=t;let v=t+80;let v3=t+160;let uv7=t+240;let work=t+320;
    let sign=load8(enc+31)>>7;
    c25519_unpack(y,enc);
    c25519_small(z,1);
    // d=-121665/121666. Solve v*x^2=u using the combined inversion and
    // square root x = u*v^3 * (u*v^7)^((p-5)/8).
    c25519_words(v,0x75eb4dca135978a3,0x00700a4d4141d8ab,0x8cc740797779e898,0x52036cee2b6ffe73);
    c25519_mul(u,y,y);
    c25519_mul(v,v,u);c25519_add(v,v,z);
    c25519_sub(u,u,z);c25519_mul(u,u,z);
    c25519_mul(v3,v,v);c25519_mul(v3,v3,v);
    c25519_mul(uv7,v3,v3);c25519_mul(uv7,uv7,v);c25519_mul(uv7,uv7,u);
    c25519_pow22523(x,uv7,work);
    c25519_mul(x,x,v3);c25519_mul(x,x,u);
    if !c25519_ed_check_x(x,u,v,work) {
        // The other square root candidate differs by sqrt(-1).
        c25519_words(work,0xc4ee1b274a0ea0b0,0x2f431806ad2fe478,0x2b4d00993dfbd7a7,0x2b8324804fc1df0b);
        c25519_mul(x,x,work);
        if !c25519_ed_check_x(x,u,v,work) {return 0;}
    }
    c25519_pack(work,x);
    if !c25519_nonzero(work) {return 0;}
    if (load8(work)&1)!=sign {
        c25519_small(work,-1);
        c25519_mul(x,x,work);
    }
    c25519_mul(xy,x,y);
    return 1;
}

// [L]P must be the identity (X=0,Y=Z,Z!=0). This excludes torsion and
// points with a nontrivial torsion component. Scratch 320+1040 = 1360.
fn c25519_ed_checked(p,enc,l,t) {
    if !c25519_ed_decode(p,enc,t) {return 0;}
    let q=t;let a=t+320;
    c25519_ed_mul(q,p,l,a);
    c25519_pack(a,q);
    c25519_pack(a+32,q+80);
    c25519_pack(a+64,q+160);
    return !c25519_nonzero(a) && c25519_nonzero(a+64) && crypto_equal(a+32,a+64,32);
}

// Projective equality of two valid points. 144 scratch bytes.
fn c25519_ed_equal(p,q,t) {
    let i=0;
    while i<160 {
        c25519_mul(t,p+i,q+160);
        c25519_pack(t+80,t);
        c25519_mul(t,q+i,p+160);
        c25519_pack(t+112,t);
        if !crypto_equal(t+80,t+112,32) {return 0;}
        i=i+80;
    }
    return 1;
}
