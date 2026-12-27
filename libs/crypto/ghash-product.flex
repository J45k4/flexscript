// Conversion and reduction for a carry-less 128 x 128 bit GHASH product.
// The optional hardware backend supplies the four product words. These
// operations use ordinary Flexscript so the verifier can check them.

// SP 800-38D, section 6.3. The first wire bit is the constant coefficient.
// With little-endian word loads, reverse the bits within each byte.
pure;
fn cr_gcm_reflect(x) {
    x = ((x & 0x5555555555555555) << 1) | ((x >> 1) & 0x5555555555555555);
    x = ((x & 0x3333333333333333) << 2) | ((x >> 2) & 0x3333333333333333);
    return ((x & 0x0f0f0f0f0f0f0f0f) << 4) | ((x >> 4) & 0x0f0f0f0f0f0f0f0f);
}

// Replace x^128 by 1 + x + x^2 + x^7. Each 64-bit limb contributes a
// low word and a spill of at most seven bits into the next word.
pure;
fn cr_gcm_fold(x) {return x ^ (x << 1) ^ (x << 2) ^ (x << 7);}
pure;
fn cr_gcm_spill(x) {return ((x >> 63) & 1) ^ ((x >> 62) & 3) ^ ((x >> 57) & 127);}

// Product words run from the lowest to highest degree. Only the spill
// from the highest word needs a second fold, entirely within word zero.
pure;
fn cr_gcm_reduce_lo(l,a,b) {return l ^ cr_gcm_fold(a) ^ cr_gcm_fold(cr_gcm_spill(b));}
pure;
fn cr_gcm_reduce_hi(h,a,b) {return h ^ cr_gcm_fold(b) ^ cr_gcm_spill(a);}
fn cr_gcm_reduce_product(p) {
    let a = load64(p + 16);
    let b = load64(p + 24);
    let lo = cr_gcm_reduce_lo(load64(p), a, b);
    let hi = cr_gcm_reduce_hi(load64(p + 8), a, b);
    store64(p, lo);
    store64(p + 8, hi);
    return 0;
}
