// Pure Flexscript cryptographic and checksum primitives with native x86-64/SSSE3
// kernel acceleration (zero external C library dependencies; full portable fallback).
// SHA-1 (FIPS 180-4), CRC32 (ISO 3309 / zlib), Adler-32 (RFC 1950), and Git OIDs.

import "native_x86.flex";

global g_sha1_w = 0;
global g_crc32_tab = 0;
global g_sha1_desc = 0;
global g_chk_desc = 0;

// ---- SHA-1 ----
// Context layout (128 bytes):
// [0..19]:  h0..h4 packed as 5 x u32 little-endian (matches k_sha1_blocks directly!)
// [24]:     total_bytes (u64)
// [32]:     buf_len (0..63)
// [40..103]: 64-byte partial block

fn g_rol32(x, n) {
    let v = x & 0xffffffff;
    return ((v << n) | (v >> (32 - n))) & 0xffffffff;
}

fn g_sha1_compress_scalar(ctx, blk) {
    if !g_sha1_w { g_sha1_w = g_alloc(640); }
    let w = g_sha1_w;
    let i = 0;
    while i < 16 {
        store64(w + i * 8, g_be32(blk + i * 4) & 0xffffffff);
        i = i + 1;
    }
    while i < 80 {
        let t = load64(w + (i - 3) * 8) ^ load64(w + (i - 8) * 8) ^ load64(w + (i - 14) * 8) ^ load64(w + (i - 16) * 8);
        store64(w + i * 8, g_rol32(t, 1));
        i = i + 1;
    }

    let a = g_le32(ctx) & 0xffffffff;
    let b = g_le32(ctx + 4) & 0xffffffff;
    let c = g_le32(ctx + 8) & 0xffffffff;
    let d = g_le32(ctx + 12) & 0xffffffff;
    let e = g_le32(ctx + 16) & 0xffffffff;

    i = 0;
    while i < 80 {
        let f = 0;
        let k = 0;
        if i < 20 {
            f = (b & c) | ((~b & 0xffffffff) & d);
            k = 0x5a827999;
        } else if i < 40 {
            f = b ^ c ^ d;
            k = 0x6ed9eba1;
        } else if i < 60 {
            f = (b & c) | (b & d) | (c & d);
            k = 0x8f1bbcdc;
        } else {
            f = b ^ c ^ d;
            k = 0xca62c1d6;
        }
        let tmp = (g_rol32(a, 5) + f + e + k + load64(w + i * 8)) & 0xffffffff;
        e = d;
        d = c;
        c = g_rol32(b, 30);
        b = a;
        a = tmp;
        i = i + 1;
    }

    g_put_le32(ctx, (g_le32(ctx) + a) & 0xffffffff);
    g_put_le32(ctx + 4, (g_le32(ctx + 4) + b) & 0xffffffff);
    g_put_le32(ctx + 8, (g_le32(ctx + 8) + c) & 0xffffffff);
    g_put_le32(ctx + 12, (g_le32(ctx + 12) + d) & 0xffffffff);
    g_put_le32(ctx + 16, (g_le32(ctx + 16) + e) & 0xffffffff);
    return 0;
}

fn g_sha1_blocks(ctx, data, nblocks) {
    if nblocks <= 0 { return 0; }
    if gn_init() {
        if !g_sha1_desc { g_sha1_desc = g_alloc(32); }
        store64(g_sha1_desc, ctx);
        store64(g_sha1_desc + 8, data);
        store64(g_sha1_desc + 16, nblocks);
        native_call1(gn_k_sha1_blocks, g_sha1_desc);
        return 0;
    }
    let i = 0;
    while i < nblocks {
        g_sha1_compress_scalar(ctx, data + i * 64);
        i = i + 1;
    }
    return 0;
}

fn g_sha1_init(ctx) {
    g_put_le32(ctx, 0x67452301);
    g_put_le32(ctx + 4, 0xefcdab89);
    g_put_le32(ctx + 8, 0x98badcfe);
    g_put_le32(ctx + 12, 0x10325476);
    g_put_le32(ctx + 16, 0xc3d2e1f0);
    store64(ctx + 24, 0);
    store64(ctx + 32, 0);
    return ctx;
}

fn g_sha1_update(ctx, data, len) {
    if len <= 0 { return 0; }
    let total = load64(ctx + 24) + len;
    store64(ctx + 24, total);
    let blen = load64(ctx + 32);
    let off = 0;

    if blen > 0 {
        let take = 64 - blen;
        if take > len { take = len; }
        g_memcpy(ctx + 40 + blen, data, take);
        blen = blen + take;
        off = off + take;
        if blen == 64 {
            g_sha1_blocks(ctx, ctx + 40, 1);
            blen = 0;
        }
    }

    let full = (len - off) >> 6;
    if full > 0 {
        g_sha1_blocks(ctx, data + off, full);
        off = off + (full << 6);
    }

    if off < len {
        let rem = len - off;
        g_memcpy(ctx + 40, data + off, rem);
        blen = rem;
    }
    store64(ctx + 32, blen);
    return 0;
}

fn g_sha1_final(ctx, out20) {
    let total_bits = load64(ctx + 24) * 8;
    let blen = load64(ctx + 32);
    store8(ctx + 40 + blen, 128);
    blen = blen + 1;

    if blen > 56 {
        g_memset(ctx + 40 + blen, 0, 64 - blen);
        g_sha1_blocks(ctx, ctx + 40, 1);
        blen = 0;
    }
    g_memset(ctx + 40 + blen, 0, 56 - blen);
    g_put_be64(ctx + 40 + 56, total_bits);
    g_sha1_blocks(ctx, ctx + 40, 1);

    g_put_be32(out20, g_le32(ctx));
    g_put_be32(out20 + 4, g_le32(ctx + 4));
    g_put_be32(out20 + 8, g_le32(ctx + 8));
    g_put_be32(out20 + 12, g_le32(ctx + 12));
    g_put_be32(out20 + 16, g_le32(ctx + 16));
    return out20;
}

fn g_sha1(data, len, out20) {
    let ctx = g_alloc(128);
    g_sha1_init(ctx);
    g_sha1_update(ctx, data, len);
    g_sha1_final(ctx, out20);
    return out20;
}

// ---- CRC32 (ISO 3309 / zlib) ----

fn g_crc32_init() {
    if g_crc32_tab { return 0; }
    g_crc32_tab = g_alloc(256 * 8);
    let i = 0;
    while i < 256 {
        let c = i;
        let k = 0;
        while k < 8 {
            if c & 1 { c = 0xedb88320 ^ ((c & 0xffffffff) >> 1); }
            else { c = (c & 0xffffffff) >> 1; }
            k = k + 1;
        }
        store64(g_crc32_tab + i * 8, c & 0xffffffff);
        i = i + 1;
    }
    return 0;
}

fn g_crc32_update(crc, data, len) {
    if len <= 0 { return crc & 0xffffffff; }
    if len >= 16 && gn_init() {
        if !g_chk_desc { g_chk_desc = g_alloc(32); }
        store64(g_chk_desc, crc & 0xffffffff);
        store64(g_chk_desc + 8, data);
        store64(g_chk_desc + 16, len);
        store64(g_chk_desc + 24, gn_init_crc_tab8());
        return native_call1(gn_k_crc32_sb8, g_chk_desc) & 0xffffffff;
    }
    g_crc32_init();
    let c = (crc ^ 0xffffffff) & 0xffffffff;
    let i = 0;
    while i < len {
        let idx = (c ^ load8(data + i)) & 255;
        c = load64(g_crc32_tab + idx * 8) ^ (c >> 8);
        i = i + 1;
    }
    return (c ^ 0xffffffff) & 0xffffffff;
}

fn g_crc32(data, len) {
    return g_crc32_update(0, data, len);
}

// ---- Adler-32 (RFC 1950) ----

fn g_adler32_update(adler, data, len) {
    if len <= 0 { return adler & 0xffffffff; }
    if len >= 16 && gn_init() {
        if !g_chk_desc { g_chk_desc = g_alloc(32); }
        store64(g_chk_desc, adler & 0xffffffff);
        store64(g_chk_desc + 8, data);
        store64(g_chk_desc + 16, len);
        return native_call1(gn_k_adler32, g_chk_desc) & 0xffffffff;
    }
    let s1 = adler & 65535;
    let s2 = (adler >> 16) & 65535;
    let off = 0;
    while off < len {
        let chunk = len - off;
        if chunk > 5552 { chunk = 5552; }
        let end = off + chunk;
        while off < end {
            s1 = s1 + load8(data + off);
            s2 = s2 + s1;
            off = off + 1;
        }
        s1 = s1 % 65521;
        s2 = s2 % 65521;
    }
    return ((s2 << 16) | s1) & 0xffffffff;
}

fn g_adler32(data, len) {
    return g_adler32_update(1, data, len);
}

// ---- Git OID (20-byte raw SHA-1 / 40-char lowercase hex) ----

fn g_oid_to_hex(raw20, hex41) {
    let hex = "0123456789abcdef";
    let i = 0;
    while i < 20 {
        let b = load8(raw20 + i);
        store8(hex41 + i * 2, load8(hex + ((b >> 4) & 15)));
        store8(hex41 + i * 2 + 1, load8(hex + (b & 15)));
        i = i + 1;
    }
    store8(hex41 + 40, 0);
    return hex41;
}

fn g_oid_hex_alloc(raw20) {
    let h = g_alloc(48);
    return g_oid_to_hex(raw20, h);
}

fn g_hex_to_oid(hex, raw20) {
    if !hex { return 0; }
    let i = 0;
    while i < 20 {
        let hi = g_hex_val(load8(hex + i * 2));
        let lo = g_hex_val(load8(hex + i * 2 + 1));
        if hi < 0 || lo < 0 { return 0; }
        store8(raw20 + i, (hi << 4) | lo);
        i = i + 1;
    }
    return 1;
}

fn g_is_hex40(s) {
    if !s { return 0; }
    let i = 0;
    while i < 40 {
        if g_hex_val(load8(s + i)) < 0 { return 0; }
        i = i + 1;
    }
    return load8(s + 40) == 0;
}

fn g_oid_eq(a, b) {
    return load64(a) == load64(b) && load64(a + 8) == load64(b + 8) && g_le32(a + 16) == g_le32(b + 16);
}

fn g_oid_cmp(a, b) {
    return g_memcmp(a, b, 20);
}

fn g_oid_copy(dst, src) {
    store64(dst, load64(src));
    store64(dst + 8, load64(src + 8));
    g_put_le32(dst + 16, g_le32(src + 16));
    return dst;
}

fn g_oid_zero(dst) {
    store64(dst, 0);
    store64(dst + 8, 0);
    g_put_le32(dst + 16, 0);
    return dst;
}

fn g_oid_is_zero(raw20) {
    return load64(raw20) == 0 && load64(raw20 + 8) == 0 && g_le32(raw20 + 16) == 0;
}

fn g_oid_hash_object(type_str, data, len, out20) {
    let hdr = g_strjoin3(type_str, " ", g_i64_to_str(len));
    let hlen = g_strlen(hdr);
    let ctx = g_alloc(128);
    g_sha1_init(ctx);
    g_sha1_update(ctx, hdr, hlen + 1);
    if len > 0 { g_sha1_update(ctx, data, len); }
    g_sha1_final(ctx, out20);
    return out20;
}
