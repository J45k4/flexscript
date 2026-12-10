// Pure Flexscript RFC 1950 (zlib) + RFC 1951 (DEFLATE) codec with native x86-64
// inner-loop acceleration and zero external C/zlib dependencies.

import "hash.flex";

global gz_tables_ready = 0;
global gz_len_base = 0;
global gz_len_extra = 0;
global gz_dist_base = 0;
global gz_dist_extra = 0;
global gz_clen_order = 0;
global gz_fixed_lit = 0;
global gz_fixed_dist = 0;
global gz_fixed_lit_enc = 0;
global gz_rev5 = 0;
global gz_rev9 = 0;
global gz_inf_scratch = 0;
global gz_inf_desc = 0;
global gz_inf_tabs = 0;
global gz_defl_htab = 0;
global gz_defl_desc = 0;
global gz_huff_tmp = 0;

fn gz_bitrev(v, bits) {
    let r = 0;
    let i = 0;
    while i < bits {
        r = (r << 1) | (v & 1);
        v = v >> 1;
        i = i + 1;
    }
    return r;
}

// Huffman table layout (6800 bytes):
// [0..127]:     counts[0..15]   (16 x u64)
// [128..2687]:  symbols[0..319] (320 x u64)
// [2688..6783]: fast[0..(1<<fbits)-1] (u32 packed: (sym << 4) | len, or 0 if len > fbits)
// lit/len uses fbits=10 (1024 x 4 = 4096 bytes), dist/clen uses fbits=9 (512 x 4 = 2048 bytes).
fn gz_huff_build(ht, lengths, num, fbits) {
    let counts = ht;
    let symbols = ht + 128;
    let fast = ht + 2688;
    let fsize = 1 << fbits;
    g_memset(counts, 0, 128);
    g_memset(fast, 0, fsize * 4);

    let i = 0;
    while i < num {
        let l = load64(lengths + i * 8);
        if l < 0 || l > 15 { return -1; }
        if l > 0 {
            store64(counts + l * 8, load64(counts + l * 8) + 1);
        }
        i = i + 1;
    }

    if !gz_huff_tmp { gz_huff_tmp = g_alloc(256); }
    let offsets = gz_huff_tmp;
    let next_code = gz_huff_tmp + 128;
    let left = 1;
    let code = 0;
    let off = 0;
    let l = 1;
    while l <= 15 {
        let c = load64(counts + l * 8);
        store64(offsets + l * 8, off);
        store64(next_code + l * 8, code);
        off = off + c;
        left = (left << 1) - c;
        if left < 0 { return -1; }
        code = (code + c) << 1;
        l = l + 1;
    }

    i = 0;
    while i < num {
        let len = load64(lengths + i * 8);
        if len > 0 {
            let idx = load64(offsets + len * 8);
            store64(offsets + len * 8, idx + 1);
            store64(symbols + idx * 8, i);

            let c = load64(next_code + len * 8);
            store64(next_code + len * 8, c + 1);
            if len <= fbits {
                let rev = gz_bitrev(c, len);
                let step = 1 << len;
                let entry = (i << 4) | len;
                let k = rev;
                while k < fsize {
                    g_put_le32(fast + k * 4, entry);
                    k = k + step;
                }
            }
        }
        i = i + 1;
    }
    return 0;
}

fn gz_init_tables() {
    if gz_tables_ready { return 0; }
    gz_len_base = g_alloc(30 * 8);
    gz_len_extra = g_alloc(30 * 8);
    gz_dist_base = g_alloc(32 * 8);
    gz_dist_extra = g_alloc(32 * 8);
    gz_clen_order = g_alloc(20 * 8);
    gz_rev9 = g_alloc(512 * 8);
    gz_rev5 = g_alloc(32 * 4);
    gz_fixed_lit_enc = g_alloc(288 * 4);

    let lb = 3;
    let i = 0;
    while i < 29 {
        let ex = 0;
        if i >= 8 && i < 28 { ex = (i - 4) / 4; }
        if i == 28 { lb = 258; ex = 0; }
        store64(gz_len_base + i * 8, lb);
        store64(gz_len_extra + i * 8, ex);
        if i < 28 { lb = lb + (1 << ex); }
        i = i + 1;
    }

    let db = 1;
    i = 0;
    while i < 30 {
        let ex = 0;
        if i >= 4 { ex = (i - 2) / 2; }
        store64(gz_dist_base + i * 8, db);
        store64(gz_dist_extra + i * 8, ex);
        db = db + (1 << ex);
        i = i + 1;
    }

    let ord = gz_clen_order;
    store64(ord + 0 * 8, 16); store64(ord + 1 * 8, 17); store64(ord + 2 * 8, 18);
    store64(ord + 3 * 8, 0);  store64(ord + 4 * 8, 8);  store64(ord + 5 * 8, 7);
    store64(ord + 6 * 8, 9);  store64(ord + 7 * 8, 6);  store64(ord + 8 * 8, 10);
    store64(ord + 9 * 8, 5);  store64(ord + 10 * 8, 11); store64(ord + 11 * 8, 4);
    store64(ord + 12 * 8, 12); store64(ord + 13 * 8, 3); store64(ord + 14 * 8, 13);
    store64(ord + 15 * 8, 2); store64(ord + 16 * 8, 14); store64(ord + 17 * 8, 1);
    store64(ord + 18 * 8, 15);

    i = 0;
    while i < 512 { store64(gz_rev9 + i * 8, gz_bitrev(i, 9)); i = i + 1; }
    i = 0;
    while i < 32 { g_put_le32(gz_rev5 + i * 4, gz_bitrev(i, 5)); i = i + 1; }

    // Precompute fixed Huffman encoding table (288 x u32: rev_code | (nbits << 16))
    i = 0;
    while i <= 143 { g_put_le32(gz_fixed_lit_enc + i * 4, gz_bitrev(48 + i, 8) | (8 << 16)); i = i + 1; }
    while i <= 255 { g_put_le32(gz_fixed_lit_enc + i * 4, gz_bitrev(400 + (i - 144), 9) | (9 << 16)); i = i + 1; }
    while i <= 279 { g_put_le32(gz_fixed_lit_enc + i * 4, gz_bitrev(i - 256, 7) | (7 << 16)); i = i + 1; }
    while i <= 287 { g_put_le32(gz_fixed_lit_enc + i * 4, gz_bitrev(192 + (i - 280), 8) | (8 << 16)); i = i + 1; }

    // Build fixed Huffman decode tables
    gz_fixed_lit = g_alloc(6800);
    gz_fixed_dist = g_alloc(6800);
    let lens = g_alloc(320 * 8);
    i = 0;
    while i <= 143 { store64(lens + i * 8, 8); i = i + 1; }
    while i <= 255 { store64(lens + i * 8, 9); i = i + 1; }
    while i <= 279 { store64(lens + i * 8, 7); i = i + 1; }
    while i <= 287 { store64(lens + i * 8, 8); i = i + 1; }
    gz_huff_build(gz_fixed_lit, lens, 288, 10);

    i = 0;
    while i < 32 { store64(lens + i * 8, 5); i = i + 1; }
    gz_huff_build(gz_fixed_dist, lens, 32, 9);

    gz_inf_scratch = g_raw_alloc(24576);
    gz_inf_desc = g_alloc(160);
    gz_inf_tabs = g_alloc(64);
    gz_defl_desc = g_alloc(128);
    gz_tables_ready = 1;
    return 0;
}

// ---- Inflate Bit Reader (40 bytes: src, src_len, pos, bitbuf, nbits) ----

fn gz_br_fill(br, need) {
    let src = load64(br);
    let slen = load64(br + 8);
    let pos = load64(br + 16);
    let bbuf = load64(br + 24);
    let nbits = load64(br + 32);
    while nbits < need && pos < slen {
        bbuf = bbuf | (load8(src + pos) << nbits);
        pos = pos + 1;
        nbits = nbits + 8;
    }
    store64(br + 16, pos);
    store64(br + 24, bbuf);
    store64(br + 32, nbits);
    return nbits;
}

fn gz_br_bits(br, n) {
    if n == 0 { return 0; }
    if load64(br + 32) < n {
        if gz_br_fill(br, n) < n { return -1; }
    }
    let bbuf = load64(br + 24);
    let nbits = load64(br + 32);
    let v = bbuf & ((1 << n) - 1);
    store64(br + 24, bbuf >> n);
    store64(br + 32, nbits - n);
    return v;
}

fn gz_br_align_flush(br) {
    let nbits = load64(br + 32);
    let drop = nbits & 7;
    let bbuf = load64(br + 24) >> drop;
    nbits = nbits - drop;
    let unread_bytes = nbits / 8;
    store64(br + 16, load64(br + 16) - unread_bytes);
    store64(br + 24, 0);
    store64(br + 32, 0);
    return 0;
}

fn gz_huff_decode(br, ht, fmask) {
    let nbits = load64(br + 32);
    if nbits < 15 { nbits = gz_br_fill(br, 15); }
    let bbuf = load64(br + 24);
    let entry = g_le32(ht + 2688 + (bbuf & fmask) * 4);
    if entry > 0 {
        let len = entry & 15;
        if nbits < len { return -1; }
        store64(br + 24, bbuf >> len);
        store64(br + 32, nbits - len);
        return entry >> 4;
    }
    let counts = ht;
    let symbols = ht + 128;
    let code = 0;
    let first = 0;
    let index = 0;
    let l = 1;
    while l <= 15 {
        if nbits < l { return -1; }
        code = (code << 1) | ((bbuf >> (l - 1)) & 1);
        let cnt = load64(counts + l * 8);
        if code - first < cnt {
            store64(br + 24, bbuf >> l);
            store64(br + 32, nbits - l);
            return load64(symbols + (index + code - first) * 8);
        }
        index = index + cnt;
        first = (first + cnt) << 1;
        l = l + 1;
    }
    return -1;
}

fn gz_inflate_codes(br, lit_ht, dist_ht, out_buf) {
    if gn_init() {
        let d = gz_inf_desc;
        store64(d + 0, load64(br));
        store64(d + 8, load64(br + 8));
        store64(d + 16, load64(br + 16));
        store64(d + 24, load64(br + 24));
        store64(d + 32, load64(br + 32));
        store64(d + 64, lit_ht + 2688);
        store64(d + 72, lit_ht);
        store64(d + 80, lit_ht + 128);
        store64(d + 88, dist_ht + 2688);
        store64(d + 96, dist_ht);
        store64(d + 104, dist_ht + 128);
        store64(d + 112, gz_len_base);
        store64(d + 120, gz_len_extra);
        store64(d + 128, gz_dist_base);
        store64(d + 136, gz_dist_extra);

        while 1 {
            let cur_len = g_buf_len(out_buf);
            let cur_cap = load64(out_buf + 16);
            if cur_len + 268 > cur_cap {
                let grow = cur_len;
                if grow < 4096 { grow = 4096; }
                if !g_buf_reserve(out_buf, grow + 268) { return -1; }
                cur_cap = load64(out_buf + 16);
            }
            store64(d + 40, g_buf_data(out_buf));
            store64(d + 48, cur_len);
            store64(d + 56, cur_cap - 1);
            let rc = native_call1(gn_k_inflate_codes, d);
            store64(out_buf + 8, load64(d + 48));
            store8(g_buf_data(out_buf) + load64(d + 48), 0);
            if rc == 0 {
                store64(br + 16, load64(d + 16));
                store64(br + 24, load64(d + 24));
                store64(br + 32, load64(d + 32));
                return 0;
            }
            if rc != 1 { return -1; }
        }
    }

    // Portable scalar fallback
    while 1 {
        let sym = gz_huff_decode(br, lit_ht, 1023);
        if sym < 0 { return -1; }
        if sym < 256 {
            if !g_buf_push(out_buf, sym) { return -1; }
        } else if sym == 256 {
            return 0;
        } else {
            if sym > 285 { return -1; }
            let lidx = sym - 257;
            let lex = load64(gz_len_extra + lidx * 8);
            let lval = 0;
            if lex > 0 {
                lval = gz_br_bits(br, lex);
                if lval < 0 { return -1; }
            }
            let length = load64(gz_len_base + lidx * 8) + lval;

            let dsym = gz_huff_decode(br, dist_ht, 511);
            if dsym < 0 || dsym > 29 { return -1; }
            let dex = load64(gz_dist_extra + dsym * 8);
            let dval = 0;
            if dex > 0 {
                dval = gz_br_bits(br, dex);
                if dval < 0 { return -1; }
            }
            let dist = load64(gz_dist_base + dsym * 8) + dval;

            let cur_len = g_buf_len(out_buf);
            if dist <= 0 || dist > cur_len { return -1; }
            if !g_buf_reserve(out_buf, length) { return -1; }
            let data = g_buf_data(out_buf);
            let src_i = cur_len - dist;
            let dst_i = cur_len;
            let k = 0;
            while k < length {
                store8(data + dst_i + k, load8(data + src_i + k));
                k = k + 1;
            }
            store64(out_buf + 8, cur_len + length);
            store8(data + cur_len + length, 0);
        }
    }
    return 0;
}

fn gz_inflate_dynamic(br, out_buf, lit_ht, dist_ht, clen_ht, lens_buf) {
    let hlit = gz_br_bits(br, 5);
    let hdist = gz_br_bits(br, 5);
    let hclen = gz_br_bits(br, 4);
    if hlit < 0 || hdist < 0 || hclen < 0 { return -1; }
    hlit = hlit + 257;
    hdist = hdist + 1;
    hclen = hclen + 4;
    if hlit > 286 || hdist > 30 { return -1; }

    g_memset(lens_buf, 0, 19 * 8);
    let i = 0;
    while i < hclen {
        let v = gz_br_bits(br, 3);
        if v < 0 { return -1; }
        store64(lens_buf + load64(gz_clen_order + i * 8) * 8, v);
        i = i + 1;
    }
    if gz_huff_build(clen_ht, lens_buf, 19, 9) < 0 { return -1; }

    let total = hlit + hdist;
    let idx = 0;
    while idx < total {
        let sym = gz_huff_decode(br, clen_ht, 511);
        if sym < 0 { return -1; }
        if sym < 16 {
            store64(lens_buf + idx * 8, sym);
            idx = idx + 1;
        } else if sym == 16 {
            if idx == 0 { return -1; }
            let rep = gz_br_bits(br, 2);
            if rep < 0 { return -1; }
            rep = rep + 3;
            let prev = load64(lens_buf + (idx - 1) * 8);
            if idx + rep > total { return -1; }
            let k = 0;
            while k < rep { store64(lens_buf + idx * 8, prev); idx = idx + 1; k = k + 1; }
        } else if sym == 17 {
            let rep = gz_br_bits(br, 3);
            if rep < 0 { return -1; }
            rep = rep + 3;
            if idx + rep > total { return -1; }
            let k = 0;
            while k < rep { store64(lens_buf + idx * 8, 0); idx = idx + 1; k = k + 1; }
        } else if sym == 18 {
            let rep = gz_br_bits(br, 7);
            if rep < 0 { return -1; }
            rep = rep + 11;
            if idx + rep > total { return -1; }
            let k = 0;
            while k < rep { store64(lens_buf + idx * 8, 0); idx = idx + 1; k = k + 1; }
        } else {
            return -1;
        }
    }

    if gz_huff_build(lit_ht, lens_buf, hlit, 10) < 0 { return -1; }
    if gz_huff_build(dist_ht, lens_buf + hlit * 8, hdist, 9) < 0 { return -1; }
    return gz_inflate_codes(br, lit_ht, dist_ht, out_buf);
}

// Direct zero-copy native inflate into caller-owned buffer `dst_ptr` (capacity `dst_cap`).
// Returns 0 on success, 1 if dst_cap too small or native unavailable, -1 on corrupt stream.
fn g_zlib_inflate_to_ptr(src, src_len, dst_ptr, dst_cap, out_len_p, out_consumed_p, out_expect_adler_p) {
    gz_init_tables();
    if src_len < 6 { return -1; }
    if !gn_init() { return 1; }

    let tabs = gz_inf_tabs;
    store64(tabs + 0, gz_len_base);
    store64(tabs + 8, gz_len_extra);
    store64(tabs + 16, gz_dist_base);
    store64(tabs + 24, gz_dist_extra);
    store64(tabs + 32, gz_clen_order);
    store64(tabs + 40, gn_k_adler32);
    if out_expect_adler_p { store64(tabs + 48, 0); } else { store64(tabs + 48, 1); }

    let d = gz_inf_desc;
    store64(d + 0, src);
    store64(d + 8, src_len);
    store64(d + 16, dst_ptr);
    store64(d + 24, dst_cap);
    store64(d + 56, gz_inf_scratch);
    store64(d + 64, gz_fixed_lit + 2688);
    store64(d + 72, gz_fixed_lit);
    store64(d + 80, gz_fixed_lit + 128);
    store64(d + 88, gz_fixed_dist + 2688);
    store64(d + 96, gz_fixed_dist);
    store64(d + 104, gz_fixed_dist + 128);
    store64(d + 112, tabs);

    let rc = native_call1(gn_k_inflate_full, d);
    if rc == 0 {
        if out_len_p { store64(out_len_p, load64(d + 32)); }
        if out_consumed_p { store64(out_consumed_p, load64(d + 40)); }
        if out_expect_adler_p { store64(out_expect_adler_p, load64(d + 48)); }
        return 0;
    }
    if rc == 1 { return 1; }
    return -1;
}

// Extended inflate: if out_expect_adler_ptr != 0, skips synchronous Adler-32 verification
// and stores expected Adler-32 in *out_expect_adler_ptr (for parallel pack verification).
fn g_zlib_inflate_ex(src, src_len, out_buf, out_consumed_ptr, out_expect_adler_ptr) {
    gz_init_tables();
    if src_len < 6 { return g_set_err("zlib stream too short"); }

    // Fast path: full native RFC 1950/1951 inflate in ONE single native call!
    let out_start = g_buf_len(out_buf);
    if out_start == 0 && gn_init() {
        let tabs = gz_inf_tabs;
        store64(tabs + 0, gz_len_base);
        store64(tabs + 8, gz_len_extra);
        store64(tabs + 16, gz_dist_base);
        store64(tabs + 24, gz_dist_extra);
        store64(tabs + 32, gz_clen_order);
        store64(tabs + 40, gn_k_adler32);
        if out_expect_adler_ptr { store64(tabs + 48, 0); } else { store64(tabs + 48, 1); }

        let d = gz_inf_desc;
        store64(d + 0, src);
        store64(d + 8, src_len);
        store64(d + 56, gz_inf_scratch);
        store64(d + 64, gz_fixed_lit + 2688);
        store64(d + 72, gz_fixed_lit);
        store64(d + 80, gz_fixed_lit + 128);
        store64(d + 88, gz_fixed_dist + 2688);
        store64(d + 96, gz_fixed_dist);
        store64(d + 104, gz_fixed_dist + 128);
        store64(d + 112, tabs);

        let tries = 0;
        while tries < 14 {
            let cap = load64(out_buf + 16);
            if cap < 4096 { g_buf_reserve(out_buf, 4096); cap = load64(out_buf + 16); }
            store64(d + 16, g_buf_data(out_buf));
            store64(d + 24, cap - 1);
            let rc = native_call1(gn_k_inflate_full, d);
            if rc == 0 {
                let olen = load64(d + 32);
                store64(out_buf + 8, olen);
                store8(g_buf_data(out_buf) + olen, 0);
                if out_consumed_ptr { store64(out_consumed_ptr, load64(d + 40)); }
                if out_expect_adler_ptr { store64(out_expect_adler_ptr, load64(d + 48)); }
                return 0;
            }
            if rc != 1 { return g_set_err("zlib inflate failed"); }
            // Grow output buffer and retry
            let next_need = cap * 2;
            if next_need < 32768 { next_need = 32768; }
            if !g_buf_reserve(out_buf, next_need) { return g_set_err("zlib out of memory"); }
            tries = tries + 1;
        }
    }

    let cmf = load8(src);
    let flg = load8(src + 1);
    if (cmf & 15) != 8 { return g_set_err("zlib unsupported compression method"); }
    if ((cmf << 8) | flg) % 31 != 0 { return g_set_err("zlib header checksum invalid"); }
    if (flg & 32) != 0 { return g_set_err("zlib preset dictionary unsupported"); }

    let scratch = gz_inf_scratch;
    let br = scratch + 24000;
    store64(br, src);
    store64(br + 8, src_len);
    store64(br + 16, 2);
    store64(br + 24, 0);
    store64(br + 32, 0);

    let lit_ht = scratch;
    let dist_ht = scratch + 6800;
    let clen_ht = scratch + 13600;
    let lens_buf = scratch + 20400;

    let ok = 1;
    let bfinal = 0;
    while !bfinal && ok {
        bfinal = gz_br_bits(br, 1);
        let btype = gz_br_bits(br, 2);
        if bfinal < 0 || btype < 0 {
            ok = 0;
        } else if btype == 0 {
            gz_br_align_flush(br);
            let pos = load64(br + 16);
            if pos + 4 > src_len {
                ok = 0;
            } else {
                let len = g_le16(src + pos);
                let nlen = g_le16(src + pos + 2);
                pos = pos + 4;
                if ((len ^ nlen) & 65535) != 65535 || pos + len > src_len {
                    ok = 0;
                } else {
                    if !g_buf_append(out_buf, src + pos, len) { ok = 0; }
                    store64(br + 16, pos + len);
                }
            }
        } else if btype == 1 {
            if gz_inflate_codes(br, gz_fixed_lit, gz_fixed_dist, out_buf) < 0 { ok = 0; }
        } else if btype == 2 {
            if gz_inflate_dynamic(br, out_buf, lit_ht, dist_ht, clen_ht, lens_buf) < 0 { ok = 0; }
        } else {
            ok = 0;
        }
    }

    if !ok { return g_set_err("zlib inflate stream corrupted"); }

    gz_br_align_flush(br);
    let end_pos = load64(br + 16);
    if end_pos + 4 > src_len { return g_set_err("zlib missing adler32 trailer"); }
    let expect_adler = g_be32(src + end_pos) & 0xffffffff;
    if out_expect_adler_ptr {
        store64(out_expect_adler_ptr, expect_adler);
    } else {
        let got_adler = g_adler32(g_buf_data(out_buf) + out_start, g_buf_len(out_buf) - out_start);
        if expect_adler != got_adler {
            return g_set_err("zlib adler32 checksum mismatch");
        }
    }
    if out_consumed_ptr {
        store64(out_consumed_ptr, end_pos + 4);
    }
    return 0;
}

fn g_zlib_inflate(src, src_len, out_buf, out_consumed_ptr) {
    return g_zlib_inflate_ex(src, src_len, out_buf, out_consumed_ptr, 0);
}

// ---- Deflate Bit Writer (portable fallback) ----

fn gz_bw_put(bw, bits, n) {
    let bbuf = load64(bw + 8) | ((bits & ((1 << n) - 1)) << load64(bw + 16));
    let nbits = load64(bw + 16) + n;
    let out = load64(bw);
    while nbits >= 8 {
        if !g_buf_push(out, bbuf & 255) { return 0; }
        bbuf = bbuf >> 8;
        nbits = nbits - 8;
    }
    store64(bw + 8, bbuf);
    store64(bw + 16, nbits);
    return 1;
}

fn gz_bw_flush(bw) {
    let nbits = load64(bw + 16);
    if nbits > 0 {
        if !g_buf_push(load64(bw), load64(bw + 8) & 255) { return 0; }
        store64(bw + 8, 0);
        store64(bw + 16, 0);
    }
    return 1;
}

fn gz_bw_put_fixed_lit(bw, sym) {
    let enc = g_le32(gz_fixed_lit_enc + sym * 4);
    return gz_bw_put(bw, enc & 65535, enc >> 16);
}

fn gz_bw_put_len(bw, length) {
    let idx = 0;
    if length == 258 { idx = 28; }
    else { while idx < 27 && length >= load64(gz_len_base + (idx + 1) * 8) { idx = idx + 1; } }
    if !gz_bw_put_fixed_lit(bw, 257 + idx) { return 0; }
    let ex = load64(gz_len_extra + idx * 8);
    if ex > 0 {
        if !gz_bw_put(bw, length - load64(gz_len_base + idx * 8), ex) { return 0; }
    }
    return 1;
}

fn gz_bw_put_dist(bw, dist) {
    let idx = 0;
    while idx < 29 && dist >= load64(gz_dist_base + (idx + 1) * 8) { idx = idx + 1; }
    if !gz_bw_put(bw, g_le32(gz_rev5 + idx * 4), 5) { return 0; }
    let ex = load64(gz_dist_extra + idx * 8);
    if ex > 0 {
        if !gz_bw_put(bw, dist - load64(gz_dist_base + idx * 8), ex) { return 0; }
    }
    return 1;
}

fn gz_hash3(src, p) {
    return ((load8(src + p) << 10) ^ (load8(src + p + 1) << 5) ^ load8(src + p + 2)) & 32767;
}

fn gz_deflate_stored(src, src_len, out_buf) {
    let off = 0;
    if src_len == 0 {
        g_buf_push(out_buf, 1);
        g_buf_push(out_buf, 0); g_buf_push(out_buf, 0);
        g_buf_push(out_buf, 255); g_buf_push(out_buf, 255);
        return 0;
    }
    while off < src_len {
        let chunk = src_len - off;
        if chunk > 65535 { chunk = 65535; }
        let bfinal = 0;
        if off + chunk == src_len { bfinal = 1; }
        g_buf_push(out_buf, bfinal);
        g_buf_push(out_buf, chunk & 255);
        g_buf_push(out_buf, (chunk >> 8) & 255);
        let nchunk = (~chunk) & 65535;
        g_buf_push(out_buf, nchunk & 255);
        g_buf_push(out_buf, (nchunk >> 8) & 255);
        if !g_buf_append(out_buf, src + off, chunk) { return -1; }
        off = off + chunk;
    }
    return 0;
}

fn g_zlib_deflate(src, src_len, out_buf) {
    gz_init_tables();
    if !g_buf_push(out_buf, 120) { return -1; }
    if !g_buf_push(out_buf, 156) { return -1; }

    let stored_size = src_len + ((src_len / 65535) + 1) * 5;

    // Fast native x86-64 LZ77 + Fixed Huffman path
    if src_len >= 8 && gn_init() {
        if !gz_defl_htab { gz_defl_htab = g_raw_alloc(65536); }
        let max_out = stored_size + 16;
        if !g_buf_reserve(out_buf, max_out + 8) { return -1; }
        let base_len = g_buf_len(out_buf);
        let d = gz_defl_desc;
        store64(d + 0, src);
        store64(d + 8, src_len);
        store64(d + 16, g_buf_data(out_buf) + base_len);
        store64(d + 24, stored_size);
        store64(d + 32, gz_defl_htab);
        store64(d + 40, gz_fixed_lit_enc);
        store64(d + 48, gz_len_base);
        store64(d + 56, gz_len_extra);
        store64(d + 64, gz_dist_base);
        store64(d + 72, gz_dist_extra);
        store64(d + 80, gz_rev5);
        let clen = native_call1(gn_k_deflate_fast, d);
        if clen >= 0 && clen <= stored_size {
            store64(out_buf + 8, base_len + clen);
            store8(g_buf_data(out_buf) + base_len + clen, 0);
        } else {
            gz_deflate_stored(src, src_len, out_buf);
        }
        let adler = g_adler32(src, src_len);
        g_buf_put_u32be(out_buf, adler);
        return 0;
    }

    // Portable fallback (also handles tiny inputs < 8 bytes)
    let tmp = g_buf_new(src_len + 64);
    if !tmp { return -1; }
    let bw = g_alloc(24);
    store64(bw, tmp);
    store64(bw + 8, 0);
    store64(bw + 16, 0);
    gz_bw_put(bw, 1, 1);
    gz_bw_put(bw, 1, 2);

    if src_len >= 3 {
        let htab = g_raw_alloc(524288);
        if !htab { g_buf_free(tmp); return -1; }
        let head = htab;
        let prev = htab + 262144;
        g_memset(head, 255, 262144);
        let pos = 0;
        while pos < src_len {
            let best_len = 0;
            let best_dist = 0;
            if pos + 2 < src_len {
                let h = gz_hash3(src, pos);
                let cand = load64(head + h * 8);
                store64(prev + (pos & 32767) * 8, cand);
                store64(head + h * 8, pos);
                let steps = 0;
                let max_len = src_len - pos;
                if max_len > 258 { max_len = 258; }
                while cand >= 0 && steps < 32 {
                    let dist = pos - cand;
                    if dist > 32768 || dist <= 0 { cand = -1; }
                    else {
                        if load8(src + cand) == load8(src + pos)
                            && load8(src + cand + 1) == load8(src + pos + 1)
                            && load8(src + cand + 2) == load8(src + pos + 2) {
                            let ml = 3;
                            while ml < max_len && load8(src + cand + ml) == load8(src + pos + ml) { ml = ml + 1; }
                            if ml > best_len { best_len = ml; best_dist = dist; if best_len >= 128 { steps = 32; } }
                        }
                        let next_c = load64(prev + (cand & 32767) * 8);
                        if next_c >= cand { cand = -1; } else { cand = next_c; }
                        steps = steps + 1;
                    }
                }
            }
            if best_len >= 3 {
                gz_bw_put_len(bw, best_len);
                gz_bw_put_dist(bw, best_dist);
                pos = pos + best_len;
            } else {
                gz_bw_put_fixed_lit(bw, load8(src + pos));
                pos = pos + 1;
            }
        }
        g_raw_free(htab, 524288);
    } else {
        let i = 0;
        while i < src_len { gz_bw_put_fixed_lit(bw, load8(src + i)); i = i + 1; }
    }

    gz_bw_put_fixed_lit(bw, 256);
    gz_bw_flush(bw);
    if src_len > 0 && g_buf_len(tmp) > stored_size {
        gz_deflate_stored(src, src_len, out_buf);
    } else {
        g_buf_append(out_buf, g_buf_data(tmp), g_buf_len(tmp));
    }
    g_buf_free(tmp);
    g_buf_put_u32be(out_buf, g_adler32(src, src_len));
    return 0;
}

// ---- Streaming Constant-RAM RFC 1950/1951 Deflate (256 KiB chunks, auto stored-block fast path) ----
// Struct zs (104 bytes):
//  [0]=out_fd, [8]=out_sha_ctx, [16]=adler, [24]=bbuf, [32]=nbits
//  [40]=in_buf(256KiB), [48]=in_used, [56]=out_buf(320KiB), [64]=htab(64KiB)
//  [72]=desc(128B), [80]=failed, [88]=total_out, [96]=use_native

fn gz_zs_emit(zs, ptr, len) {
    if len <= 0 || load64(zs + 80) { return 0; }
    let sctx = load64(zs + 8);
    if sctx { g_sha1_update(sctx, ptr, len); }
    let fd = load64(zs);
    if fd >= 0 {
        if g_write_all(fd, ptr, len) < 0 {
            store64(zs + 80, 1);
            return -1;
        }
    }
    store64(zs + 88, load64(zs + 88) + len);
    return 0;
}

fn gz_zs_emit_stored(zs, ptr, len, is_final) {
    let obuf = load64(zs + 56);
    let bbuf = load64(zs + 24);
    let nbits = load64(zs + 32);
    let opos = 0;
    if len == 0 {
        bbuf = bbuf | ((is_final & 1) << nbits);
        nbits = nbits + 3;
        store8(obuf + opos, bbuf & 255); opos = opos + 1;
        if nbits > 8 { store8(obuf + opos, (bbuf >> 8) & 255); opos = opos + 1; }
        store8(obuf + opos, 0); store8(obuf + opos + 1, 0);
        store8(obuf + opos + 2, 255); store8(obuf + opos + 3, 255);
        opos = opos + 4;
        store64(zs + 24, 0);
        store64(zs + 32, 0);
        return gz_zs_emit(zs, obuf, opos);
    }
    let off = 0;
    while off < len {
        let chunk = len - off;
        if chunk > 65535 { chunk = 65535; }
        let bf = 0;
        if is_final && (off + chunk == len) { bf = 1; }
        bbuf = bbuf | (bf << nbits);
        nbits = nbits + 3;
        store8(obuf + opos, bbuf & 255); opos = opos + 1;
        if nbits > 8 { store8(obuf + opos, (bbuf >> 8) & 255); opos = opos + 1; }
        bbuf = 0;
        nbits = 0;
        store8(obuf + opos, chunk & 255);
        store8(obuf + opos + 1, (chunk >> 8) & 255);
        let nc = (~chunk) & 65535;
        store8(obuf + opos + 2, nc & 255);
        store8(obuf + opos + 3, (nc >> 8) & 255);
        opos = opos + 4;
        g_memcpy(obuf + opos, ptr + off, chunk);
        opos = opos + chunk;
        off = off + chunk;
    }
    store64(zs + 24, 0);
    store64(zs + 32, 0);
    return gz_zs_emit(zs, obuf, opos);
}

fn gz_zs_flush_chunk(zs, ptr, len, is_final) {
    if load64(zs + 80) { return -1; }
    if len > 0 {
        store64(zs + 16, g_adler32_update(load64(zs + 16), ptr, len));
    }
    if len == 0 {
        if !is_final { return 0; }
        return gz_zs_emit_stored(zs, ptr, 0, 1);
    }
    if load64(zs + 96) {
        let obuf = load64(zs + 56);
        let d = load64(zs + 72);
        let stored_lim = len + ((len / 65535) + 1) * 5;
        store64(d + 0, ptr);
        store64(d + 8, len);
        store64(d + 16, obuf);
        store64(d + 24, stored_lim);
        store64(d + 32, load64(zs + 64));
        store64(d + 40, gz_fixed_lit_enc);
        store64(d + 48, gz_len_base);
        store64(d + 56, gz_len_extra);
        store64(d + 64, gz_dist_base);
        store64(d + 72, gz_dist_extra);
        store64(d + 80, gz_rev5);
        store64(d + 88, is_final);
        store64(d + 96, load64(zs + 24));
        store64(d + 104, load64(zs + 32));
        let clen = native_call1(gn_k_deflate_block, d);
        if clen >= 0 && clen <= stored_lim {
            store64(zs + 24, load64(d + 96));
            store64(zs + 32, load64(d + 104));
            return gz_zs_emit(zs, obuf, clen);
        }
    }
    return gz_zs_emit_stored(zs, ptr, len, is_final);
}

fn g_zlib_deflate_stream_open(out_fd, out_sha_ctx) {
    gz_init_tables();
    let zs = g_alloc(104);
    g_memset(zs, 0, 104);
    let in_buf = g_raw_alloc(262144);
    let out_buf = g_raw_alloc(327680);
    let htab = g_raw_alloc(65536);
    if !in_buf || !out_buf || !htab {
        if in_buf { g_raw_free(in_buf, 262144); }
        if out_buf { g_raw_free(out_buf, 327680); }
        if htab { g_raw_free(htab, 65536); }
        return 0;
    }
    store64(zs + 0, out_fd);
    store64(zs + 8, out_sha_ctx);
    store64(zs + 16, 1);
    store64(zs + 40, in_buf);
    store64(zs + 56, out_buf);
    store64(zs + 64, htab);
    store64(zs + 72, g_alloc(128));
    store64(zs + 96, gn_init());

    let hdr = g_alloc(8);
    store8(hdr, 120);
    store8(hdr + 1, 156);
    if gz_zs_emit(zs, hdr, 2) < 0 {
        g_raw_free(in_buf, 262144);
        g_raw_free(out_buf, 327680);
        g_raw_free(htab, 65536);
        return 0;
    }
    return zs;
}

fn g_zlib_deflate_stream_write(zs, ptr, len) {
    if !zs || load64(zs + 80) { return -1; }
    let in_buf = load64(zs + 40);
    let used = load64(zs + 48);
    let off = 0;
    while off < len {
        let rem = len - off;
        if used == 0 && rem >= 262144 {
            if gz_zs_flush_chunk(zs, ptr + off, 262144, 0) < 0 { return -1; }
            off = off + 262144;
        } else {
            let take = 262144 - used;
            if take > rem { take = rem; }
            g_memcpy(in_buf + used, ptr + off, take);
            used = used + take;
            off = off + take;
            if used == 262144 {
                if gz_zs_flush_chunk(zs, in_buf, 262144, 0) < 0 { return -1; }
                used = 0;
            }
        }
    }
    store64(zs + 48, used);
    return 0;
}

fn g_zlib_deflate_stream_abort(zs) {
    if !zs { return 0; }
    if load64(zs + 40) { g_raw_free(load64(zs + 40), 262144); store64(zs + 40, 0); }
    if load64(zs + 56) { g_raw_free(load64(zs + 56), 327680); store64(zs + 56, 0); }
    if load64(zs + 64) { g_raw_free(load64(zs + 64), 65536); store64(zs + 64, 0); }
    return 0;
}

fn g_zlib_deflate_stream_close(zs) {
    if !zs { return -1; }
    let rc = 0;
    if !load64(zs + 80) {
        rc = gz_zs_flush_chunk(zs, load64(zs + 40), load64(zs + 48), 1);
        if rc == 0 {
            let tr = g_alloc(8);
            g_put_be32(tr, load64(zs + 16));
            rc = gz_zs_emit(zs, tr, 4);
        }
    } else {
        rc = -1;
    }
    g_zlib_deflate_stream_abort(zs);
    return rc;
}

// ---- Streaming Constant-RAM RFC 1950/1951 Inflate (64 KiB circular window, 128 KiB state) ----
// Struct is (32 bytes): [0]=state(131072B), [8]=desc(128B), [16]=tabs(64B)

fn g_zlib_inflate_stream_new(check_adler) {
    gz_init_tables();
    if !gn_init() { return 0; }
    let state = g_raw_alloc(131072);
    if !state { return 0; }
    store64(state + 40, 1);           // st[5] = adler = 1
    store64(state + 136, check_adler); // st[17] = check_adler

    let tabs = g_alloc(64);
    store64(tabs + 0, gz_len_base);
    store64(tabs + 8, gz_len_extra);
    store64(tabs + 16, gz_dist_base);
    store64(tabs + 24, gz_dist_extra);
    store64(tabs + 32, gz_clen_order);
    store64(tabs + 40, gn_k_adler32);
    store64(tabs + 48, check_adler);

    let d = g_alloc(128);
    store64(d + 0, state);
    store64(d + 56, gz_fixed_lit + 2688);
    store64(d + 64, gz_fixed_lit);
    store64(d + 72, gz_fixed_lit + 128);
    store64(d + 80, gz_fixed_dist + 2688);
    store64(d + 88, gz_fixed_dist);
    store64(d + 96, gz_fixed_dist + 128);
    store64(d + 104, tabs);

    let is = g_alloc(32);
    store64(is + 0, state);
    store64(is + 8, d);
    store64(is + 16, tabs);
    return is;
}

fn g_zlib_inflate_stream_step(is, in_ptr, in_len, out_ptr, out_cap, out_in_used_p, out_len_p) {
    let d = load64(is + 8);
    store64(d + 8, in_ptr);
    store64(d + 16, in_len);
    store64(d + 24, out_ptr);
    store64(d + 32, out_cap);
    store64(d + 40, 0);
    store64(d + 48, 0);
    let rc = native_call1(gn_k_inflate_stream, d);
    if out_in_used_p { store64(out_in_used_p, load64(d + 40)); }
    if out_len_p { store64(out_len_p, load64(d + 48)); }
    return rc;
}

fn g_zlib_inflate_stream_total_in(is) { return load64(load64(is) + 72); }
fn g_zlib_inflate_stream_total_out(is) { return load64(load64(is) + 64); }
fn g_zlib_inflate_stream_adler(is) { return load64(load64(is) + 40) & 0xffffffff; }
fn g_zlib_inflate_stream_expect_adler(is) { return load64(load64(is) + 128) & 0xffffffff; }
fn g_zlib_inflate_stream_leftover_nbits(is) { return load64(load64(is) + 16); }
fn g_zlib_inflate_stream_leftover_bbuf(is) { return load64(load64(is) + 8); }

fn g_zlib_inflate_stream_free(is) {
    if !is { return 0; }
    if load64(is) { g_raw_free(load64(is), 131072); store64(is, 0); }
    return 0;
}
