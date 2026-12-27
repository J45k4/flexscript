import "../ghash-product.flex";

reads nothing;
modifies nothing;
ensures forall i in 0..64: ((result>>i)&1)==((x>>(i^7))&1);
fn gcm_prove_reflect(x) {
    let y=cr_gcm_reflect(x);
    assert cr_gcm_reflect(y)==x;
    return y;
}

// Reference multiplication by x in coefficient order. Move just one bit
// at a time across the limb boundary, then apply the polynomial on carry.
spec fn gcm_spec_xlow(lo,hi) {
    return (lo<<1)^(-(hi<0)&0x87);
}
spec fn gcm_spec_xhigh(lo,hi) {return (hi<<1)|(lo<0);}

// For every 256-bit product L + H*x^128 the result must be
// L + H + x*H + x^2*H + x^7*H in the field. This proof includes values
// with the top bit set, irrespective of how the four words were obtained.
verify;
fn gcm_prove_product_reduction(l,h,a,b) {
    let lo=cr_gcm_reduce_lo(l,a,b);
    let hi=cr_gcm_reduce_hi(h,a,b);
    ghost let a1=gcm_spec_xlow(a,b);
    ghost let b1=gcm_spec_xhigh(a,b);
    ghost let a2=gcm_spec_xlow(a1,b1);
    ghost let b2=gcm_spec_xhigh(a1,b1);
    ghost let a3=gcm_spec_xlow(a2,b2);
    ghost let b3=gcm_spec_xhigh(a2,b2);
    ghost let a4=gcm_spec_xlow(a3,b3);
    ghost let b4=gcm_spec_xhigh(a3,b3);
    ghost let a5=gcm_spec_xlow(a4,b4);
    ghost let b5=gcm_spec_xhigh(a4,b4);
    ghost let a6=gcm_spec_xlow(a5,b5);
    ghost let b6=gcm_spec_xhigh(a5,b5);
    ghost let a7=gcm_spec_xlow(a6,b6);
    ghost let b7=gcm_spec_xhigh(a6,b6);
    assert lo==(l^(a^a1^a2^a7));
    assert hi==(h^(b^b1^b2^b7));
    return 0;
}

// Check the result layout and access frame independently of the algebra.
requires writable_bytes(p,32);
reads bytes(p,32);
modifies bytes(p,16);
ensures load64(p)==cr_gcm_reduce_lo(old(load64(p)),old(load64(p+16)),old(load64(p+24)));
ensures load64(p+8)==cr_gcm_reduce_hi(old(load64(p+8)),old(load64(p+16)),old(load64(p+24)));
fn gcm_prove_product_store(p) {return cr_gcm_reduce_product(p);}
