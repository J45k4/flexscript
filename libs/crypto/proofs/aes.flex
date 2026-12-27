// Verify the production word operations and GCM input checks. These roots
// do not model emitted machine code or establish a timing guarantee.
import "../aes.flex";

// Scalar FIPS 197 byte operations, independent of the packed implementation.
spec fn aes_spec_double(x) {
    let d = (x & 255) << 1;
    if d >= 256 { return d ^ 0x11b; }
    return d;
}

spec fn aes_spec_select(x, y) {
    if y & 1 { return x & 255; }
    return 0;
}

// For *arbitrary* packed words, including bit 63, all eight byte results
// agree with separate byte operations. Neither carries nor sign extension
// may affect an adjacent lane.
reads nothing;
modifies nothing;
ensures forall i in 0..8: ((result >> (8*i)) & 255) == aes_spec_double(x >> (8*i));
fn aes_prove_xtime(x) { return cr_aes_xtime(x); }

reads nothing;
modifies nothing;
ensures forall i in 0..8: ((result >> (8*i)) & 255) == aes_spec_select(x >> (8*i), y >> (8*i));
fn aes_prove_select(x, y) { return cr_aes_select(x, y); }

// Coefficients of y independently select x, x*z, ..., x*z^7 in the
// FIPS 197 byte field. z denotes the indeterminate of the polynomial.
spec fn aes_spec_next(x) {
    let c = (x >> 7) & 1;
    return ((x & 127) << 1) ^ c ^ (c << 1) ^ (c << 3) ^ (c << 4);
}
ensures aes_spec_next(x) == aes_spec_double(x);
lemma fn aes_prove_next(x) {}

spec fn aes_spec_product(x, y) {
    let b = aes_spec_next(x);
    let c = aes_spec_next(b);
    let d = aes_spec_next(c);
    let e = aes_spec_next(d);
    let f = aes_spec_next(e);
    let g = aes_spec_next(f);
    let h = aes_spec_next(g);
    return aes_spec_select(x, y) ^ aes_spec_select(b, y >> 1)
         ^ aes_spec_select(c, y >> 2) ^ aes_spec_select(d, y >> 3)
         ^ aes_spec_select(e, y >> 4) ^ aes_spec_select(f, y >> 5)
         ^ aes_spec_select(g, y >> 6) ^ aes_spec_select(h, y >> 7);
}
reads nothing;
modifies nothing;
ensures forall i in 0..8: ((result >> (8*i)) & 255) == aes_spec_product(x >> (8*i), y >> (8*i));
fn aes_prove_product(x, y) { return cr_aes_mul(x, y); }

// In characteristic two, polynomial squaring just doubles the exponents.
// Reduce the resulting polynomial by long division, high term first.
spec fn aes_spec_square(x) {
    let r = (x & 1) | ((x & 2) << 1) | ((x & 4) << 2) | ((x & 8) << 3)
          | ((x & 16) << 4) | ((x & 32) << 5) | ((x & 64) << 6) | ((x & 128) << 7);
    if r & 0x4000 { r = r ^ (0x11b << 6); }
    if r & 0x2000 { r = r ^ (0x11b << 5); }
    if r & 0x1000 { r = r ^ (0x11b << 4); }
    if r & 0x0800 { r = r ^ (0x11b << 3); }
    if r & 0x0400 { r = r ^ (0x11b << 2); }
    if r & 0x0200 { r = r ^ (0x11b << 1); }
    if r & 0x0100 { r = r ^ 0x11b; }
    return r;
}

reads nothing;
modifies nothing;
ensures forall i in 0..8: ((result >> (8*i)) & 255) == aes_spec_square(x >> (8*i));
fn aes_prove_square(x) { return cr_aes_square(x); }

// FIPS 197 eq. (5.3) on each eight-bit field inverse.
spec fn aes_spec_affine(x) {
    let v = x & 255;
    return (0x63 ^ v ^ (v << 1) ^ (v >> 7) ^ (v << 2) ^ (v >> 6)
            ^ (v << 3) ^ (v >> 5) ^ (v << 4) ^ (v >> 4)) & 255;
}
reads nothing;
modifies nothing;
ensures forall i in 0..8: ((result >> (8*i)) & 255) == aes_spec_affine(x >> (8*i));
fn aes_prove_affine(x) { return cr_aes_affine(x); }

// The low two columns after ShiftRows use original bytes 0,5,10,15,4,9,14,3.
// The implementation uses this same operation on (b,a) for the other two.
reads nothing;
modifies nothing;
ensures (result & 255) == (a & 255);
ensures ((result >> 8) & 255) == ((a >> 40) & 255);
ensures ((result >> 16) & 255) == ((b >> 16) & 255);
ensures ((result >> 24) & 255) == ((b >> 56) & 255);
ensures ((result >> 32) & 255) == ((a >> 32) & 255);
ensures ((result >> 40) & 255) == ((b >> 8) & 255);
ensures ((result >> 48) & 255) == ((b >> 48) & 255);
ensures ((result >> 56) & 255) == ((a >> 24) & 255);
fn aes_prove_shift_rows(a, b) { return cr_aes_shift_rows(a, b); }

// Multiply a column by the FIPS 197 matrix, row by row.
spec fn aes_spec_row(a, b, c, d) {
    return aes_spec_double(a) ^ aes_spec_double(b) ^ ((b ^ c ^ d) & 255);
}
reads nothing;
modifies nothing;
ensures (result & 255) == aes_spec_row(x, x >> 8, x >> 16, x >> 24);
ensures ((result >> 8) & 255) == aes_spec_row(x >> 8, x >> 16, x >> 24, x);
ensures ((result >> 16) & 255) == aes_spec_row(x >> 16, x >> 24, x, x >> 8);
ensures ((result >> 24) & 255) == aes_spec_row(x >> 24, x, x >> 8, x >> 16);
ensures ((result >> 32) & 255) == aes_spec_row(x >> 32, x >> 40, x >> 48, x >> 56);
ensures ((result >> 40) & 255) == aes_spec_row(x >> 40, x >> 48, x >> 56, x >> 32);
ensures ((result >> 48) & 255) == aes_spec_row(x >> 48, x >> 56, x >> 32, x >> 40);
ensures ((result >> 56) & 255) == aes_spec_row(x >> 56, x >> 32, x >> 40, x >> 48);
fn aes_prove_mix(x) { return cr_aes_mix(x); }

// SP 800-38D Algorithm 1, each 128-bit multiplier update and masked
// accumulation. The shift crosses the word boundary and the low bit
// selects reduction by R = 11100001 || 0^120.
reads nothing;
modifies nothing;
ensures (lo & 1) || result == cr_shr64(hi, 1);
ensures !(lo & 1) || result == (cr_shr64(hi, 1) ^ 0xe100000000000000);
fn aes_prove_step_hi(hi, lo) { return cr_gcm_step_hi(hi, lo); }

reads nothing;
modifies nothing;
ensures (result << 1) == (lo & ~1);
ensures cr_shr64(result, 63) == (hi & 1);
fn aes_prove_step_lo(hi, lo) { return cr_gcm_step_lo(hi, lo); }

reads nothing;
modifies nothing;
ensures bits < 0 || result == z;
ensures bits >= 0 || result == (z ^ v);
fn aes_prove_accumulate(z, v, bits) { return cr_gcm_accumulate(z, v, bits); }

// Relate byte limits to the unsigned bit lengths and last usable counter.
reads nothing;
modifies nothing;
ensures result == ((kn == 16 || kn == 32) && (an >> 61) == 0
    && n >= 0 && (n == 0 || 2 + ((n - 1) >> 4) <= 0xffffffff));
ensures !result || (cr_shr64(an << 3, 3) == an && cr_shr64(n << 3, 3) == n);
fn aes_prove_lengths(kn, an, n) { return cr_gcm_lengths(kn, an, n); }

requires at >= 0 && at < n && n <= 0xfffffffe0;
reads nothing;
modifies nothing;
ensures result >= 2 && result <= 0xffffffff;
ensures result == 2 + (at / 16);
fn aes_prove_counter(n, at) {
    let ctr = cr_gcm_counter(at);
    let next = cr_gcm_counter(at + 16);
    assert next == ctr + 1;
    assert at + 16 >= n || next <= 0xffffffff;
    return ctr;
}

// Exactly 12 bytes of nonce followed by a big-endian counter, for both
// the initial tag mask and every payload block.
requires readable_bytes(nonce, 12) && writable_bytes(dst, 16);
requires disjoint_bytes(nonce, 12, dst, 16);
requires count >= 1 && count <= 0xffffffff;
reads bytes(nonce, 12), bytes(dst, 16);
modifies bytes(dst, 16);
ensures forall i in 0..12: load8(dst + i) == old(load8(nonce + i));
ensures forall i in 0..4: load8(dst + 12 + i) == ((count >> (24 - 8*i)) & 255);
fn aes_prove_iv(dst, nonce, count) {
    return cr_gcm_write_iv(dst, nonce, count);
}

requires writable_bytes(dst, 16);
requires an >= 0 && an <= 0x1fffffffffffffff && n >= 0 && n <= 0xfffffffe0;
reads bytes(dst, 16);
modifies bytes(dst, 16);
ensures forall i in 0..8: load8(dst + i) == (((an << 3) >> (56 - 8*i)) & 255);
ensures forall i in 0..8: load8(dst + 8 + i) == (((n << 3) >> (56 - 8*i)) & 255);
fn aes_prove_length_block(dst, an, n) {
    return cr_gcm_length_block(dst, an, n);
}

requires readable_bytes(stream, 16) && readable_bytes(input, 16) && writable_bytes(out, 16);
reads bytes(stream, 16), bytes(input, 16), bytes(out, 16);
modifies bytes(out, 16);
ensures load64(out) == old(load64(input) ^ load64(stream));
ensures load64(out + 8) == old(load64(input + 8) ^ load64(stream + 8));
fn aes_prove_full_xor(stream, input, out) {
    return cr_gcm_xor(stream, input, 16, out);
}

// Acceptance implies all required separations, even for zero lengths.
// The inequalities prove address geometry only. The caller owns storage.
reads nothing;
modifies nothing;
ensures !result || n == 0 || input == out || out + n <= input || input + n <= out;
ensures !result || n == 0 || out + n <= tag || tag + 16 <= out;
ensures !result || n == 0 || out + n <= key || key + kn <= out;
ensures !result || n == 0 || out + n <= nonce || nonce + 12 <= out;
ensures !result || n == 0 || an == 0 || out + n <= aad || aad + an <= out;
ensures !result || tag + 16 <= key || key + kn <= tag;
ensures !result || tag + 16 <= nonce || nonce + 12 <= tag;
ensures !result || an == 0 || tag + 16 <= aad || aad + an <= tag;
ensures !result || n == 0 || tag + 16 <= input || input + n <= tag;
fn aes_prove_separation(key, kn, nonce, aad, an, input, n, out, tag) {
    return cr_aes_gcm_valid(key, kn, nonce, aad, an, input, n, out, tag);
}
