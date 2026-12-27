// RFC 8439 section 2.3. Apply the quarter round in logical matrix
// coordinates to a snapshot, then compare the four diagonal results to
// every word in the implementation's in-place double round.
import "../chacha.flex";

requires readable_bytes(p,4);
reads bytes(p,4);
spec fn chacha_spec_word(p) {
    return load8(p)|(load8(p+1)<<8)|(load8(p+2)<<16)|(load8(p+3)<<24);
}

// Return either (a,b) or (c,d). Express the rotations with shifts on
// nonnegative 32-bit operands independently of the executable helper.
spec fn chacha_spec_pair(a,b,c,d,second) {
    a=(a+b)&0xffffffff;
    d=(((d^a)<<16)&0xffffffff)|((d^a)>>16);
    c=(c+d)&0xffffffff;
    b=(((b^c)<<12)&0xffffffff)|((b^c)>>20);
    a=(a+b)&0xffffffff;
    d=(((d^a)<<8)&0xffffffff)|((d^a)>>24);
    c=(c+d)&0xffffffff;
    b=(((b^c)<<7)&0xffffffff)|((b^c)>>25);
    if second {return c|(d<<32);}
    return a|(b<<32);
}

// The four arguments each hold a vertical pair from the first pass.
// The diagonal takes the lower word of column i, the upper word of i+1,
// then the lower and upper words of i+2 and i+3 from the other two rows.
spec fn chacha_spec_diag(ab,bc,cd,da,second) {
    return chacha_spec_pair(ab&0xffffffff,(bc>>32)&0xffffffff,
        cd&0xffffffff,(da>>32)&0xffffffff,second);
}

// Use one model address to bound alias resolution. The state still has
// 512 arbitrary input bits. chacha_proof_quarter separately checks the
// accesses for arbitrary base addresses, lanes and diagonal selection.
requires writable_bytes(4096,64);
reads bytes(4096,64);
modifies bytes(4096,64);
fn chacha_proof_double() {
    let x=4096;
    ghost let a0=chacha_spec_word(x);
    ghost let a1=chacha_spec_word(x+4);
    ghost let a2=chacha_spec_word(x+8);
    ghost let a3=chacha_spec_word(x+12);
    ghost let b0=chacha_spec_word(x+16);
    ghost let b1=chacha_spec_word(x+20);
    ghost let b2=chacha_spec_word(x+24);
    ghost let b3=chacha_spec_word(x+28);
    ghost let c0=chacha_spec_word(x+32);
    ghost let c1=chacha_spec_word(x+36);
    ghost let c2=chacha_spec_word(x+40);
    ghost let c3=chacha_spec_word(x+44);
    ghost let d0=chacha_spec_word(x+48);
    ghost let d1=chacha_spec_word(x+52);
    ghost let d2=chacha_spec_word(x+56);
    ghost let d3=chacha_spec_word(x+60);
    ghost let ab0=chacha_spec_pair(a0,b0,c0,d0,0);
    ghost let ab1=chacha_spec_pair(a1,b1,c1,d1,0);
    ghost let ab2=chacha_spec_pair(a2,b2,c2,d2,0);
    ghost let ab3=chacha_spec_pair(a3,b3,c3,d3,0);
    ghost let cd0=chacha_spec_pair(a0,b0,c0,d0,1);
    ghost let cd1=chacha_spec_pair(a1,b1,c1,d1,1);
    ghost let cd2=chacha_spec_pair(a2,b2,c2,d2,1);
    ghost let cd3=chacha_spec_pair(a3,b3,c3,d3,1);

    cr_chacha_double(x);
    assert (chacha_spec_word(x)|(chacha_spec_word(x+20)<<32))==chacha_spec_diag(ab0,ab1,cd2,cd3,0);
    assert (chacha_spec_word(x+4)|(chacha_spec_word(x+24)<<32))==chacha_spec_diag(ab1,ab2,cd3,cd0,0);
    assert (chacha_spec_word(x+8)|(chacha_spec_word(x+28)<<32))==chacha_spec_diag(ab2,ab3,cd0,cd1,0);
    assert (chacha_spec_word(x+12)|(chacha_spec_word(x+16)<<32))==chacha_spec_diag(ab3,ab0,cd1,cd2,0);
    assert (chacha_spec_word(x+32)|(chacha_spec_word(x+52)<<32))==chacha_spec_diag(ab2,ab3,cd0,cd1,1);
    assert (chacha_spec_word(x+36)|(chacha_spec_word(x+56)<<32))==chacha_spec_diag(ab3,ab0,cd1,cd2,1);
    assert (chacha_spec_word(x+40)|(chacha_spec_word(x+60)<<32))==chacha_spec_diag(ab0,ab1,cd2,cd3,1);
    assert (chacha_spec_word(x+44)|(chacha_spec_word(x+48)<<32))==chacha_spec_diag(ab1,ab2,cd3,cd0,1);
    return 0;
}
