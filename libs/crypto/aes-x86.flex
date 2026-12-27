// Optional AES-NI and PCLMULQDQ for Linux x86-64 native builds. Same API,
// buffer rules, portable key expansion and authentication order as aes.flex.
// Each operation owns one temporary code page in addition to the portable
// workspace. Only public round counts and fixed offsets enter the code.
// The page is RW while emitting, RX while in use and unmapped on return.
import "aes.flex";
import "ghash-product.flex";
import "../../lib/native.flex";
import "../../lib/lowering.flex";

// Emit 1..8 instruction bytes in the order written, including leading zeros.
fn cr_aes_x86_put(p, opcode, count) {
    while count {
        count = count - 1;
        store8(p, opcode >> (count * 8));
        p = p + 1;
    }
    return p;
}

fn cr_aes_x86_mem(p, opcode, offset) {
    p = cr_aes_x86_put(p, opcode, 4);
    cr_store32le(p, offset);
    return p + 4;
}

// CPUID leaf 1 returns its ECX feature bits in EAX. Preserve RBX.
fn cr_aes_x86_probe(p) {
    p = cr_aes_x86_put(p, 0xf30f1efa, 4);         // endbr64
    p = cr_aes_x86_put(p, 0x53b801000000, 6);     // push rbx, mov eax,1
    p = cr_aes_x86_put(p, 0x31c90fa2, 4);         // xor ecx,ecx, cpuid
    return cr_aes_x86_put(p, 0x89c85bc3, 4);      // mov eax,ecx, pop rbx, ret
}

// SysV AMD64, RDI points to a 304-byte workspace. The first entry
// encrypts zero and J0 together, the second encrypts a single counter.
// XMM0 and XMM1 hold data and XMM2 holds the round key. All three are
// volatile. A 14-round pair takes at most 324 bytes, including return.
fn cr_aes_x86_kernel(p, rounds, pair) {
    p = cr_aes_x86_put(p, 0xf30f1efa, 4);
    if pair {
        p = cr_aes_x86_mem(p, 0xf30f6f87, 240);  // movdqu xmm0,[rdi+240]
        p = cr_aes_x86_mem(p, 0xf30f6f8f, 256);  // movdqu xmm1,[rdi+256]
    } else {
        p = cr_aes_x86_mem(p, 0xf30f6f87, 288);
    }
    let r = 0;
    while r <= rounds {
        p = cr_aes_x86_mem(p, 0xf30f6f97, 16 * r);   // movdqu xmm2,[rdi+16*r]
        if !r {
            p = cr_aes_x86_put(p, 0x660fefc2, 4);     // pxor xmm0,xmm2
            if pair { p = cr_aes_x86_put(p, 0x660fefca, 4); }
        } else if r < rounds {
            p = cr_aes_x86_put(p, 0x660f38dcc2, 5);   // aesenc xmm0,xmm2
            if pair { p = cr_aes_x86_put(p, 0x660f38dcca, 5); }
        } else {
            p = cr_aes_x86_put(p, 0x660f38ddc2, 5);   // aesenclast xmm0,xmm2
            if pair { p = cr_aes_x86_put(p, 0x660f38ddca, 5); }
        }
        r = r + 1;
    }
    if pair {
        p = cr_aes_x86_mem(p, 0xf30f7f87, 240);    // movdqu [rdi+240],xmm0
        p = cr_aes_x86_mem(p, 0xf30f7f8f, 256);    // movdqu [rdi+256],xmm1
    } else {
        p = cr_aes_x86_mem(p, 0xf30f7f87, 288);
    }
    p = cr_aes_x86_put(p, 0x660fefc0660fefc9, 8);  // clear xmm0,xmm1
    p = cr_aes_x86_put(p, 0x660fefd2, 4);          // clear xmm2
    return cr_aes_x86_put(p, 0xb801000000c3, 6);   // mov eax,1, ret
}

// RDI points to w+240. Multiply the reflected accumulator at +32 by H at
// +0 and write all four product words to +32..63. The upper half uses the
// same scratch as a padded final input block, which has already been read.
fn cr_aes_x86_product(p) {
    p = cr_aes_x86_put(p, 0xf30f1efa, 4);          // endbr64
    p = cr_aes_x86_put(p, 0xf30f6f4720, 5);        // movdqu xmm0,[rdi+32]
    p = cr_aes_x86_put(p, 0xf30f6f0f, 4);          // movdqu xmm1,[rdi]
    p = cr_aes_x86_put(p, 0x660f6fd0, 4);          // movdqa xmm2,xmm0
    p = cr_aes_x86_put(p, 0x660f6fd8, 4);          // movdqa xmm3,xmm0
    p = cr_aes_x86_put(p, 0x660f6fe0, 4);          // movdqa xmm4,xmm0
    p = cr_aes_x86_put(p, 0x660f3a44c100, 6);      // pclmulqdq xmm0,xmm1,00
    p = cr_aes_x86_put(p, 0x660f3a44d111, 6);      // pclmulqdq xmm2,xmm1,11
    p = cr_aes_x86_put(p, 0x660f3a44d901, 6);      // pclmulqdq xmm3,xmm1,01
    p = cr_aes_x86_put(p, 0x660f3a44e110, 6);      // pclmulqdq xmm4,xmm1,10
    p = cr_aes_x86_put(p, 0x660fefdc, 4);          // pxor xmm3,xmm4
    p = cr_aes_x86_put(p, 0x660f6fe3, 4);          // movdqa xmm4,xmm3
    p = cr_aes_x86_put(p, 0x660f73fb08, 5);        // pslldq xmm3,8
    p = cr_aes_x86_put(p, 0x660f73dc08, 5);        // psrldq xmm4,8
    p = cr_aes_x86_put(p, 0x660fefc3, 4);          // pxor xmm0,xmm3
    p = cr_aes_x86_put(p, 0x660fefd4, 4);          // pxor xmm2,xmm4
    p = cr_aes_x86_put(p, 0xf30f7f4720, 5);        // movdqu [rdi+32],xmm0
    p = cr_aes_x86_put(p, 0xf30f7f5730, 5);        // movdqu [rdi+48],xmm2
    p = cr_aes_x86_put(p, 0x660fefc0660fefc9, 8);  // clear xmm0,xmm1
    p = cr_aes_x86_put(p, 0x660fefd2660fefdb, 8);  // clear xmm2,xmm3
    p = cr_aes_x86_put(p, 0x660fefe4, 4);          // clear xmm4
    return cr_aes_x86_put(p, 0xb801000000c3, 6);   // mov eax,1, ret
}

fn cr_aes_x86_release(code) {
    syscall(11, code, 4096, 0, 0, 0, 0);
    return 0;
}

fn cr_aes_x86_acquire(rounds, features) {
    if !native_lowering_active() || (rounds != 10 && rounds != 14) { return 0; }
    // Linux ARCH_GET_CPUID. Also fall back when CPUID faulting is enabled
    // for this thread or permission to query it is unavailable.
    if syscall(158, 0x1011, 0, 0, 0, 0, 0) != 1 { return 0; }
    let code = alloc(4096);
    if code <= 0 { return 0; }
    cr_aes_x86_probe(code);
    cr_aes_x86_kernel(code + 32, rounds, 1);
    cr_aes_x86_kernel(code + 512, rounds, 0);
    cr_aes_x86_product(code + 1024);
    if syscall(10, code, 4096, 5, 0, 0, 0) != 0 { return cr_aes_x86_release(code); }
    let bits = native_call1(code, 0);
    if !(bits & 0x02000000) { return cr_aes_x86_release(code); }
    if features { store64(features, bits); }
    return code;
}

// A snapshot for diagnostics only. Every operation checks independently.
fn crypto_aes_gcm_x86_available() {
    let code = cr_aes_x86_acquire(10, 0);
    if !code { return 0; }
    cr_aes_x86_release(code);
    return 1;
}

fn cr_gcm_x86_block(product, w, block) {
    let y = w + 272;
    store64(y, load64(y) ^ cr_gcm_reflect(load64(block)));
    store64(y + 8, load64(y + 8) ^ cr_gcm_reflect(load64(block + 8)));
    native_call1(product, w + 240);
    return cr_gcm_reduce_product(y);
}

fn cr_gcm_x86_hash(product, w, data, n) {
    while n >= 16 {
        cr_gcm_x86_block(product, w, data);
        data = data + 16;
        n = n - 16;
    }
    if n {
        cr_copy(w + 288, data, n);
        cr_fill(w + 288 + n, 0, 16 - n);
        cr_gcm_x86_block(product, w, w + 288);
    }
    return 0;
}

fn cr_gcm_x86_tag(product, w, aad, an, cipher, n) {
    store64(w + 240, cr_gcm_reflect(load64(w + 240)));
    store64(w + 248, cr_gcm_reflect(load64(w + 248)));
    cr_gcm_x86_hash(product, w, aad, an);
    cr_gcm_x86_hash(product, w, cipher, n);
    cr_gcm_length_block(w + 288, an, n);
    cr_gcm_x86_block(product, w, w + 288);
    store64(w + 256, load64(w + 256) ^ cr_gcm_reflect(load64(w + 272)));
    store64(w + 264, load64(w + 264) ^ cr_gcm_reflect(load64(w + 280)));
    return w + 256;
}

// AES-NI and PCLMULQDQ have separate CPUID flags. An AES-only machine
// uses the portable authenticator. Both paths verify before decrypting.
fn cr_aes_gcm_hw(code, product, w, nonce, aad, an, input, n, out, tag, opening) {
    native_call1(code + 32, w);
    if product {
        if opening && !crypto_equal(cr_gcm_x86_tag(product, w, aad, an, input, n), tag, 16) {
            return cr_free(w, 304);
        }
    } else if !cr_gcm_authorize(w, opening, aad, an, input, n, tag) {
        return 0;
    }
    let at = 0;
    while at < n {
        cr_gcm_write_iv(w + 288, nonce, cr_gcm_counter(at));
        native_call1(code + 512, w);
        cr_gcm_xor(w + 288, input + at, n - at, out + at);
        at = at + 16;
    }
    if !product { return cr_gcm_finish(w, opening, aad, an, out, n, tag); }
    if !opening { cr_copy(tag, cr_gcm_x86_tag(product, w, aad, an, out, n), 16); }
    cr_free(w, 304);
    return 1;
}

fn cr_aes_gcm_x86(key, kn, nonce, aad, an, input, n, out, tag, opening) {
    let w = cr_aes_gcm_start(key, kn, nonce, aad, an, input, n, out, tag);
    if !w { return 0; }
    let rounds = cr_aes_rounds(kn);
    let code = cr_aes_x86_acquire(rounds, w + 288);
    if !code { return cr_aes_gcm_portable(w, rounds, nonce, aad, an, input, n, out, tag, opening); }
    let product = 0;
    if load64(w + 288) & 2 { product = code + 1024; }
    let ok = cr_aes_gcm_hw(code, product, w, nonce, aad, an, input, n, out, tag, opening);
    cr_aes_x86_release(code);
    return ok;
}

// Identical to crypto_aes_gcm_seal/open, automatically using portable
// AES whenever native emission or the AES-NI instructions are unavailable.
fn crypto_aes_gcm_seal_x86(key, kn, nonce, aad, an, msg, n, out, tag) {
    return cr_aes_gcm_x86(key, kn, nonce, aad, an, msg, n, out, tag, 0);
}
fn crypto_aes_gcm_open_x86(key, kn, nonce, aad, an, cipher, n, tag, out) {
    return cr_aes_gcm_x86(key, kn, nonce, aad, an, cipher, n, out, tag, 1);
}
