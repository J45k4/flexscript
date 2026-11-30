// Git wire protocol pkt-line framing, ref-advertisement parser, and sideband demuxer.

import "merge.flex";

fn git_pkt_write(buf, data, len) {
    let total = len + 4;
    let hex = "0123456789abcdef";
    g_buf_push(buf, load8(hex + ((total >> 12) & 15)));
    g_buf_push(buf, load8(hex + ((total >> 8) & 15)));
    g_buf_push(buf, load8(hex + ((total >> 4) & 15)));
    g_buf_push(buf, load8(hex + (total & 15)));
    if len > 0 { g_buf_append(buf, data, len); }
    return 0;
}

fn git_pkt_write_str(buf, s) {
    return git_pkt_write(buf, s, g_strlen(s));
}

fn git_pkt_flush(buf) {
    return g_buf_puts(buf, "0000");
}

fn git_pkt_delim(buf) {
    return g_buf_puts(buf, "0001");
}

// Parse one pkt-line at *pos_ptr.
// Returns: 1=data packet (*out_ptr, *out_len_ptr set), 0=flush (0000),
// -2=delim (0001), -3=response-end (0002), -1=EOF or error.
fn git_pkt_read(data, len, pos_ptr, out_ptr, out_len_ptr) {
    let pos = load64(pos_ptr);
    if pos + 4 > len { return -1; }
    let d0 = g_hex_val(load8(data + pos));
    let d1 = g_hex_val(load8(data + pos + 1));
    let d2 = g_hex_val(load8(data + pos + 2));
    let d3 = g_hex_val(load8(data + pos + 3));
    if d0 < 0 || d1 < 0 || d2 < 0 || d3 < 0 { return -1; }
    let plen = (d0 << 12) | (d1 << 8) | (d2 << 4) | d3;
    if plen == 0 {
        store64(pos_ptr, pos + 4);
        return 0;
    }
    if plen == 1 {
        store64(pos_ptr, pos + 4);
        return -2;
    }
    if plen == 2 {
        store64(pos_ptr, pos + 4);
        return -3;
    }
    if plen < 4 || pos + plen > len { return -1; }
    store64(out_ptr, data + pos + 4);
    store64(out_len_ptr, plen - 4);
    store64(pos_ptr, pos + plen);
    return 1;
}

fn git_caps_has(caps, wanted) {
    if !caps || !wanted { return 0; }
    let wlen = g_strlen(wanted);
    let n = g_strlen(caps);
    let i = 0;
    while i < n {
        while i < n && (load8(caps + i) == 32 || load8(caps + i) == 10 || load8(caps + i) == 13) { i = i + 1; }
        let s0 = i;
        while i < n && load8(caps + i) != 32 && load8(caps + i) != 10 && load8(caps + i) != 13 { i = i + 1; }
        let tok_len = i - s0;
        if tok_len == wlen && g_memcmp(caps + s0, wanted, wlen) == 0 { return 1; }
        if tok_len > wlen && g_memcmp(caps + s0, wanted, wlen) == 0 && load8(caps + s0 + wlen) == 61 { return 1; }
    }
    return 0;
}

fn git_caps_extract_symref_head(caps) {
    if !caps { return 0; }
    let n = g_strlen(caps);
    let i = 0;
    while i < n {
        while i < n && (load8(caps + i) == 32 || load8(caps + i) == 10 || load8(caps + i) == 13) { i = i + 1; }
        let s0 = i;
        while i < n && load8(caps + i) != 32 && load8(caps + i) != 10 && load8(caps + i) != 13 { i = i + 1; }
        let tok_len = i - s0;
        if tok_len > 12 && g_memcmp(caps + s0, "symref=HEAD:", 12) == 0 {
            return g_strndup(caps + s0 + 12, tok_len - 12);
        }
    }
    return 0;
}

// Parse Smart HTTP (or dumb fallback) /info/refs response.
// Populates out_refs (each 24 bytes: [0]=refname, [8]=oid20, [16]=peeled_oid20_or_0).
// Writes symref HEAD target (or 0) to out_symref_p and caps string (or 0) to out_caps_p.
fn git_pkt_parse_refs(data, len, expect_service, out_refs, out_symref_p, out_caps_p) {
    if out_symref_p { store64(out_symref_p, 0); }
    if out_caps_p { store64(out_caps_p, 0); }
    if len <= 0 { return 0; }

    // Detect smart pkt-line advertisement: first 4 bytes are hex and byte 4 is '#'
    let is_smart = len >= 5 && g_hex_val(load8(data)) >= 0 && g_hex_val(load8(data + 1)) >= 0
        && g_hex_val(load8(data + 2)) >= 0 && g_hex_val(load8(data + 3)) >= 0
        && load8(data + 4) == 35;

    if !is_smart {
        // Dumb HTTP plain text fallback: "<oid>\t<refname>\n"
        let pos = 0;
        while pos < len {
            let s0 = pos;
            while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
            let e0 = pos;
            if pos < len { pos = pos + 1; }
            if e0 > s0 && load8(data + e0 - 1) == 13 { e0 = e0 - 1; }
            if e0 - s0 > 41 && load8(data + s0 + 40) == 9 {
                let oid = g_alloc(24);
                if g_hex_to_oid(data + s0, oid) {
                    let rname = g_strndup(data + s0 + 41, e0 - (s0 + 41));
                    let rec = g_alloc(24);
                    store64(rec, rname);
                    store64(rec + 8, oid);
                    store64(rec + 16, 0);
                    g_vec_push(out_refs, rec);
                }
            }
        }
        return 0;
    }

    let pos_p = g_alloc(8);
    let ptr_p = g_alloc(8);
    let plen_p = g_alloc(8);
    store64(pos_p, 0);

    // First packet: "# service=<expect_service>\n", followed by flush 0000
    let st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
    if st != 1 { return g_set_err("invalid smart HTTP header packet"); }
    // Expect flush after service announcement
    st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
    while st == 1 {
        // Skip any extra comment lines before flush
        st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
    }
    if st != 0 { return g_set_err("missing flush after smart HTTP header"); }

    // Read advertised ref lines until flush or EOF
    let first = 1;
    let done = 0;
    while !done && load64(pos_p) < len {
        st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
        if st <= 0 {
            done = 1;
        } else {
            let p = load64(ptr_p);
            let n = load64(plen_p);
            // Strip trailing LF/CR
            while n > 0 && (load8(p + n - 1) == 10 || load8(p + n - 1) == 13) { n = n - 1; }
            // Check optional "version 1" line
            if first && n == 9 && g_memcmp(p, "version 1", 9) == 0 {
                // Skip version banner
            } else if n >= 42 && load8(p + 40) == 32 {
                // Split at NUL if capabilities are present (on first ref line)
                let nul = 41;
                while nul < n && load8(p + nul) != 0 { nul = nul + 1; }
                let caps = 0;
                if nul < n {
                    caps = g_strndup(p + nul + 1, n - nul - 1);
                    if out_caps_p && !load64(out_caps_p) { store64(out_caps_p, caps); }
                    if out_symref_p && !load64(out_symref_p) {
                        store64(out_symref_p, git_caps_extract_symref_head(caps));
                    }
                }
                let rname = g_strndup(p + 41, nul - 41);
                let oid = g_alloc(24);
                if g_hex_to_oid(p, oid) {
                    if !g_streq(rname, "capabilities^{}") {
                        let rec = g_alloc(24);
                        store64(rec, rname);
                        store64(rec + 8, oid);
                        store64(rec + 16, 0);
                        g_vec_push(out_refs, rec);
                    }
                }
                first = 0;
            }
        }
    }
    return 0;
}

// Extract packfile stream from git-upload-pack HTTP response (handles NAK/ACK + raw PACK or sideband-64k).
fn git_pkt_extract_pack(data, len, out_pack_buf, out_err_buf) {
    g_buf_clear(out_pack_buf);
    if out_err_buf { g_buf_clear(out_err_buf); }

    let pos_p = g_alloc(8);
    let ptr_p = g_alloc(8);
    let plen_p = g_alloc(8);
    store64(pos_p, 0);

    while load64(pos_p) < len {
        let cur = load64(pos_p);
        // Check if raw PACK starts directly here (no sideband)
        if cur + 4 <= len && g_memcmp(data + cur, "PACK", 4) == 0 {
            g_buf_append(out_pack_buf, data + cur, len - cur);
            return 0;
        }
        let st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
        if st == 0 {
            // Flush packet — end of sideband stream if we already collected pack bytes
            if g_buf_len(out_pack_buf) > 0 { return 0; }
        } else if st < 0 {
            if g_buf_len(out_pack_buf) > 0 { return 0; }
            return g_set_err("unexpected end of upload-pack stream");
        } else {
            let p = load64(ptr_p);
            let n = load64(plen_p);
            if n >= 3 && g_memcmp(p, "NAK", 3) == 0 {
                // Negotiation NAK before pack stream
            } else if n >= 3 && g_memcmp(p, "ACK", 3) == 0 {
                // Negotiation ACK before pack stream
            } else if n >= 1 {
                let band = load8(p);
                if band == 1 {
                    if n > 1 { g_buf_append(out_pack_buf, p + 1, n - 1); }
                } else if band == 2 {
                    // Server progress message on sideband 2
                } else if band == 3 {
                    if out_err_buf && n > 1 { g_buf_append(out_err_buf, p + 1, n - 1); }
                    return g_set_err(g_strndup(p + 1, n - 1));
                }
            }
        }
    }
    return 0;
}
