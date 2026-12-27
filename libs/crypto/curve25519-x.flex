// X25519, RFC 7748 sections 5 and 6.1.
import "curve25519-field.flex";

// 255 fixed ladder steps. x1 is the masked input coordinate, R0/R1 are
// adjacent multiples in projective (X:Z) coordinates, a24 = (486662-2)/4.
// Scratch is 15 field elements (1200 bytes), including x1 at offset 0.
fn c25519_ladder(out,k,x1) {
    let x2=x1+80;let z2=x1+160;let x3=x1+240;let z3=x1+320;
    let a24=x1+400;
    let a=x1+480;let aa=x1+560;let b=x1+640;let bb=x1+720;let e=x1+800;
    let c=x1+880;let d=x1+960;let da=x1+1040;let cb=x1+1120;
    c25519_small(x2,1);c25519_small(z2,0);
    cr_copy(x3,x1,80);c25519_small(z3,1);
    c25519_small(a24,121665);
    let prev=0;
    let i=254;
    while i>=0 {
        let bit=c25519_bit(k,i);
        c25519_swap(x2,x3,160,prev^bit);
        prev=bit;
        c25519_add(a,x2,z2);c25519_mul(aa,a,a);
        c25519_sub(b,x2,z2);c25519_mul(bb,b,b);
        c25519_sub(e,aa,bb);
        c25519_add(c,x3,z3);c25519_sub(d,x3,z3);
        c25519_mul(da,d,a);c25519_mul(cb,c,b);
        c25519_add(x3,da,cb);c25519_mul(x3,x3,x3);
        c25519_sub(z3,da,cb);c25519_mul(z3,z3,z3);c25519_mul(z3,z3,x1);
        c25519_mul(x2,aa,bb);
        c25519_mul(z2,a24,e);c25519_add(z2,aa,z2);c25519_mul(z2,e,z2);
        i=i-1;
    }
    c25519_swap(x2,x3,160,prev);
    c25519_inv(a,z2,aa);
    c25519_mul(a,x2,a);
    return c25519_pack(out,a);
}

// Internal peer=0 selects the public base point. The caller has already
// checked the peer span. Stage the result before publishing any bytes.
fn c25519_x(secret,peer,out) {
    if !cr_span(secret,32) || !cr_span(out,32) || cr_overlap(secret,32,out,32) {return 0;}
    if peer && cr_overlap(peer,32,out,32) {return 0;}
    let k=cr_alloc(1264);
    if !k {return 0;}
    let result_bytes=k+32;
    let x1=k+64;
    cr_copy(k,secret,32);
    c25519_clamp(k);
    if peer {c25519_unpack(x1,peer);}
    else {c25519_small(x1,9);}
    c25519_ladder(result_bytes,k,x1);
    let ok=c25519_nonzero(result_bytes);
    if ok {cr_copy(out,result_bytes,32);}
    cr_free(k,1264);
    return ok;
}

// Each argument points to 32 bytes. The caller owns all buffers, including
// a disjoint output. Each call allocates, wipes and frees 1264 scratch bytes.
// Return 1 on success or 0 with output untouched on error.
fn crypto_x25519_public(secret,out) {return c25519_x(secret,0,out);}

// As above. Accept masked and noncanonical u as required by RFC 7748.
// Reject every peer that produces an all-zero shared secret.
fn crypto_x25519(secret,peer,out) {
    if !cr_span(peer,32) {return 0;}
    return c25519_x(secret,peer,out);
}
