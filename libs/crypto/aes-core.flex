// Word operations used by AES-GCM. This module has no target lowerings so
// the proof checker can analyze the same functions as the native builds.
// AES packs eight independent bytes into a word, low addresses first.

// Multiply each byte by x modulo x^8 + x^4 + x^3 + x + 1 (FIPS 197).
fn cr_aes_xtime(x) {
    let high = (x >> 7) & 0x0101010101010101;
    let reduction = high ^ (high << 1) ^ (high << 3) ^ (high << 4);
    return ((x & 0x7f7f7f7f7f7f7f7f) << 1) ^ reduction;
}

// Spread each byte's low bit into a full mask without cross-byte carries.
fn cr_aes_select(x, bits) {
    let mask = bits & 0x0101010101010101;
    mask = mask | (mask << 1);
    mask = mask | (mask << 2);
    return x & (mask | (mask << 4));
}

fn cr_aes_mul(x, y) {
    let r = cr_aes_select(x, y);
    x = cr_aes_xtime(x);
    r = r ^ cr_aes_select(x, y >> 1);
    x = cr_aes_xtime(x);
    r = r ^ cr_aes_select(x, y >> 2);
    x = cr_aes_xtime(x);
    r = r ^ cr_aes_select(x, y >> 3);
    x = cr_aes_xtime(x);
    r = r ^ cr_aes_select(x, y >> 4);
    x = cr_aes_xtime(x);
    r = r ^ cr_aes_select(x, y >> 5);
    x = cr_aes_xtime(x);
    r = r ^ cr_aes_select(x, y >> 6);
    x = cr_aes_xtime(x);
    return r ^ cr_aes_select(x, y >> 7);
}

// Squaring is linear over GF(2). The reduced squares of the eight basis
// elements are 01 04 10 40 1b 6c ab 9a. Group their bits by shift distance.
fn cr_aes_square(x) {
    return ((x >> 6) & 0x0303030303030303) ^ ((x >> 5) & 0x0202020202020202)
         ^ ((x >> 4) & 0x0909090909090909) ^ ((x >> 3) & 0x1e1e1e1e1e1e1e1e)
         ^ ((x >> 2) & 0x0808080808080808) ^ ((x >> 1) & 0x2828282828282828)
         ^ (x & 0xb1b1b1b1b1b1b1b1) ^ ((x << 1) & 0xc4c4c4c4c4c4c4c4)
         ^ ((x << 2) & 0x1010101010101010) ^ ((x << 3) & 0x4040404040404040);
}

// x^254 is the field inverse for nonzero x and maps zero to zero.
fn cr_aes_sub(x) {
    let x2 = cr_aes_square(x);
    let x3 = cr_aes_mul(x2, x);
    let x12 = cr_aes_square(cr_aes_square(x3));
    let x15 = cr_aes_mul(x12, x3);
    let x60 = cr_aes_square(cr_aes_square(x15));
    let x240 = cr_aes_square(cr_aes_square(x60));
    return cr_aes_affine(cr_aes_mul(cr_aes_mul(x240, x12), x2));
}

// Affine map y XOR rotl(y,1) XOR ... XOR rotl(y,4) XOR 63 in each byte.
fn cr_aes_affine(y) {
    return y ^ 0x6363636363636363
         ^ ((y << 1) & 0xfefefefefefefefe) ^ ((y >> 7) & 0x0101010101010101)
         ^ ((y << 2) & 0xfcfcfcfcfcfcfcfc) ^ ((y >> 6) & 0x0303030303030303)
         ^ ((y << 3) & 0xf8f8f8f8f8f8f8f8) ^ ((y >> 5) & 0x0707070707070707)
         ^ ((y << 4) & 0xf0f0f0f0f0f0f0f0) ^ ((y >> 4) & 0x0f0f0f0f0f0f0f0f);
}

// ShiftRows for the first two columns. Swapping the arguments yields the
// other two columns. The even rows stay in their column within each word.
fn cr_aes_shift_rows(a, b) {
    let even = (a & 0x000000ff000000ff) | (b & 0x00ff000000ff0000);
    let odd = (a & 0x0000ff00ff000000) | (b & 0xff0000000000ff00);
    return even | (odd << 32) | ((odd >> 32) & 0xffffffff);
}

// MixColumns on two columns. For a,b,c,d, the first row is
// b XOR c XOR d XOR xtime(a XOR b), then cyclically rotate the inputs.
fn cr_aes_mix(x) {
    let next = ((x >> 8) & 0x00ffffff00ffffff) | ((x << 24) & 0xff000000ff000000);
    let pair = x ^ next;
    let other = ((pair >> 16) & 0x0000ffff0000ffff) | ((pair << 16) & 0xffff0000ffff0000);
    return next ^ other ^ cr_aes_xtime(pair);
}

// SP 800-38D, Algorithm 1. GHASH represents the constant coefficient as
// the most significant bit. The multiplier is two big-endian word values.
fn cr_gcm_step_hi(hi, lo) {
    return ((hi >> 1) & 0x7fffffffffffffff) ^ (-(lo & 1) & 0xe100000000000000);
}
fn cr_gcm_step_lo(hi, lo) {
    return (hi << 63) | ((lo >> 1) & 0x7fffffffffffffff);
}
fn cr_gcm_accumulate(z, v, bits) {
    return z ^ (v & (bits >> 63));
}

// Byte lengths from SP 800-38D section 5.2.1.1. At most 2^32-2 data
// blocks follow J0 and AAD must fit its unsigned 64-bit bit count.
fn cr_gcm_lengths(kn, an, n) {
    return (kn == 16 || kn == 32) && an >= 0 && an <= 0x1fffffffffffffff
        && n >= 0 && n <= 0xfffffffe0;
}
fn cr_gcm_counter(offset) {
    return 2 + (offset >> 4);
}
