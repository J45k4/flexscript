// AES-128/256-GCM (FIPS 197 and NIST SP 800-38D) with a 96-bit nonce
// and detached 128-bit tag. Callers must never reuse a nonce with a key.
// No secret-indexed tables. Loop bounds and branches in AES and GHASH
// depend on public parameters only. Authentication checks the entire tag.
import "common.flex";
import "aes-core.flex";

// Each operation owns 304 zeroed bytes. Offsets 0..239 hold the round
// keys, 240..255 H, 256..271 J0 then its encryption and finally the tag,
// 272..287 the GHASH accumulator, 288..303 a temporary block. These bytes
// are wiped and freed on all exits, including failed authentication.

fn cr_aes_rounds(kn) {
    return 6 + (kn >> 2);
}

// The key schedule uses little-endian words so a bytewise RotWord is a
// right rotation and Rcon goes into the low byte. rk needs 240 bytes.
fn cr_aes_expand(rk, key, kn) {
    cr_copy(rk, key, kn);
    let end = (cr_aes_rounds(kn) + 1) * 16;
    let rcon = 1;
    let i = kn;
    while i < end {
        let t = cr_load32le(rk + i - 4);
        let pos = i & (kn - 1);
        if !pos {
            t = cr_aes_sub(cr_rotr32(t, 8)) ^ rcon;
            rcon = cr_aes_xtime(rcon);
        } else if pos == 16 {
            // Only a 256-bit key can have this offset.
            t = cr_aes_sub(t);
        }
        cr_store32le(rk + i, cr_load32le(rk + i - kn) ^ t);
        i = i + 4;
    }
    return 0;
}

// Encrypt one 16-byte block in place using 10 or 14 rounds.
fn cr_aes_encrypt(rk, rounds, block) {
    let lo = load64(block) ^ load64(rk);
    let hi = load64(block + 8) ^ load64(rk + 8);
    let r = 1;
    while r <= rounds {
        let a = cr_aes_sub(lo);
        let b = cr_aes_sub(hi);
        lo = cr_aes_shift_rows(a, b);
        hi = cr_aes_shift_rows(b, a);
        if r < rounds {
            lo = cr_aes_mix(lo);
            hi = cr_aes_mix(hi);
        }
        lo = lo ^ load64(rk + 16 * r);
        hi = hi ^ load64(rk + 16 * r + 8);
        r = r + 1;
    }
    store64(block, lo);
    store64(block + 8, hi);
    return 0;
}

// Y <- (Y XOR block) * H. H and Y are stored as pairs of numeric words
// with the high half first. Blocks are always exactly 16 wire bytes.
fn cr_gcm_block(w, block) {
    let xh = load64(w + 272) ^ cr_load64be(block);
    let xl = load64(w + 280) ^ cr_load64be(block + 8);
    let vh = load64(w + 240);
    let vl = load64(w + 248);
    let zh = 0;
    let zl = 0;
    let i = 0;
    while i < 128 {
        zh = cr_gcm_accumulate(zh, vh, xh);
        zl = cr_gcm_accumulate(zl, vl, xh);
        xh = (xh << 1) | ((xl >> 63) & 1);
        xl = xl << 1;
        let next = cr_gcm_step_hi(vh, vl);
        vl = cr_gcm_step_lo(vh, vl);
        vh = next;
        i = i + 1;
    }
    store64(w + 272, zh);
    store64(w + 280, zl);
    return 0;
}

// Each of the AAD and ciphertext is padded separately to a block boundary.
fn cr_gcm_hash(w, data, n) {
    while n >= 16 {
        cr_gcm_block(w, data);
        data = data + 16;
        n = n - 16;
    }
    if n {
        cr_copy(w + 288, data, n);
        cr_fill(w + 288 + n, 0, 16 - n);
        cr_gcm_block(w, w + 288);
    }
    return 0;
}

fn cr_gcm_length_block(dst, an, n) {
    cr_store64be(dst, an << 3);
    cr_store64be(dst + 8, n << 3);
    return 0;
}

fn cr_gcm_tag(w, aad, an, cipher, n) {
    cr_gcm_hash(w, aad, an);
    cr_gcm_hash(w, cipher, n);
    cr_gcm_length_block(w + 288, an, n);
    cr_gcm_block(w, w + 288);
    cr_store64be(w + 256, cr_load64be(w + 256) ^ load64(w + 272));
    cr_store64be(w + 264, cr_load64be(w + 264) ^ load64(w + 280));
    return w + 256;
}

fn cr_aes_gcm_valid(key, kn, nonce, aad, an, input, n, out, tag) {
    if !cr_gcm_lengths(kn, an, n) || !cr_span(key, kn) || !cr_span(nonce, 12)
       || !cr_span(aad, an) || !cr_span(input, n) || !cr_span(out, n)
       || !cr_span(tag, 16) { return 0; }
    if input != out && cr_overlap(input, n, out, n) { return 0; }
    if cr_overlap(out, n, key, kn) || cr_overlap(out, n, nonce, 12)
       || cr_overlap(out, n, aad, an) || cr_overlap(out, n, tag, 16) { return 0; }
    return !cr_overlap(tag, 16, key, kn) && !cr_overlap(tag, 16, nonce, 12)
        && !cr_overlap(tag, 16, aad, an) && !cr_overlap(tag, 16, input, n);
}

// Construct J0 and each payload counter with exactly 12 bytes of nonce.
fn cr_gcm_write_iv(dst, nonce, count) {
    store64(dst, load64(nonce));
    cr_store32le(dst + 8, cr_load32le(nonce + 8));
    cr_store32be(dst + 12, count);
    return 0;
}

// Prepare the two initial AES inputs, zero and J0 = nonce || 00000001.
// Both backends encrypt these in place before calling cr_gcm_authorize.
fn cr_aes_gcm_start(key, kn, nonce, aad, an, input, n, out, tag) {
    if !cr_aes_gcm_valid(key, kn, nonce, aad, an, input, n, out, tag) { return 0; }
    let w = cr_alloc(304);
    if !w { return 0; }
    cr_aes_expand(w, key, kn);
    cr_gcm_write_iv(w + 256, nonce, 1);
    return w;
}

// No writes to the caller's buffers until this succeeds. A failed open
// consumes the workspace and never reaches the counter-mode operation.
fn cr_gcm_authorize(w, opening, aad, an, input, n, tag) {
    store64(w + 240, cr_load64be(w + 240));
    store64(w + 248, cr_load64be(w + 248));
    if opening && !crypto_equal(cr_gcm_tag(w, aad, an, input, n), tag, 16) {
        return cr_free(w, 304);
    }
    return 1;
}

fn cr_gcm_finish(w, opening, aad, an, out, n, tag) {
    if !opening { cr_copy(tag, cr_gcm_tag(w, aad, an, out, n), 16); }
    cr_free(w, 304);
    return 1;
}

// XOR a full block or the last partial block without reading any padding.
fn cr_gcm_xor(stream, input, n, out) {
    if n >= 16 {
        let lo = load64(input) ^ load64(stream);
        let hi = load64(input + 8) ^ load64(stream + 8);
        store64(out, lo);
        store64(out + 8, hi);
    } else {
        let i = 0;
        while i < n {
            store8(out + i, load8(input + i) ^ load8(stream + i));
            i = i + 1;
        }
    }
    return 0;
}

fn cr_aes_gcm_portable(w, rounds, nonce, aad, an, input, n, out, tag, opening) {
    cr_aes_encrypt(w, rounds, w + 240);
    cr_aes_encrypt(w, rounds, w + 256);
    if !cr_gcm_authorize(w, opening, aad, an, input, n, tag) { return 0; }
    let at = 0;
    while at < n {
        cr_gcm_write_iv(w + 288, nonce, cr_gcm_counter(at));
        cr_aes_encrypt(w, rounds, w + 288);
        cr_gcm_xor(w + 288, input + at, n - at, out + at);
        at = at + 16;
    }
    return cr_gcm_finish(w, opening, aad, an, out, n, tag);
}

// Both APIs take a 16- or 32-byte key, 12-byte nonce, an bytes of AAD,
// n bytes of input and output and a detached 16-byte tag. The caller owns
// all buffers. Input and output may be identical or disjoint. The output
// must be separate from key, nonce and AAD. Keep tag separate from all
// buffers. Empty AAD and payloads allow null pointers. Return 1 on success,
// 0 on error without modifying output or tag.
fn crypto_aes_gcm_seal(key, kn, nonce, aad, an, msg, n, out, tag) {
    let w = cr_aes_gcm_start(key, kn, nonce, aad, an, msg, n, out, tag);
    if !w { return 0; }
    return cr_aes_gcm_portable(w, cr_aes_rounds(kn), nonce, aad, an, msg, n, out, tag, 0);
}

// Verify the tag before writing even the first byte of plaintext.
fn crypto_aes_gcm_open(key, kn, nonce, aad, an, cipher, n, tag, out) {
    let w = cr_aes_gcm_start(key, kn, nonce, aad, an, cipher, n, out, tag);
    if !w { return 0; }
    return cr_aes_gcm_portable(w, cr_aes_rounds(kn), nonce, aad, an, cipher, n, out, tag, 1);
}
