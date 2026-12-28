// Git wire protocol pkt-line framing, v1/v2 ref-advertisement parser, and sideband demuxer.

import "pack.flex";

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

// Protocol v0/v1 is shared by HTTP fallback and stateful SSH. Return the
// byte offset after the wants flush. An SSH client requesting a depth
// change must consume the shallow list before sending "have" and "done".
fn git_pkt_fetch_v0(req_body, caps, wants, haves, existing_shallow, depth, deepen, unshallow, filter_spec, multi_ack) {
    let cap_str = g_buf_new(256);
    if multi_ack { g_buf_puts(cap_str, " multi_ack_detailed"); }
    if git_caps_has(caps, "side-band-64k") { g_buf_puts(cap_str, " side-band-64k"); }
    else if git_caps_has(caps, "side-band") { g_buf_puts(cap_str, " side-band"); }
    if git_caps_has(caps, "ofs-delta") { g_buf_puts(cap_str, " ofs-delta"); }
    if git_caps_has(caps, "no-progress") { g_buf_puts(cap_str, " no-progress"); }
    if g_vec_len(haves) > 0 && git_caps_has(caps, "thin-pack") { g_buf_puts(cap_str, " thin-pack"); }
    if deepen > 0 && git_caps_has(caps, "deepen-relative") { g_buf_puts(cap_str, " deepen-relative"); }
    if filter_spec && g_strlen(filter_spec) > 0 && git_caps_has(caps, "filter") { g_buf_puts(cap_str, " filter"); }
    if git_caps_has(caps, "agent") { g_buf_puts(cap_str, " agent=flexgit/0.1"); }
    let req_caps = g_buf_to_str(cap_str);
    g_buf_free(cap_str);

    let i = 0;
    while i < g_vec_len(wants) {
        let hex = g_oid_hex_alloc(g_vec_get(wants, i));
        if i == 0 && g_strlen(req_caps) > 0 {
            git_pkt_write_str(req_body, g_strjoin3("want ", hex, g_strjoin2(req_caps, "\n")));
        } else {
            git_pkt_write_str(req_body, g_strjoin3("want ", hex, "\n"));
        }
        i = i + 1;
    }
    i = 0;
    while i < g_vec_len(existing_shallow) {
        git_pkt_write_str(req_body, g_strjoin3("shallow ", g_vec_get(existing_shallow, i), "\n"));
        i = i + 1;
    }
    if depth > 0 {
        git_pkt_write_str(req_body, g_strjoin3("deepen ", g_i64_to_str(depth), "\n"));
    } else if deepen > 0 {
        git_pkt_write_str(req_body, g_strjoin3("deepen ", g_i64_to_str(deepen), "\n"));
    } else if unshallow {
        git_pkt_write_str(req_body, "deepen 2147483647\n");
    }
    if filter_spec && g_strlen(filter_spec) > 0 {
        git_pkt_write_str(req_body, g_strjoin3("filter ", filter_spec, "\n"));
    }
    git_pkt_flush(req_body);
    let split = g_buf_len(req_body);
    i = 0;
    while i < g_vec_len(haves) {
        git_pkt_write_str(req_body, g_strjoin3("have ", g_oid_hex_alloc(g_vec_get(haves, i)), "\n"));
        i = i + 1;
    }
    git_pkt_write_str(req_body, "done\n");
    return split;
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

// ---- Git Wire Protocol v2 Parsers ----

// Check if /info/refs response is Protocol v2 ("version 2").
// Accepts both `# service=git-upload-pack\n0000` + `version 2\n` AND direct `version 2\n`.
// If yes: sets *out_is_v2_p = 1, stores newline-joined capability lines into *out_v2_caps_p, returns 1.
// If no (Protocol v1 or dumb HTTP): sets *out_is_v2_p = 0, returns 0.
fn git_pkt_parse_v2_caps(data, len, out_is_v2_p, out_v2_caps_p) {
    if out_is_v2_p { store64(out_is_v2_p, 0); }
    if out_v2_caps_p { store64(out_v2_caps_p, 0); }
    if len < 14 { return 0; }

    let is_pkt = g_hex_val(load8(data)) >= 0 && g_hex_val(load8(data + 1)) >= 0
        && g_hex_val(load8(data + 2)) >= 0 && g_hex_val(load8(data + 3)) >= 0;
    if !is_pkt { return 0; }

    let pos_p = g_alloc(8);
    let ptr_p = g_alloc(8);
    let plen_p = g_alloc(8);
    store64(pos_p, 0);

    let st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
    if st != 1 { return 0; }
    let p = load64(ptr_p);
    let n = load64(plen_p);
    // Optional Smart HTTP `# service=git-upload-pack\n` banner followed by `0000` flush
    if n > 0 && load8(p) == 35 {
        st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
        while st == 1 { st = git_pkt_read(data, len, pos_p, ptr_p, plen_p); }
        if st != 0 { return 0; }
        st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
        if st != 1 { return 0; }
        p = load64(ptr_p);
        n = load64(plen_p);
    }

    while n > 0 && (load8(p + n - 1) == 10 || load8(p + n - 1) == 13) { n = n - 1; }
    if n != 9 || g_memcmp(p, "version 2", 9) != 0 { return 0; }

    let caps = g_buf_new(512);
    let done = 0;
    while !done && load64(pos_p) < len {
        st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
        if st <= 0 { done = 1; }
        else {
            p = load64(ptr_p);
            n = load64(plen_p);
            while n > 0 && (load8(p + n - 1) == 10 || load8(p + n - 1) == 13) { n = n - 1; }
            if n > 0 {
                g_buf_append(caps, p, n);
                g_buf_push(caps, 10);
            }
        }
    }
    if out_is_v2_p { store64(out_is_v2_p, 1); }
    if out_v2_caps_p { store64(out_v2_caps_p, g_buf_to_str(caps)); }
    g_buf_free(caps);
    return 1;
}

// Query newline-delimited Protocol v2 capability string.
// Example: git_v2_caps_has(caps, "fetch", "filter") or git_v2_caps_has(caps, "ls-refs", 0).
fn git_v2_caps_has(v2_caps, cap_name, sub_opt) {
    if !v2_caps || !cap_name { return 0; }
    let clen = g_strlen(cap_name);
    let slen = g_strlen(v2_caps);
    let pos = 0;
    while pos < slen {
        let l0 = pos;
        while pos < slen && load8(v2_caps + pos) != 10 { pos = pos + 1; }
        let ll = pos - l0;
        if pos < slen { pos = pos + 1; }
        if ll == clen && g_memcmp(v2_caps + l0, cap_name, clen) == 0 {
            if !sub_opt { return 1; }
        } else if ll > clen && g_memcmp(v2_caps + l0, cap_name, clen) == 0 && load8(v2_caps + l0 + clen) == 61 {
            if !sub_opt { return 1; }
            let val = g_strndup(v2_caps + l0 + clen + 1, ll - clen - 1);
            if git_caps_has(val, sub_opt) { return 1; }
        }
    }
    return 0;
}

// Parse Protocol v2 `ls-refs` response packets:
// "<40-hex> <refname>[ symref-target:<target>][ peeled:<40-hex>]\n"
fn git_pkt_parse_v2_ls_refs(data, len, out_refs, out_symref_p) {
    if out_symref_p { store64(out_symref_p, 0); }
    let pos_p = g_alloc(8);
    let ptr_p = g_alloc(8);
    let plen_p = g_alloc(8);
    store64(pos_p, 0);

    let done = 0;
    while !done && load64(pos_p) < len {
        let st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
        if st <= 0 { done = 1; }
        else {
            let p = load64(ptr_p);
            let n = load64(plen_p);
            while n > 0 && (load8(p + n - 1) == 10 || load8(p + n - 1) == 13) { n = n - 1; }
            if n >= 42 && load8(p + 40) == 32 {
                let oid = g_alloc(24);
                if g_hex_to_oid(p, oid) {
                    let r0 = 41;
                    let r1 = r0;
                    while r1 < n && load8(p + r1) != 32 { r1 = r1 + 1; }
                    let rname = g_strndup(p + r0, r1 - r0);
                    let peeled = 0;
                    let ap = r1;
                    while ap < n {
                        while ap < n && load8(p + ap) == 32 { ap = ap + 1; }
                        let a0 = ap;
                        while ap < n && load8(p + ap) != 32 { ap = ap + 1; }
                        let al = ap - a0;
                        if al > 14 && g_memcmp(p + a0, "symref-target:", 14) == 0 {
                            if g_streq(rname, "HEAD") && out_symref_p && !load64(out_symref_p) {
                                store64(out_symref_p, g_strndup(p + a0 + 14, al - 14));
                            }
                        } else if al == 47 && g_memcmp(p + a0, "peeled:", 7) == 0 {
                            let po = g_alloc(24);
                            if g_hex_to_oid(p + a0 + 7, po) { peeled = po; }
                        }
                    }
                    let rec = g_alloc(24);
                    store64(rec, rname);
                    store64(rec + 8, oid);
                    store64(rec + 16, peeled);
                    g_vec_push(out_refs, rec);
                }
            }
        }
    }
    return 0;
}
