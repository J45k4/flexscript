// Git Packfile v2 and Pack Index (.idx v1/v2) reader, delta applier,
// multi-threaded pack indexer (index-pack with thin-pack fixing & base caching),
// and pack builder.

import "zlib.flex";
import "refs.flex";

global gp_loose_comp = 0;
global gp_loose_raw = 0;
global gp_delta_buf = 0;
global gp_base_buf = 0;

fn git_type_name(t) {
    if t == 1 { return "commit"; }
    if t == 2 { return "tree"; }
    if t == 3 { return "blob"; }
    if t == 4 { return "tag"; }
    return "unknown";
}

fn git_type_from_name(s) {
    if g_streq(s, "commit") { return 1; }
    if g_streq(s, "tree") { return 2; }
    if g_streq(s, "blob") { return 3; }
    if g_streq(s, "tag") { return 4; }
    return 0;
}

// ---- Low-level Loose Object Reader (zero mmap on miss) ----

fn gp_loose_path(odb_dir, oid20) {
    let hex = g_oid_hex_alloc(oid20);
    let d = g_strndup(hex, 2);
    let f = g_strdup(hex + 2);
    return g_path_join(g_path_join(odb_dir, d), f);
}

fn gp_read_loose_raw(odb_dir, oid20, out_type_ptr, out_buf) {
    let path = gp_loose_path(odb_dir, oid20);
    // Fast fail before touching any buffer
    let fd = syscall(2, path, 0, 0, 0, 0, 0);
    if fd < 0 { return -1; }
    if !gp_loose_comp { gp_loose_comp = g_buf_new(16384); }
    if !gp_loose_raw { gp_loose_raw = g_buf_new(16384); }
    g_buf_clear(gp_loose_comp);
    g_buf_clear(gp_loose_raw);

    let st = g_alloc(144);
    let ok = 1;
    if syscall(5, fd, st, 0, 0, 0, 0) == 0 && load64(st + 48) > 0 {
        let sz = load64(st + 48);
        if !g_buf_reserve(gp_loose_comp, sz) { ok = 0; }
        else {
            let dst = g_buf_data(gp_loose_comp);
            let got = 0;
            while got < sz && ok {
                let n = syscall(0, fd, dst + got, sz - got, 0, 0, 0);
                if n == -4 { n = 0; }
                else if n <= 0 { ok = 0; }
                else { got = got + n; }
            }
            store64(gp_loose_comp + 8, got);
        }
    } else {
        ok = (g_read_fd_all(fd, gp_loose_comp) == 0);
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    if !ok { return -1; }

    if g_zlib_inflate(g_buf_data(gp_loose_comp), g_buf_len(gp_loose_comp), gp_loose_raw, 0) < 0 {
        return -1;
    }

    let data = g_buf_data(gp_loose_raw);
    let len = g_buf_len(gp_loose_raw);
    let sp = 0;
    while sp < len && load8(data + sp) != 32 { sp = sp + 1; }
    let nul = sp;
    while nul < len && load8(data + nul) != 0 { nul = nul + 1; }
    if sp >= len || nul >= len { return -1; }

    let otype = 0;
    let c0 = load8(data);
    if sp == 4 && c0 == 98 { otype = 3; }      // blob
    else if sp == 4 && c0 == 116 { otype = 2; } // tree
    else if sp == 6 && c0 == 99 { otype = 1; }  // commit
    else if sp == 3 && c0 == 116 { otype = 4; } // tag
    else { otype = git_type_from_name(g_strndup(data, sp)); }
    if otype <= 0 { return -1; }

    let payload_len = len - (nul + 1);
    if out_type_ptr { store64(out_type_ptr, otype); }
    if out_buf {
        g_buf_clear(out_buf);
        if payload_len > 0 { g_buf_append(out_buf, data + nul + 1, payload_len); }
    }
    return 0;
}

// ---- Git Delta Applier ----

fn git_apply_delta(base, base_len, delta, delta_len, out_buf) {
    let p = 0;
    let src_size = 0;
    let shift = 0;
    let more = 1;
    while more {
        if p >= delta_len { return g_set_err("truncated delta src_size"); }
        let c = load8(delta + p);
        p = p + 1;
        src_size = src_size | ((c & 127) << shift);
        shift = shift + 7;
        more = (c & 128) != 0;
    }
    if src_size != base_len { return g_set_err("delta base size mismatch"); }

    let dst_size = 0;
    shift = 0;
    more = 1;
    while more {
        if p >= delta_len { return g_set_err("truncated delta dst_size"); }
        let c = load8(delta + p);
        p = p + 1;
        dst_size = dst_size | ((c & 127) << shift);
        shift = shift + 7;
        more = (c & 128) != 0;
    }

    g_buf_clear(out_buf);
    if !g_buf_reserve(out_buf, dst_size) { return g_set_err("delta out of memory"); }
    let out_p = g_buf_data(out_buf);
    let opos = 0;

    while p < delta_len {
        let cmd = load8(delta + p);
        p = p + 1;
        if (cmd & 128) != 0 {
            let cp_off = 0;
            let cp_size = 0;
            if (cmd & 1) != 0 { if p >= delta_len { return -1; } cp_off = cp_off | load8(delta + p); p = p + 1; }
            if (cmd & 2) != 0 { if p >= delta_len { return -1; } cp_off = cp_off | (load8(delta + p) << 8); p = p + 1; }
            if (cmd & 4) != 0 { if p >= delta_len { return -1; } cp_off = cp_off | (load8(delta + p) << 16); p = p + 1; }
            if (cmd & 8) != 0 { if p >= delta_len { return -1; } cp_off = cp_off | (load8(delta + p) << 24); p = p + 1; }
            if (cmd & 16) != 0 { if p >= delta_len { return -1; } cp_size = cp_size | load8(delta + p); p = p + 1; }
            if (cmd & 32) != 0 { if p >= delta_len { return -1; } cp_size = cp_size | (load8(delta + p) << 8); p = p + 1; }
            if (cmd & 64) != 0 { if p >= delta_len { return -1; } cp_size = cp_size | (load8(delta + p) << 16); p = p + 1; }
            if cp_size == 0 { cp_size = 65536; }
            if cp_off < 0 || cp_off + cp_size > base_len || opos + cp_size > dst_size {
                return g_set_err("delta copy out of range");
            }
            g_memcpy(out_p + opos, base + cp_off, cp_size);
            opos = opos + cp_size;
        } else if cmd > 0 {
            if p + cmd > delta_len || opos + cmd > dst_size { return g_set_err("delta insert truncated"); }
            g_memcpy(out_p + opos, delta + p, cmd);
            opos = opos + cmd;
            p = p + cmd;
        } else {
            return g_set_err("delta reserved opcode 0");
        }
    }

    if opos != dst_size { return g_set_err("delta output size mismatch"); }
    store64(out_buf + 8, opos);
    store8(out_p + opos, 0);
    return 0;
}

// ---- Mapped Packfile Descriptor (64 bytes) ----

fn gp_mmap_ro(path, out_size_ptr) {
    let fd = syscall(2, path, 0, 0, 0, 0, 0);
    if fd < 0 { return 0; }
    let st = g_alloc(144);
    if syscall(5, fd, st, 0, 0, 0, 0) < 0 {
        syscall(3, fd, 0, 0, 0, 0, 0);
        return 0;
    }
    let sz = g_stat_size(st);
    if sz <= 0 {
        syscall(3, fd, 0, 0, 0, 0, 0);
        return 0;
    }
    let ptr = syscall(9, 0, sz, 1, 2, fd, 0);
    syscall(3, fd, 0, 0, 0, 0, 0);
    if ptr <= 0 { return 0; }
    store64(out_size_ptr, sz);
    return ptr;
}

fn gp_open_pack(idx_path, pack_path) {
    let idx_sz_p = g_alloc(8);
    let pack_sz_p = g_alloc(8);
    let idx_data = gp_mmap_ro(idx_path, idx_sz_p);
    if !idx_data { return 0; }
    let pack_data = gp_mmap_ro(pack_path, pack_sz_p);
    if !pack_data {
        syscall(11, idx_data, load64(idx_sz_p), 0, 0, 0, 0);
        return 0;
    }
    let idx_sz = load64(idx_sz_p);
    let pack_sz = load64(pack_sz_p);
    if idx_sz < 1064 || pack_sz < 32 { return 0; }
    if g_memcmp(pack_data, "PACK", 4) != 0 { return 0; }

    let ver = 1;
    let num = 0;
    if load8(idx_data) == 255 && load8(idx_data + 1) == 116 && load8(idx_data + 2) == 79 && load8(idx_data + 3) == 99 {
        ver = g_be32(idx_data + 4);
        if ver != 2 { return 0; }
        num = g_be32(idx_data + 8 + 255 * 4);
    } else {
        num = g_be32(idx_data + 255 * 4);
    }

    let pd = g_alloc(64);
    store64(pd, idx_data);
    store64(pd + 8, idx_sz);
    store64(pd + 16, pack_data);
    store64(pd + 24, pack_sz);
    store64(pd + 32, ver);
    store64(pd + 40, num);
    store64(pd + 48, g_strdup(pack_path));
    return pd;
}

fn git_repo_load_packs(repo) {
    if load64(repo + 32) { return load64(repo + 24); }
    let packs = g_vec_new(8);
    let pack_dir = g_path_join(git_repo_odb_dir(repo), "pack");
    let entries = g_listdir(pack_dir);
    if entries {
        let i = 0;
        let n = g_vec_len(entries);
        while i < n {
            let name = load64(g_vec_get(entries, i));
            if g_ends_with(name, ".idx") {
                let stem = g_strndup(name, g_strlen(name) - 4);
                let idx_p = g_path_join(pack_dir, name);
                let pack_p = g_path_join(pack_dir, g_strjoin2(stem, ".pack"));
                if g_exists(pack_p) {
                    let pd = gp_open_pack(idx_p, pack_p);
                    if pd { g_vec_push(packs, pd); }
                }
            }
            i = i + 1;
        }
        g_vec_free(entries);
    }
    store64(repo + 24, packs);
    store64(repo + 32, 1);
    return packs;
}

fn git_repo_reload_packs(repo) {
    store64(repo + 32, 0);
    return git_repo_load_packs(repo);
}

fn gp_idx_find(pd, oid20) {
    let idx = load64(pd);
    let ver = load64(pd + 32);
    let n = load64(pd + 40);
    if n <= 0 { return -1; }
    let b0 = load8(oid20);

    if ver == 2 {
        let lo = 0;
        if b0 > 0 { lo = g_be32(idx + 8 + (b0 - 1) * 4); }
        let hi = g_be32(idx + 8 + b0 * 4);
        let sha_base = idx + 1032;
        while lo < hi {
            let mid = lo + (hi - lo) / 2;
            let cmp = g_memcmp(sha_base + mid * 20, oid20, 20);
            if cmp == 0 {
                let off_base = idx + 1032 + n * 24;
                let off32 = g_be32(off_base + mid * 4) & 0xffffffff;
                if (off32 & 0x80000000) != 0 {
                    let lidx = off32 & 0x7fffffff;
                    let off64_base = idx + 1032 + n * 28;
                    return g_be64(off64_base + lidx * 8);
                }
                return off32;
            }
            if cmp < 0 { lo = mid + 1; } else { hi = mid; }
        }
        return -1;
    }

    let lo = 0;
    if b0 > 0 { lo = g_be32(idx + (b0 - 1) * 4); }
    let hi = g_be32(idx + b0 * 4);
    let ent_base = idx + 1024;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let cmp = g_memcmp(ent_base + mid * 24 + 4, oid20, 20);
        if cmp == 0 { return g_be32(ent_base + mid * 24) & 0xffffffff; }
        if cmp < 0 { lo = mid + 1; } else { hi = mid; }
    }
    return -1;
}

fn gp_idx_find_prefix(pd, hex_prefix, plen, out_vec) {
    if plen < 2 { return 0; }
    let b0 = (g_hex_val(load8(hex_prefix)) << 4) | g_hex_val(load8(hex_prefix + 1));
    if b0 < 0 { return 0; }
    let idx = load64(pd);
    let ver = load64(pd + 32);
    let n = load64(pd + 40);
    if n <= 0 { return 0; }

    let lo = 0;
    let hi = 0;
    if ver == 2 {
        if b0 > 0 { lo = g_be32(idx + 8 + (b0 - 1) * 4); }
        hi = g_be32(idx + 8 + b0 * 4);
    } else {
        if b0 > 0 { lo = g_be32(idx + (b0 - 1) * 4); }
        hi = g_be32(idx + b0 * 4);
    }

    let tmp_hex = g_alloc(48);
    let i = lo;
    while i < hi {
        let oid_ptr = 0;
        if ver == 2 { oid_ptr = idx + 1032 + i * 20; }
        else { oid_ptr = idx + 1024 + i * 24 + 4; }
        g_oid_to_hex(oid_ptr, tmp_hex);
        if g_memcmp(tmp_hex, hex_prefix, plen) == 0 {
            let copy = g_alloc(24);
            g_oid_copy(copy, oid_ptr);
            g_vec_push(out_vec, copy);
        }
        i = i + 1;
    }
    return 0;
}

fn gp_read_at(repo, pd, off, out_type_ptr, out_buf, depth) {
    if depth > 64 { return g_set_err("pack delta chain too deep"); }
    let pack = load64(pd + 16);
    let psz = load64(pd + 24);
    if off < 12 || off >= psz - 20 { return g_set_err("pack offset out of bounds"); }

    let pos = off;
    let c = load8(pack + pos);
    pos = pos + 1;
    let otype = (c >> 4) & 7;
    let size = c & 15;
    let shift = 4;
    while (c & 128) != 0 {
        if pos >= psz - 20 { return -1; }
        c = load8(pack + pos);
        pos = pos + 1;
        size = size | ((c & 127) << shift);
        shift = shift + 7;
    }

    if otype >= 1 && otype <= 4 {
        g_buf_clear(out_buf);
        if !g_buf_reserve(out_buf, size + 268) { return -1; }
        if g_zlib_inflate(pack + pos, psz - 20 - pos, out_buf, 0) < 0 { return -1; }
        if out_type_ptr { store64(out_type_ptr, otype); }
        return 0;
    }

    if otype == 6 {
        if pos >= psz - 20 { return -1; }
        c = load8(pack + pos);
        pos = pos + 1;
        let rel = c & 127;
        while (c & 128) != 0 {
            if pos >= psz - 20 { return -1; }
            rel = rel + 1;
            c = load8(pack + pos);
            pos = pos + 1;
            rel = (rel << 7) | (c & 127);
        }
        let base_off = off - rel;
        let delta = 0;
        let base = 0;
        let own = (depth > 0);
        if !own {
            if !gp_delta_buf { gp_delta_buf = g_buf_new(16384); }
            if !gp_base_buf { gp_base_buf = g_buf_new(16384); }
            delta = gp_delta_buf;
            base = gp_base_buf;
            g_buf_clear(delta);
            g_buf_clear(base);
        } else {
            delta = g_buf_new(size + 64);
            base = g_buf_new(4096);
        }
        if g_zlib_inflate(pack + pos, psz - 20 - pos, delta, 0) < 0 {
            if own { g_buf_free(delta); g_buf_free(base); }
            return -1;
        }
        let btype_p = g_alloc(8);
        if gp_read_at(repo, pd, base_off, btype_p, base, depth + 1) < 0 {
            if own { g_buf_free(delta); g_buf_free(base); }
            return -1;
        }
        let rc = git_apply_delta(g_buf_data(base), g_buf_len(base), g_buf_data(delta), g_buf_len(delta), out_buf);
        if own { g_buf_free(delta); g_buf_free(base); }
        if rc == 0 && out_type_ptr { store64(out_type_ptr, load64(btype_p)); }
        return rc;
    }

    if otype == 7 {
        if pos + 20 >= psz - 20 { return -1; }
        let base_oid = pack + pos;
        pos = pos + 20;
        let delta = g_buf_new(size + 64);
        if g_zlib_inflate(pack + pos, psz - 20 - pos, delta, 0) < 0 {
            g_buf_free(delta);
            return -1;
        }
        let base = g_buf_new(4096);
        let btype_p = g_alloc(8);
        let ok = gp_read_any_pack_or_loose(repo, base_oid, btype_p, base, depth + 1);
        if ok < 0 {
            g_buf_free(delta); g_buf_free(base);
            return -1;
        }
        let rc = git_apply_delta(g_buf_data(base), g_buf_len(base), g_buf_data(delta), g_buf_len(delta), out_buf);
        g_buf_free(delta); g_buf_free(base);
        if rc == 0 && out_type_ptr { store64(out_type_ptr, load64(btype_p)); }
        return rc;
    }

    return g_set_err("invalid pack object type");
}

fn gp_read_any_pack_or_loose(repo, oid20, out_type_ptr, out_buf, depth) {
    let packs = git_repo_load_packs(repo);
    let i = 0;
    let n = g_vec_len(packs);
    while i < n {
        let pd = g_vec_get(packs, i);
        let off = gp_idx_find(pd, oid20);
        if off >= 12 {
            return gp_read_at(repo, pd, off, out_type_ptr, out_buf, depth);
        }
        i = i + 1;
    }
    return gp_read_loose_raw(git_repo_odb_dir(repo), oid20, out_type_ptr, out_buf);
}

fn git_pack_read_object(repo, oid20, out_type_ptr, out_buf) {
    let packs = git_repo_load_packs(repo);
    let i = 0;
    let n = g_vec_len(packs);
    while i < n {
        let pd = g_vec_get(packs, i);
        let off = gp_idx_find(pd, oid20);
        if off >= 12 {
            return gp_read_at(repo, pd, off, out_type_ptr, out_buf, 0);
        }
        i = i + 1;
    }
    return -1;
}

fn git_pack_exists(repo, oid20) {
    let packs = git_repo_load_packs(repo);
    let i = 0;
    let n = g_vec_len(packs);
    while i < n {
        if gp_idx_find(g_vec_get(packs, i), oid20) >= 12 { return 1; }
        i = i + 1;
    }
    return 0;
}

fn gp_write_entry_header(out_buf, otype, size) {
    let b = ((otype & 7) << 4) | (size & 15);
    size = size >> 4;
    while size > 0 {
        g_buf_push(out_buf, b | 128);
        b = size & 127;
        size = size >> 7;
    }
    g_buf_push(out_buf, b);
    return 0;
}

// ---- Constant-RAM Streaming Object Extractors (loose & packed, multi-GiB safe) ----

fn gp_stream_emit(out_fd, out_buf_opt, out_zs_opt, ptr, len) {
    if len <= 0 { return 0; }
    if out_fd >= 0 {
        if g_write_all(out_fd, ptr, len) < 0 { return -1; }
    }
    if out_buf_opt {
        if !g_buf_append(out_buf_opt, ptr, len) { return -1; }
    }
    if out_zs_opt {
        if g_zlib_deflate_stream_write(out_zs_opt, ptr, len) < 0 { return -1; }
    }
    return 0;
}

// Stream loose object payload to out_fd / out_buf_opt / out_zs_opt.
// If out_fd < 0 && !out_buf_opt && !out_zs_opt: parses header ONLY (instant O(1) for -t/-s!).
// If max_bytes_opt > 0: stops after emitting at most max_bytes_opt payload bytes (fast 8KiB binary sniff!).
fn gp_stream_loose_ex(odb_dir, oid20, out_fd, max_bytes_opt, out_type_p, out_size_p, out_buf_opt, out_zs_opt) {
    let path = gp_loose_path(odb_dir, oid20);
    let fd = syscall(2, path, 0, 0, 0, 0, 0);
    if fd < 0 { return -1; }

    let header_only = (out_fd < 0 && !out_buf_opt && !out_zs_opt);
    let need_verify = (!header_only && max_bytes_opt == 0);
    let is = g_zlib_inflate_stream_new(need_verify);
    if !is {
        syscall(3, fd, 0, 0, 0, 0, 0);
        // Portable fallback without native inflate_stream
        let tmp = g_buf_new(4096);
        let t_p = g_alloc(8);
        let rc = gp_read_loose_raw(odb_dir, oid20, t_p, tmp);
        if rc == 0 {
            if out_type_p { store64(out_type_p, load64(t_p)); }
            if out_size_p { store64(out_size_p, g_buf_len(tmp)); }
            let take = g_buf_len(tmp);
            if max_bytes_opt > 0 && take > max_bytes_opt { take = max_bytes_opt; }
            rc = gp_stream_emit(out_fd, out_buf_opt, out_zs_opt, g_buf_data(tmp), take);
        }
        g_buf_free(tmp);
        return rc;
    }

    let in_cap = 262144;
    let out_cap = 524288;
    if header_only { in_cap = 4096; out_cap = 4096; }
    else if max_bytes_opt > 0 && max_bytes_opt < 65536 { in_cap = 16384; out_cap = 16384; }

    let ibuf = g_raw_alloc(in_cap);
    let obuf = g_raw_alloc(out_cap);
    let hdr_buf = g_alloc(64);
    let hdr_len = 0;
    let hdr_done = 0;
    let emitted = 0;
    let in_used_p = g_alloc(8);
    let out_len_p = g_alloc(8);
    let ok = 1;
    let done = 0;

    while !done && ok {
        let nr = syscall(0, fd, ibuf, in_cap, 0, 0, 0);
        if nr == -4 { nr = 0; }
        else if nr < 0 { ok = 0; }
        else if nr == 0 {
            // EOF before stream finished
            ok = 0;
        } else {
            let ipos = 0;
            let feed_done = 0;
            while !feed_done && !done && ok {
                let st = g_zlib_inflate_stream_step(is, ibuf + ipos, nr - ipos, obuf, out_cap, in_used_p, out_len_p);
                let used = load64(in_used_p);
                let olen = load64(out_len_p);
                ipos = ipos + used;
                if st < 0 {
                    ok = 0;
                } else {
                    if olen > 0 {
                        let p_off = 0;
                        if !hdr_done {
                            while p_off < olen && !hdr_done {
                                let ch = load8(obuf + p_off);
                                p_off = p_off + 1;
                                if ch == 0 {
                                    store8(hdr_buf + hdr_len, 0);
                                    let sp = 0;
                                    while sp < hdr_len && load8(hdr_buf + sp) != 32 { sp = sp + 1; }
                                    if sp >= hdr_len { ok = 0; }
                                    else {
                                        let otype = 0;
                                        let c0 = load8(hdr_buf);
                                        if sp == 4 && c0 == 98 { otype = 3; }
                                        else if sp == 4 && c0 == 116 { otype = 2; }
                                        else if sp == 6 && c0 == 99 { otype = 1; }
                                        else if sp == 3 && c0 == 116 { otype = 4; }
                                        else { otype = git_type_from_name(g_strndup(hdr_buf, sp)); }
                                        if otype <= 0 { ok = 0; }
                                        else {
                                            let osz = g_str_to_i64(hdr_buf + sp + 1);
                                            if out_type_p { store64(out_type_p, otype); }
                                            if out_size_p { store64(out_size_p, osz); }
                                            hdr_done = 1;
                                            if header_only { done = 1; }
                                        }
                                    }
                                } else if hdr_len < 62 {
                                    store8(hdr_buf + hdr_len, ch);
                                    hdr_len = hdr_len + 1;
                                } else {
                                    ok = 0;
                                }
                            }
                        }
                        if ok && !done && hdr_done && p_off < olen {
                            let take = olen - p_off;
                            if max_bytes_opt > 0 && emitted + take > max_bytes_opt {
                                take = max_bytes_opt - emitted;
                            }
                            if take > 0 {
                                if gp_stream_emit(out_fd, out_buf_opt, out_zs_opt, obuf + p_off, take) < 0 { ok = 0; }
                                emitted = emitted + take;
                            }
                            if max_bytes_opt > 0 && emitted >= max_bytes_opt { done = 1; }
                        }
                    }
                    if st == 0 { done = 1; }
                    else if st == 1 { feed_done = 1; }
                }
            }
        }
    }

    syscall(3, fd, 0, 0, 0, 0, 0);
    g_raw_free(ibuf, in_cap);
    g_raw_free(obuf, out_cap);
    g_zlib_inflate_stream_free(is);
    if !ok || !hdr_done { return -1; }
    return 0;
}

fn gp_writev_all(fd, iov, niov) {
    let idx = 0;
    while idx < niov {
        let n = syscall(20, fd, iov + idx * 16, niov - idx, 0, 0, 0);
        if n == -4 { n = 0; }
        else if n <= 0 { return -1; }
        else {
            let rem = n;
            while idx < niov && rem > 0 {
                let ilen = load64(iov + idx * 16 + 8);
                if rem >= ilen {
                    rem = rem - ilen;
                    idx = idx + 1;
                } else {
                    store64(iov + idx * 16, load64(iov + idx * 16) + rem);
                    store64(iov + idx * 16 + 8, ilen - rem);
                    rem = 0;
                }
            }
        }
    }
    return 0;
}

// Zero-copy writev() fast path for stored-block packed objects (BTYPE=00):
// writes straight from mmap'd packfile -> out_fd without any user-space memcpy!
// Returns: 0=OK, 1=not pure stored stream (caller falls back to inflate_stream), -1=corrupt/IO error.
fn gp_stream_pack_stored_writev(pack, pos, body_end, expect_size, out_fd) {
    if pos + 7 > body_end { return 1; }
    let cmf = load8(pack + pos);
    let flg = load8(pack + pos + 1);
    if (cmf & 15) != 8 || (((cmf << 8) | flg) % 31) != 0 || (flg & 32) != 0 { return -1; }
    if ((load8(pack + pos + 2) >> 1) & 3) != 0 { return 1; }
    // Require seekable fd at offset 0 so mixed-block fallback can cleanly rewind
    if syscall(8, out_fd, 0, 1, 0, 0, 0) != 0 { return 1; }

    // For regular files (btrfs/ext4), let native SSE2 inflate_stream coalesce exact 1 MiB
    // page-aligned writes (avoids unaligned 65535-byte btrfs RMW!), while keeping zero-copy
    // writev() for pipes/stdout/devnull!
    let st_out = g_alloc(144);
    if syscall(5, out_fd, st_out, 0, 0, 0, 0) == 0 && (g_stat_mode(st_out) & 61440) == 32768 {
        return 1;
    }

    let iov = g_alloc(128 * 16);
    let cur = pos + 2;
    let adv_start = ((pos + 4095) / 4096) * 4096;
    let adler = 1;
    let total = 0;
    let bfinal = 0;
    while !bfinal {
        let niov = 0;
        while !bfinal && niov < 128 {
            if cur + 5 > body_end { return -1; }
            let bh = load8(pack + cur);
            let btype = (bh >> 1) & 3;
            if btype != 0 {
                // Rare mixed stream: rewind & truncate fd, let general inflate_stream decode it!
                syscall(8, out_fd, 0, 0, 0, 0, 0);
                syscall(77, out_fd, 0, 0, 0, 0, 0);
                return 1;
            }
            bfinal = bh & 1;
            let blen = g_le16(pack + cur + 1);
            let bnlen = g_le16(pack + cur + 3);
            if ((blen ^ bnlen) & 65535) != 65535 { return -1; }
            cur = cur + 5;
            if cur + blen > body_end { return -1; }
            if blen > 0 {
                adler = g_adler32_update(adler, pack + cur, blen);
                store64(iov + niov * 16, pack + cur);
                store64(iov + niov * 16 + 8, blen);
                niov = niov + 1;
                total = total + blen;
                cur = cur + blen;
            }
        }
        if niov > 0 {
            if gp_writev_all(out_fd, iov, niov) < 0 { return -1; }
        }
        let cur_pg = (cur / 4096) * 4096;
        if cur_pg - adv_start >= 16777216 {
            syscall(28, pack + adv_start, cur_pg - adv_start, 4, 0, 0, 0);
            adv_start = cur_pg;
        }
    }
    if cur + 4 > body_end { return -1; }
    let expect_adler = g_be32(pack + cur) & 0xffffffff;
    let end_pg = ((cur + 4) / 4096) * 4096;
    if end_pg > adv_start && (cur - pos) >= 4194304 {
        syscall(28, pack + adv_start, end_pg - adv_start, 4, 0, 0, 0);
    }
    if (adler & 0xffffffff) != expect_adler || total != expect_size { return -1; }
    return 0;
}

// Stream packed object payload to out_fd / out_buf_opt / out_zs_opt with MADV_DONTNEED sliding window.
fn gp_stream_pack_at_ex(repo, pd, off, out_fd, max_bytes_opt, out_type_p, out_size_p, out_buf_opt, out_zs_opt) {
    let pack = load64(pd + 16);
    let psz = load64(pd + 24);
    if off < 12 || off >= psz - 20 { return g_set_err("pack offset out of bounds"); }

    let pos = off;
    let c = load8(pack + pos);
    pos = pos + 1;
    let otype = (c >> 4) & 7;
    let size = c & 15;
    let shift = 4;
    while (c & 128) != 0 {
        if pos >= psz - 20 { return -1; }
        c = load8(pack + pos);
        pos = pos + 1;
        size = size | ((c & 127) << shift);
        shift = shift + 7;
    }

    let header_only = (out_fd < 0 && !out_buf_opt && !out_zs_opt);
    if otype >= 1 && otype <= 4 {
        if out_type_p { store64(out_type_p, otype); }
        if out_size_p { store64(out_size_p, size); }
        if header_only { return 0; }

        // Zero-copy writev() fast path for large stored-block packed objects!
        if out_fd >= 0 && !out_buf_opt && !out_zs_opt && max_bytes_opt == 0 && size >= 65536 {
            let zrc = gp_stream_pack_stored_writev(pack, pos, psz - 20, size, out_fd);
            if zrc == 0 { return 0; }
            if zrc < 0 { return -1; }
        }

        let need_verify = (max_bytes_opt == 0);
        let is = g_zlib_inflate_stream_new(need_verify);
        if is {
            let out_cap = 524288;
            if max_bytes_opt > 0 && max_bytes_opt < 65536 { out_cap = 16384; }
            else if size >= 1048576 && max_bytes_opt == 0 { out_cap = 1048576; }
            else if size > 0 && size < 65536 { out_cap = 65536; }
            let obuf = g_raw_alloc(out_cap);
            let in_used_p = g_alloc(8);
            let out_len_p = g_alloc(8);
            let body_end = psz - 20;
            let cur = pos;
            let adv_start = ((pos + 4095) / 4096) * 4096;
            let emitted = 0;
            let ok = 1;
            let done = 0;
            let in_step = out_cap + 65536;
            while !done && ok {
                let chunk_in = body_end - cur;
                if chunk_in > in_step { chunk_in = in_step; }
                let st = g_zlib_inflate_stream_step(is, pack + cur, chunk_in, obuf, out_cap, in_used_p, out_len_p);
                let used = load64(in_used_p);
                let olen = load64(out_len_p);
                cur = cur + used;
                if st < 0 {
                    ok = 0;
                } else {
                    if olen > 0 {
                        let take = olen;
                        if max_bytes_opt > 0 && emitted + take > max_bytes_opt {
                            take = max_bytes_opt - emitted;
                        }
                        if take > 0 {
                            if gp_stream_emit(out_fd, out_buf_opt, out_zs_opt, obuf, take) < 0 { ok = 0; }
                            emitted = emitted + take;
                        }
                        if max_bytes_opt > 0 && emitted >= max_bytes_opt { done = 1; }
                    }
                    if st == 0 { done = 1; }
                    else if st == 1 && cur >= body_end { ok = 0; }
                }
                // Sliding MADV_DONTNEED every 8 MiB keeps VmRSS ~14 MiB with minimal TLB shootdowns!
                let cur_pg = (cur / 4096) * 4096;
                if cur_pg - adv_start >= 8388608 {
                    syscall(28, pack + adv_start, cur_pg - adv_start, 4, 0, 0, 0);
                    adv_start = cur_pg;
                }
            }
            let end_pg = (cur / 4096) * 4096;
            if end_pg > adv_start && (cur - pos) >= 4194304 {
                syscall(28, pack + adv_start, end_pg - adv_start, 4, 0, 0, 0);
            }
            g_raw_free(obuf, out_cap);
            g_zlib_inflate_stream_free(is);
            if !ok { return -1; }
            return 0;
        }
    }

    // Delta object (types 6/7) or portable fallback: resolve in memory then emit
    let tmp = g_buf_new(4096);
    let t_p = g_alloc(8);
    let rc = gp_read_at(repo, pd, off, t_p, tmp, 0);
    if rc == 0 {
        if out_type_p { store64(out_type_p, load64(t_p)); }
        if out_size_p { store64(out_size_p, g_buf_len(tmp)); }
        if !header_only {
            let take = g_buf_len(tmp);
            if max_bytes_opt > 0 && take > max_bytes_opt { take = max_bytes_opt; }
            rc = gp_stream_emit(out_fd, out_buf_opt, out_zs_opt, g_buf_data(tmp), take);
        }
    }
    g_buf_free(tmp);
    return rc;
}

fn gp_stream_object_ex(repo, oid20, out_fd, max_bytes_opt, out_type_p, out_size_p, out_buf_opt, out_zs_opt) {
    let packs = git_repo_load_packs(repo);
    let i = 0;
    let n = g_vec_len(packs);
    while i < n {
        let pd = g_vec_get(packs, i);
        let off = gp_idx_find(pd, oid20);
        if off >= 12 {
            return gp_stream_pack_at_ex(repo, pd, off, out_fd, max_bytes_opt, out_type_p, out_size_p, out_buf_opt, out_zs_opt);
        }
        i = i + 1;
    }
    return gp_stream_loose_ex(git_repo_odb_dir(repo), oid20, out_fd, max_bytes_opt, out_type_p, out_size_p, out_buf_opt, out_zs_opt);
}

// ---- Multi-Threaded Bounded-RAM Packfile Indexer (index-pack) ----

// Bounded 128 MiB base-object cache for delta resolution (prevents OOM on multi-GiB packs).
// Cache state struct (48 bytes):
// [0]=cache_mem, [8]=cache_used, [16]=cache_cap, [24]=cache_idxs (g_vec), [32]=inf_ptrs, [40]=inf_lens
fn gp_cache_reset(cs) {
    let idxs = load64(cs + 24);
    let inf_ptrs = load64(cs + 32);
    let n = g_vec_len(idxs);
    let i = 0;
    while i < n {
        let idx = g_vec_get(idxs, i);
        store64(inf_ptrs + idx * 8, 0);
        i = i + 1;
    }
    store64(idxs + 8, 0);
    store64(cs + 8, 0);
    return 0;
}

fn gp_cache_put(cs, idx, data, len, allow_reset) {
    if len > 16777216 { return 0; } // don't evict whole cache for a >16 MiB object
    let need = ((len + 7) / 8) * 8;
    if need < 8 { need = 8; }
    let used = load64(cs + 8);
    let cap = load64(cs + 16);
    if used + need > cap {
        if !allow_reset { return 0; }
        gp_cache_reset(cs);
        used = 0;
    }
    let dst = load64(cs) + used;
    if len > 0 { g_memcpy(dst, data, len); }
    store64(cs + 8, used + need);
    store64(load64(cs + 32) + idx * 8, dst);
    store64(load64(cs + 40) + idx * 8, len);
    g_vec_push(load64(cs + 24), idx);
    return dst;
}

fn gp_bsearch_offset(entries, n, target_off) {
    let lo = 0;
    let hi = n;
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let off = load64(entries + mid * 64);
        if off == target_off { return mid; }
        if off < target_off { lo = mid + 1; } else { hi = mid; }
    }
    return -1;
}

fn gp_ht_insert(ht, mask, entries, idx) {
    let oid = load64(entries + idx * 64 + 32);
    let h = (g_be32(oid) & mask);
    while load64(ht + h * 8) != 0 {
        let cur = load64(ht + h * 8) - 1;
        if g_oid_eq(load64(entries + cur * 64 + 32), oid) { return 0; }
        h = (h + 1) & mask;
    }
    store64(ht + h * 8, idx + 1);
    return 0;
}

fn gp_ht_find(ht, mask, entries, oid20) {
    let h = (g_be32(oid20) & mask);
    while load64(ht + h * 8) != 0 {
        let cur = load64(ht + h * 8) - 1;
        if g_oid_eq(load64(entries + cur * 64 + 32), oid20) { return cur; }
        h = (h + 1) & mask;
    }
    return -1;
}

fn gp_sort_idx_order(order, entries, lo, hi, tmp) {
    if hi - lo <= 1 { return 0; }
    let mid = lo + (hi - lo) / 2;
    gp_sort_idx_order(order, entries, lo, mid, tmp);
    gp_sort_idx_order(order, entries, mid, hi, tmp);
    let i = lo;
    let j = mid;
    let k = lo;
    while i < mid && j < hi {
        let ia = load64(order + i * 8);
        let ib = load64(order + j * 8);
        let oa = load64(entries + ia * 64 + 32);
        let ob = load64(entries + ib * 64 + 32);
        if g_oid_cmp(oa, ob) <= 0 { store64(tmp + k * 8, ia); i = i + 1; }
        else { store64(tmp + k * 8, ib); j = j + 1; }
        k = k + 1;
    }
    while i < mid { store64(tmp + k * 8, load64(order + i * 8)); i = i + 1; k = k + 1; }
    while j < hi { store64(tmp + k * 8, load64(order + j * 8)); j = j + 1; k = k + 1; }
    g_memcpy(order + lo * 8, tmp + lo * 8, (hi - lo) * 8);
    return 0;
}

// Reconstruct an already-resolved entry into out_buf (hits bounded base_cache or re-inflates on miss).
fn gp_reconstruct_entry(raw_pack, pack_buf, n_orig, entries, n_total, ht, mask, idx, cs, out_buf, depth) {
    if depth > 64 { return -1; }
    let inf_ptrs = load64(cs + 32);
    let inf_lens = load64(cs + 40);
    let cached = load64(inf_ptrs + idx * 8);
    if cached != 0 {
        g_buf_clear(out_buf);
        let clen = load64(inf_lens + idx * 8);
        if clen > 0 { g_buf_append(out_buf, cached, clen); }
        return 0;
    }

    let rec = entries + idx * 64;
    let rtype = load64(rec + 16);
    let doff = load64(rec + 48);
    let dend = load64(rec + 56);
    let src_base = raw_pack;
    if idx >= n_orig && pack_buf { src_base = g_buf_data(pack_buf); }

    let dummy_adl = g_alloc(8);
    if rtype >= 1 && rtype <= 4 {
        g_buf_clear(out_buf);
        if g_zlib_inflate_ex(src_base + doff, dend - doff, out_buf, 0, dummy_adl) < 0 { return -1; }
        gp_cache_put(cs, idx, g_buf_data(out_buf), g_buf_len(out_buf), depth == 0);
        return 0;
    }

    if rtype == 6 || rtype == 7 {
        let bidx = -1;
        if rtype == 6 { bidx = gp_bsearch_offset(entries, n_total, load64(rec + 40)); }
        else { bidx = gp_ht_find(ht, mask, entries, load64(rec + 40)); }
        if bidx < 0 || load64(entries + bidx * 64 + 8) == 0 { return -1; }

        let tb = g_buf_new(4096);
        let td = g_buf_new(4096);
        if gp_reconstruct_entry(raw_pack, pack_buf, n_orig, entries, n_total, ht, mask, bidx, cs, tb, depth + 1) < 0 {
            g_buf_free(tb); g_buf_free(td);
            return -1;
        }
        if g_zlib_inflate_ex(src_base + doff, dend - doff, td, 0, dummy_adl) < 0 {
            g_buf_free(tb); g_buf_free(td);
            return -1;
        }
        let rc = git_apply_delta(g_buf_data(tb), g_buf_len(tb), g_buf_data(td), g_buf_len(td), out_buf);
        g_buf_free(tb); g_buf_free(td);
        if rc == 0 {
            gp_cache_put(cs, idx, g_buf_data(out_buf), g_buf_len(out_buf), depth == 0);
        }
        return rc;
    }
    return -1;
}

// Flush a Pass-1 batch [b_lo .. b_hi): parallel CRC32 + Adler-32 + base SHA-1,
// fast in-batch delta resolution while payloads are hot, then evict batch_buf pointers.
fn gp_flush_batch(raw_pack, entries, b_lo, b_hi, use_native, ht, mask, cs, exp_adls, scratch, ov_ptrs, ov_lens) {
    let count = b_hi - b_lo;
    if count <= 0 { return 0; }
    let inf_ptrs = load64(cs + 32);
    let inf_lens = load64(cs + 40);
    let ok = 1;

    if use_native && count >= 64 {
        let tab8 = gn_init_crc_tab8();
        let nthreads = 8;
        if count < 256 { nthreads = 4; }
        let err_flag = g_alloc(8);
        store64(err_flag, 0);
        let ths = g_alloc(nthreads * 8);
        let descs = g_alloc(nthreads * 128);
        let chunk = (count + nthreads - 1) / nthreads;
        let t = 0;
        while t < nthreads {
            let lo = b_lo + t * chunk;
            let hi = lo + chunk;
            if hi > b_hi { hi = b_hi; }
            if lo < hi {
                let d = descs + t * 128;
                store64(d + 0, raw_pack);
                store64(d + 8, entries);
                store64(d + 16, lo);
                store64(d + 24, hi);
                store64(d + 32, tab8);
                store64(d + 40, gn_k_sha1_blocks);
                store64(d + 48, gn_k_crc32_sb8);
                store64(d + 56, gn_k_adler32);
                store64(d + 64, inf_ptrs);
                store64(d + 72, inf_lens);
                store64(d + 80, exp_adls);
                store64(d + 88, err_flag);
                store64(ths + t * 8, gn_thread_start(gn_k_pack_verify, d));
            } else {
                store64(ths + t * 8, 0);
            }
            t = t + 1;
        }
        t = 0;
        while t < nthreads {
            let h = load64(ths + t * 8);
            if h { gn_thread_join(h); }
            t = t + 1;
        }
        if load64(err_flag) != 0 { ok = 0; }
    } else {
        let k = b_lo;
        while k < b_hi && ok {
            let rec = entries + k * 64;
            let eoff = load64(rec);
            let eend = load64(rec + 56);
            store64(rec + 24, g_crc32(raw_pack + eoff, eend - eoff));
            let idata = load64(inf_ptrs + k * 8);
            let ilen = load64(inf_lens + k * 8);
            if g_adler32(idata, ilen) != load64(exp_adls + k * 8) { ok = 0; }
            else {
                let otype = load64(rec + 16);
                if otype >= 1 && otype <= 4 {
                    g_oid_hash_object(git_type_name(otype), idata, ilen, load64(rec + 32));
                    store64(rec + 8, otype);
                }
            }
            k = k + 1;
        }
    }

    if !ok { return -1; }

    // Insert all resolved base entries from this batch into OID hash table
    let k = b_lo;
    while k < b_hi {
        if load64(entries + k * 64 + 8) > 0 {
            gp_ht_insert(ht, mask, entries, k);
        }
        k = k + 1;
    }

    // Fast in-batch delta resolution: resolve any delta whose base is currently hot in batch_buf or base_cache!
    k = b_lo;
    while k < b_hi && ok {
        let rec = entries + k * 64;
        if load64(rec + 8) == 0 {
            let rtype = load64(rec + 16);
            let bidx = -1;
            if rtype == 6 {
                bidx = gp_bsearch_offset(entries, b_hi, load64(rec + 40));
            } else if rtype == 7 {
                bidx = gp_ht_find(ht, mask, entries, load64(rec + 40));
            }
            if bidx >= 0 && load64(entries + bidx * 64 + 8) > 0 && load64(inf_ptrs + bidx * 8) != 0 {
                let bdata = load64(inf_ptrs + bidx * 8);
                let blen = load64(inf_lens + bidx * 8);
                let ddata = load64(inf_ptrs + k * 8);
                let dlen = load64(inf_lens + k * 8);
                if git_apply_delta(bdata, blen, ddata, dlen, scratch) < 0 {
                    ok = 0;
                } else {
                    let rt = load64(entries + bidx * 64 + 8);
                    let rlen = g_buf_len(scratch);
                    g_oid_hash_object(git_type_name(rt), g_buf_data(scratch), rlen, load64(rec + 32));
                    store64(rec + 8, rt);
                    gp_ht_insert(ht, mask, entries, k);
                    // Replace batch delta ptr with cached reconstructed object (or 0 if >16MiB)
                    store64(inf_ptrs + k * 8, 0);
                    gp_cache_put(cs, k, g_buf_data(scratch), rlen, 1);
                }
            }
        }
        k = k + 1;
    }

    // Evict all pointers belonging to batch_buf / overflow (leaving only base_cache entries intact!)
    let cmem = load64(cs);
    let cend = cmem + load64(cs + 16);
    k = b_lo;
    while k < b_hi {
        let p = load64(inf_ptrs + k * 8);
        if p != 0 && (p < cmem || p >= cend) {
            store64(inf_ptrs + k * 8, 0);
        }
        k = k + 1;
    }

    let oi = 0;
    let on = g_vec_len(ov_ptrs);
    while oi < on {
        g_raw_free(g_vec_get(ov_ptrs, oi), g_vec_get(ov_lens, oi));
        oi = oi + 1;
    }
    store64(ov_ptrs + 8, 0);
    store64(ov_lens + 8, 0);

    if !ok { return -1; }
    return 0;
}

// Zero-userspace-copy atomic file copier using Linux copy_file_range (reflink on btrfs/xfs!)
// Falls back to constant 512 KiB read/write loop on filesystems without copy_file_range.
fn gp_copy_file_atomic(src_path, dst_path, mode) {
    let sfd = syscall(2, src_path, 0, 0, 0, 0, 0);
    if sfd < 0 { return -1; }
    let pid = syscall(39, 0, 0, 0, 0, 0, 0);
    let tmp = g_strjoin3(dst_path, ".tmp.", g_i64_to_str(pid));
    let dfd = syscall(2, tmp, 577, mode, 0, 0, 0);
    if dfd < 0 { syscall(3, sfd, 0, 0, 0, 0, 0); return -1; }

    let ok = 1;
    let use_rw = 0;
    let done = 0;
    while !done && !use_rw && ok {
        let n = syscall(326, sfd, 0, dfd, 0, 1073741824, 0); // copy_file_range (up to 1 GiB/call)
        if n == -4 { n = 0; }
        else if n == 0 { done = 1; }
        else if n < 0 { use_rw = 1; }
    }
    if use_rw && ok {
        let cbuf = g_raw_alloc(524288);
        if !cbuf { ok = 0; }
        else {
            while !done && ok {
                let nr = syscall(0, sfd, cbuf, 524288, 0, 0, 0);
                if nr == -4 { nr = 0; }
                else if nr < 0 { ok = 0; }
                else if nr == 0 { done = 1; }
                else if g_write_all(dfd, cbuf, nr) < 0 { ok = 0; }
            }
            g_raw_free(cbuf, 524288);
        }
    }
    syscall(3, sfd, 0, 0, 0, 0, 0);
    syscall(3, dfd, 0, 0, 0, 0, 0);
    if !ok { g_unlink(tmp); return -1; }
    if g_rename(tmp, dst_path) < 0 { g_unlink(tmp); return -1; }
    return 0;
}

// Chunked low-RSS file writer (avoids re-faulting 288 MiB mmap into VmRSS during pack copy!)
fn gp_write_file_chunked_atomic(path, ptr, len, is_mmap, mode) {
    let pid = syscall(39, 0, 0, 0, 0, 0, 0);
    let tmp = g_strjoin3(path, ".tmp.", g_i64_to_str(pid));
    let fd = syscall(2, tmp, 577, mode, 0, 0, 0);
    if fd < 0 { return fd; }
    let off = 0;
    let ok = 1;
    while off < len && ok {
        let take = len - off;
        if take > 1048576 { take = 1048576; }
        if g_write_all(fd, ptr + off, take) < 0 { ok = 0; }
        if is_mmap && take >= 4096 {
            let p0 = ((off + 4095) / 4096) * 4096;
            let p1 = ((off + take) / 4096) * 4096;
            if p1 > p0 { syscall(28, ptr + p0, p1 - p0, 4, 0, 0, 0); }
        }
        off = off + take;
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    if !ok { g_unlink(tmp); return -1; }
    if g_rename(tmp, path) < 0 { g_unlink(tmp); return -1; }
    return 0;
}

// Shared Pass-2 delta resolver + .idx v2 writer + pack installer
// Used by both offline gp_index_pack_core and live overlapped git_pack_stream_finish!
fn gp_finalize_pack_and_idx(repo, raw_pack, raw_len, is_mmap, src_file_path, rename_in_place,
                            n_orig, max_n, entries, oids_arr, ht, mask, cs, calc_sha, scratch, out_pack_oid) {
    let inf_ptrs = load64(cs + 32);
    let adler_p = g_alloc(8);
    let pack_buf = 0; // Lazily allocated ONLY if thin-pack external bases need appending!
    let n_total = n_orig;
    let ok = 1;

    // Quick check whether any entries remain unresolved after Pass 1
    let has_unres = 0;
    let i = 0;
    while i < n_orig && !has_unres {
        if load64(entries + i * 64 + 8) == 0 { has_unres = 1; }
        i = i + 1;
    }

    let unresolved = has_unres;
    let own_mm = 0;
    if has_unres {
        if !raw_pack && src_file_path {
            let sz_p = g_alloc(8);
            raw_pack = gp_mmap_ro(src_file_path, sz_p);
            if !raw_pack { ok = 0; }
            else { raw_len = load64(sz_p); is_mmap = 1; own_mm = 1; }
        }
        let base_tmp = g_buf_new(65536);
        let delta_tmp = g_buf_new(65536);
        let changed = 1;
        let try_ext = 0;
        while unresolved && (changed || !try_ext) && ok {
            if !changed { try_ext = 1; }
            unresolved = 0;
            changed = 0;
            i = 0;
            while i < n_total && ok {
                let rec = entries + i * 64;
                if load64(rec + 8) == 0 {
                    let rtype = load64(rec + 16);
                    let bidx = -1;
                    if rtype == 6 {
                        bidx = gp_bsearch_offset(entries, n_total, load64(rec + 40));
                        if bidx >= 0 && load64(entries + bidx * 64 + 8) == 0 { bidx = -1; }
                    } else if rtype == 7 {
                        let boid = load64(rec + 40);
                        bidx = gp_ht_find(ht, mask, entries, boid);
                        if bidx < 0 && try_ext {
                            let ext_buf = g_buf_new(4096);
                            let ext_type_p = g_alloc(8);
                            if gp_read_any_pack_or_loose(repo, boid, ext_type_p, ext_buf, 0) == 0 {
                                if n_total >= max_n {
                                    ok = 0;
                                } else {
                                    if !pack_buf {
                                        pack_buf = g_buf_new(raw_len + 65536);
                                        g_buf_append(pack_buf, raw_pack, raw_len - 20);
                                    }
                                    let ext_off = g_buf_len(pack_buf);
                                    let et = load64(ext_type_p);
                                    gp_write_entry_header(pack_buf, et, g_buf_len(ext_buf));
                                    let ext_doff = g_buf_len(pack_buf);
                                    g_zlib_deflate(g_buf_data(ext_buf), g_buf_len(ext_buf), pack_buf);
                                    let ext_end = g_buf_len(pack_buf);
                                    let ecrc = g_crc32(g_buf_data(pack_buf) + ext_off, ext_end - ext_off);
                                    let erec = entries + n_total * 64;
                                    store64(erec, ext_off);
                                    store64(erec + 8, et);
                                    store64(erec + 16, et);
                                    store64(erec + 24, ecrc);
                                    let eoid = oids_arr + n_total * 24;
                                    g_oid_copy(eoid, boid);
                                    store64(erec + 32, eoid);
                                    store64(erec + 40, 0);
                                    store64(erec + 48, ext_doff);
                                    store64(erec + 56, ext_end);
                                    store64(inf_ptrs + n_total * 8, 0);
                                    gp_cache_put(cs, n_total, g_buf_data(ext_buf), g_buf_len(ext_buf), 1);
                                    gp_ht_insert(ht, mask, entries, n_total);
                                    bidx = n_total;
                                    n_total = n_total + 1;
                                    changed = 1;
                                }
                            }
                            g_buf_free(ext_buf);
                        }
                    }
                    if bidx >= 0 && ok {
                        if gp_reconstruct_entry(raw_pack, pack_buf, n_orig, entries, n_total, ht, mask, bidx, cs, base_tmp, 0) < 0 {
                            ok = 0;
                        } else {
                            g_buf_clear(delta_tmp);
                            let doff = load64(rec + 48);
                            let dend = load64(rec + 56);
                            if g_zlib_inflate_ex(raw_pack + doff, dend - doff, delta_tmp, 0, adler_p) < 0 {
                                ok = 0;
                            } else if git_apply_delta(g_buf_data(base_tmp), g_buf_len(base_tmp), g_buf_data(delta_tmp), g_buf_len(delta_tmp), scratch) < 0 {
                                ok = 0;
                            } else {
                                let rlen = g_buf_len(scratch);
                                let rt = load64(entries + bidx * 64 + 8);
                                store64(rec + 8, rt);
                                g_oid_hash_object(git_type_name(rt), g_buf_data(scratch), rlen, load64(rec + 32));
                                gp_ht_insert(ht, mask, entries, i);
                                store64(inf_ptrs + i * 8, 0);
                                gp_cache_put(cs, i, g_buf_data(scratch), rlen, 1);
                                changed = 1;
                            }
                        }
                    } else {
                        unresolved = 1;
                    }
                }
                i = i + 1;
            }
        }
        g_buf_free(base_tmp);
        g_buf_free(delta_tmp);
        if is_mmap && raw_pack && raw_len >= 4096 {
            syscall(28, raw_pack, (raw_len / 4096) * 4096, 4, 0, 0, 0);
        }
    }

    // Free base cache & hash table BEFORE building .idx v2 (minimizes peak RSS!)
    g_raw_free(load64(cs), load64(cs + 16));
    g_vec_free(load64(cs + 24));
    g_raw_free(load64(cs + 32), max_n * 8);
    g_raw_free(load64(cs + 40), max_n * 8);
    g_raw_free(ht, (mask + 1) * 8);
    g_buf_free(scratch);

    if !ok || unresolved {
        if own_mm && raw_pack { syscall(11, raw_pack, raw_len, 0, 0, 0, 0); }
        g_raw_free(entries, max_n * 64);
        g_raw_free(oids_arr, max_n * 24);
        if pack_buf { g_buf_free(pack_buf); }
        return g_set_err("cannot resolve all packfile deltas");
    }

    let final_pack_ptr = raw_pack;
    let final_pack_len = raw_len;
    let final_pack_sha = calc_sha;
    let final_is_mmap = is_mmap;
    if pack_buf {
        g_put_be32(g_buf_data(pack_buf) + 8, n_total);
        final_pack_sha = g_alloc(24);
        g_sha1(g_buf_data(pack_buf), g_buf_len(pack_buf), final_pack_sha);
        g_buf_append(pack_buf, final_pack_sha, 20);
        final_pack_ptr = g_buf_data(pack_buf);
        final_pack_len = g_buf_len(pack_buf);
        final_is_mmap = 0;
    }

    // Sort object indices by 20-byte OID for .idx v2
    let order = g_raw_alloc(n_total * 8);
    let stmp = g_raw_alloc(n_total * 8);
    i = 0;
    while i < n_total { store64(order + i * 8, i); i = i + 1; }
    gp_sort_idx_order(order, entries, 0, n_total, stmp);
    g_raw_free(stmp, n_total * 8);

    // Build .idx v2 file
    let idx_buf = g_buf_new(1032 + n_total * 28 + 64);
    g_buf_push(idx_buf, 255); g_buf_push(idx_buf, 116); g_buf_push(idx_buf, 79); g_buf_push(idx_buf, 99);
    g_buf_put_u32be(idx_buf, 2);

    let cur = 0;
    let b = 0;
    while b < 256 {
        while cur < n_total && load8(load64(entries + load64(order + cur * 8) * 64 + 32)) <= b {
            cur = cur + 1;
        }
        g_buf_put_u32be(idx_buf, cur);
        b = b + 1;
    }

    i = 0;
    while i < n_total {
        let ei = load64(order + i * 8);
        g_buf_append(idx_buf, load64(entries + ei * 64 + 32), 20);
        i = i + 1;
    }

    i = 0;
    while i < n_total {
        let ei = load64(order + i * 8);
        g_buf_put_u32be(idx_buf, load64(entries + ei * 64 + 24));
        i = i + 1;
    }

    let large_offs = g_vec_new(8);
    i = 0;
    while i < n_total {
        let ei = load64(order + i * 8);
        let off = load64(entries + ei * 64);
        if off >= 2147483648 {
            let lidx = g_vec_len(large_offs);
            g_vec_push(large_offs, off);
            g_buf_put_u32be(idx_buf, lidx | 0x80000000);
        } else {
            g_buf_put_u32be(idx_buf, off);
        }
        i = i + 1;
    }
    i = 0;
    while i < g_vec_len(large_offs) {
        let loff = g_vec_get(large_offs, i);
        g_buf_put_u32be(idx_buf, (loff >> 32) & 0xffffffff);
        g_buf_put_u32be(idx_buf, loff & 0xffffffff);
        i = i + 1;
    }
    g_vec_free(large_offs);

    g_buf_append(idx_buf, final_pack_sha, 20);
    let idx_sha = g_alloc(24);
    g_sha1(g_buf_data(idx_buf), g_buf_len(idx_buf), idx_sha);
    g_buf_append(idx_buf, idx_sha, 20);

    let pack_dir = g_path_join(git_repo_odb_dir(repo), "pack");
    g_mkdir_p(pack_dir, 493);
    let phex = g_oid_hex_alloc(final_pack_sha);
    let pack_path = g_path_join(pack_dir, g_strjoin3("pack-", phex, ".pack"));
    let idx_path = g_path_join(pack_dir, g_strjoin3("pack-", phex, ".idx"));

    if own_mm && raw_pack {
        syscall(11, raw_pack, raw_len, 0, 0, 0, 0);
        raw_pack = 0;
    }

    let rc = 0;
    if rename_in_place && src_file_path && !pack_buf {
        if g_rename(src_file_path, pack_path) < 0 {
            if !final_pack_ptr {
                let sz_p = g_alloc(8);
                let mm2 = gp_mmap_ro(src_file_path, sz_p);
                if mm2 {
                    rc = gp_write_file_chunked_atomic(pack_path, mm2, load64(sz_p), 1, 420);
                    syscall(11, mm2, load64(sz_p), 0, 0, 0, 0);
                } else { rc = -1; }
            } else {
                rc = gp_write_file_chunked_atomic(pack_path, final_pack_ptr, final_pack_len, final_is_mmap, 420);
            }
            if rc == 0 { g_unlink(src_file_path); }
        }
    } else if src_file_path && !pack_buf {
        rc = gp_copy_file_atomic(src_file_path, pack_path, 420);
        if rc == 0 && rename_in_place { g_unlink(src_file_path); }
    } else {
        rc = gp_write_file_chunked_atomic(pack_path, final_pack_ptr, final_pack_len, final_is_mmap, 420);
        if rc == 0 && rename_in_place && src_file_path { g_unlink(src_file_path); }
    }
    if rc == 0 {
        rc = g_write_file_atomic(idx_path, g_buf_data(idx_buf), g_buf_len(idx_buf), 420);
    }

    g_raw_free(order, n_total * 8);
    g_raw_free(entries, max_n * 64);
    g_raw_free(oids_arr, max_n * 24);
    if pack_buf { g_buf_free(pack_buf); }
    g_buf_free(idx_buf);

    if rc < 0 { return g_set_err("cannot write pack/idx files"); }
    git_repo_reload_packs(repo);
    if out_pack_oid { g_oid_copy(out_pack_oid, final_pack_sha); }
    return 0;
}

fn gp_index_pack_core(repo, raw_pack, raw_len, is_mmap, src_file_path, rename_in_place, out_pack_oid) {
    if raw_len < 32 { return g_set_err("packfile too small"); }
    if g_memcmp(raw_pack, "PACK", 4) != 0 { return g_set_err("invalid packfile header"); }
    let ver = g_be32(raw_pack + 4);
    if ver != 2 && ver != 3 { return g_set_err("unsupported packfile version"); }

    let n_orig = g_be32(raw_pack + 8);
    let body_end = raw_len - 20;
    let pack_sha_ctx = g_alloc(128);
    g_sha1_init(pack_sha_ctx);
    let calc_sha = g_alloc(24);

    if n_orig == 0 {
        g_sha1(raw_pack, body_end, calc_sha);
        if !g_oid_eq(calc_sha, raw_pack + body_end) {
            return g_set_err("packfile SHA-1 checksum mismatch");
        }
        if out_pack_oid { g_oid_copy(out_pack_oid, calc_sha); }
        return 0;
    }

    let use_native = gn_init();
    let max_n = n_orig * 2 + 64;
    let entries = g_raw_alloc(max_n * 64);
    let oids_arr = g_raw_alloc(max_n * 24);
    let inf_ptrs = g_raw_alloc(max_n * 8);
    let inf_lens = g_raw_alloc(max_n * 8);
    let exp_adls = g_raw_alloc(max_n * 8);

    let batch_cap = 16777216; // 16 MiB reusable batch inflate buffer (low RSS!)
    let batch_buf = g_raw_alloc(batch_cap);
    let cache_cap = 33554432; // 32 MiB bounded delta base cache
    let cache_mem = g_raw_alloc(cache_cap);
    let cache_idxs = g_vec_new(1024);
    let cs = g_alloc(48);
    store64(cs + 0, cache_mem);
    store64(cs + 8, 0);
    store64(cs + 16, cache_cap);
    store64(cs + 24, cache_idxs);
    store64(cs + 32, inf_ptrs);
    store64(cs + 40, inf_lens);

    let ht_cap = 16;
    while ht_cap < max_n * 2 { ht_cap = ht_cap * 2; }
    let ht = g_raw_alloc(ht_cap * 8);
    let mask = ht_cap - 1;

    // Pass 1: Bounded-RAM batched scan + incremental SHA-1 + MADV_DONTNEED sliding window (<90 MiB RSS!)
    let scratch = g_buf_new(16384);
    let ov_ptrs = g_vec_new(16);
    let ov_lens = g_vec_new(16);
    let consumed_p = g_alloc(8);
    let adler_p = g_alloc(8);
    let olen_p = g_alloc(8);
    let pos = 12;
    let sha_done = 0;
    let advise_done = 0;
    let batch_start = 0;
    let batch_used = 0;
    let batch_count = 0;
    let i = 0;
    let ok = 1;
    while i < n_orig && ok {
        let entry_off = pos;
        if pos >= body_end { ok = 0; }
        else {
            let c = load8(raw_pack + pos);
            pos = pos + 1;
            let otype = (c >> 4) & 7;
            let sz = c & 15;
            let shift = 4;
            while (c & 128) != 0 && pos < body_end {
                c = load8(raw_pack + pos);
                pos = pos + 1;
                sz = sz | ((c & 127) << shift);
                shift = shift + 7;
            }
            let base_ref = 0;
            if otype == 6 {
                c = load8(raw_pack + pos);
                pos = pos + 1;
                let rel = c & 127;
                while (c & 128) != 0 && pos < body_end {
                    rel = rel + 1;
                    c = load8(raw_pack + pos);
                    pos = pos + 1;
                    rel = (rel << 7) | (c & 127);
                }
                base_ref = entry_off - rel;
            } else if otype == 7 {
                // Copy 20B base OID so madvise(MADV_DONTNEED) never re-faults raw_pack for REF_DELTA lookup
                let br = g_alloc(24);
                g_oid_copy(br, raw_pack + pos);
                base_ref = br;
                pos = pos + 20;
            }
            let data_off = pos;

            // Flush current batch before overflowing 16 MiB or 2048 objects (or before a >16 MiB huge object)!
            let is_huge_base = (use_native && otype >= 1 && otype <= 4 && sz > 16777216);
            if batch_count > 0 && (is_huge_base || batch_used + sz + 512 > batch_cap || batch_count >= 2048) {
                if gp_flush_batch(raw_pack, entries, batch_start, i, use_native, ht, mask, cs, exp_adls, scratch, ov_ptrs, ov_lens) < 0 {
                    ok = 0;
                } else {
                    // Incrementally hash pack bytes while hot in L3, then drop PTEs from VmRSS!
                    if entry_off > sha_done {
                        g_sha1_update(pack_sha_ctx, raw_pack + sha_done, entry_off - sha_done);
                        sha_done = entry_off;
                    }
                    if is_mmap {
                        let pend = (sha_done / 4096) * 4096;
                        if pend > advise_done {
                            syscall(28, raw_pack + advise_done, pend - advise_done, 4, 0, 0, 0);
                            advise_done = pend;
                        }
                    }
                }
                batch_start = i;
                batch_used = 0;
                batch_count = 0;
            }

            if ok && is_huge_base {
                // Constant-RAM streaming inflate + SHA-1 + CRC32 + MADV_DONTNEED for >16 MiB base objects!
                let is = g_zlib_inflate_stream_new(1);
                if !is {
                    ok = 0;
                } else {
                    if data_off > sha_done {
                        g_sha1_update(pack_sha_ctx, raw_pack + sha_done, data_off - sha_done);
                        sha_done = data_off;
                    }
                    let obj_sha = g_alloc(128);
                    g_sha1_init(obj_sha);
                    let ohdr = g_strjoin3(git_type_name(otype), " ", g_i64_to_str(sz));
                    g_sha1_update(obj_sha, ohdr, g_strlen(ohdr) + 1);
                    let hcrc = g_crc32(raw_pack + entry_off, data_off - entry_off);
                    let obuf = g_raw_alloc(262144);
                    let cur = data_off;
                    let hdone = 0;
                    while !hdone && ok {
                        let cin = body_end - cur;
                        if cin > 262144 { cin = 262144; }
                        let st = g_zlib_inflate_stream_step(is, raw_pack + cur, cin, obuf, 262144, consumed_p, olen_p);
                        let used = load64(consumed_p);
                        let olen = load64(olen_p);
                        if used > 0 {
                            hcrc = g_crc32_update(hcrc, raw_pack + cur, used);
                            g_sha1_update(pack_sha_ctx, raw_pack + cur, used);
                            cur = cur + used;
                            sha_done = cur;
                        }
                        if olen > 0 {
                            g_sha1_update(obj_sha, obuf, olen);
                        }
                        if st < 0 { ok = 0; }
                        else if st == 0 { hdone = 1; }
                        else if st == 1 && cur >= body_end { ok = 0; }

                        if is_mmap {
                            let pend = (sha_done / 4096) * 4096;
                            if pend - advise_done >= 524288 {
                                syscall(28, raw_pack + advise_done, pend - advise_done, 4, 0, 0, 0);
                                advise_done = pend;
                            }
                        }
                    }
                    let h_ilen = g_zlib_inflate_stream_total_out(is);
                    g_raw_free(obuf, 262144);
                    g_zlib_inflate_stream_free(is);
                    if ok && h_ilen != sz { ok = 0; }
                    if ok {
                        pos = cur;
                        let oid_dst = oids_arr + i * 24;
                        g_sha1_final(obj_sha, oid_dst);
                        store64(inf_ptrs + i * 8, 0);
                        store64(inf_lens + i * 8, h_ilen);
                        store64(exp_adls + i * 8, 0);
                        let rec = entries + i * 64;
                        store64(rec, entry_off);
                        store64(rec + 8, otype);
                        store64(rec + 16, otype);
                        store64(rec + 24, hcrc);
                        store64(rec + 32, oid_dst);
                        store64(rec + 40, 0);
                        store64(rec + 48, data_off);
                        store64(rec + 56, pos);
                        gp_ht_insert(ht, mask, entries, i);
                        batch_start = i + 1;
                        batch_used = 0;
                        batch_count = 0;
                        if is_mmap {
                            let pend = (sha_done / 4096) * 4096;
                            if pend > advise_done {
                                syscall(28, raw_pack + advise_done, pend - advise_done, 4, 0, 0, 0);
                                advise_done = pend;
                            }
                        }
                    }
                }
            } else if ok {
                let dst_mem = 0;
                let ilen = 0;
                let direct_done = 0;
                if use_native && batch_used + sz + 512 <= batch_cap {
                    let rc_dir = g_zlib_inflate_to_ptr(raw_pack + pos, body_end - pos, batch_buf + batch_used, batch_cap - batch_used, olen_p, consumed_p, adler_p);
                    if rc_dir == 0 {
                        dst_mem = batch_buf + batch_used;
                        ilen = load64(olen_p);
                        let adv = ((ilen + 7) / 8) * 8;
                        if adv < 8 { adv = 8; }
                        batch_used = batch_used + adv;
                        pos = pos + load64(consumed_p);
                        direct_done = 1;
                    } else if rc_dir < 0 {
                        ok = 0;
                    }
                }
                if ok && !direct_done {
                    g_buf_clear(scratch);
                    if !g_buf_reserve(scratch, sz + 268) { ok = 0; }
                    else if g_zlib_inflate_ex(raw_pack + pos, body_end - pos, scratch, consumed_p, adler_p) < 0 {
                        ok = 0;
                    } else {
                        pos = pos + load64(consumed_p);
                        ilen = g_buf_len(scratch);
                        let adv = ((ilen + 7) / 8) * 8;
                        if adv < 8 { adv = 8; }
                        if batch_used + adv <= batch_cap {
                            dst_mem = batch_buf + batch_used;
                            batch_used = batch_used + adv;
                        } else {
                            let ov_sz = ilen;
                            if ov_sz < 4096 { ov_sz = 4096; }
                            dst_mem = g_raw_alloc(ov_sz);
                            if !dst_mem { ok = 0; }
                            else {
                                g_vec_push(ov_ptrs, dst_mem);
                                g_vec_push(ov_lens, ov_sz);
                            }
                        }
                        if ok && ilen > 0 { g_memcpy(dst_mem, g_buf_data(scratch), ilen); }
                    }
                }
                if ok {
                    store64(inf_ptrs + i * 8, dst_mem);
                    store64(inf_lens + i * 8, ilen);
                    store64(exp_adls + i * 8, load64(adler_p));

                    let rec = entries + i * 64;
                    store64(rec, entry_off);
                    store64(rec + 8, 0);
                    store64(rec + 16, otype);
                    store64(rec + 24, 0);
                    store64(rec + 32, oids_arr + i * 24);
                    store64(rec + 40, base_ref);
                    store64(rec + 48, data_off);
                    store64(rec + 56, pos);
                    batch_count = batch_count + 1;
                }
            }
        }
        i = i + 1;
    }

    if ok && batch_count > 0 {
        if gp_flush_batch(raw_pack, entries, batch_start, n_orig, use_native, ht, mask, cs, exp_adls, scratch, ov_ptrs, ov_lens) < 0 {
            ok = 0;
        }
    }
    if ok && body_end > sha_done {
        g_sha1_update(pack_sha_ctx, raw_pack + sha_done, body_end - sha_done);
        sha_done = body_end;
    }
    g_sha1_final(pack_sha_ctx, calc_sha);
    if ok && !g_oid_eq(calc_sha, raw_pack + body_end) {
        ok = 0;
        g_set_err("packfile SHA-1 checksum mismatch");
    }
    if is_mmap && raw_len >= 4096 {
        syscall(28, raw_pack, (raw_len / 4096) * 4096, 4, 0, 0, 0);
    }

    // Free batch_buf & overflow trackers immediately after Pass 1!
    let oi = 0;
    while oi < g_vec_len(ov_ptrs) {
        g_raw_free(g_vec_get(ov_ptrs, oi), g_vec_get(ov_lens, oi));
        oi = oi + 1;
    }
    g_vec_free(ov_ptrs);
    g_vec_free(ov_lens);
    g_raw_free(batch_buf, batch_cap);
    g_raw_free(exp_adls, max_n * 8);

    if !ok || pos != body_end {
        g_raw_free(cache_mem, cache_cap);
        g_vec_free(cache_idxs);
        g_raw_free(entries, max_n * 64);
        g_raw_free(oids_arr, max_n * 24);
        g_raw_free(inf_ptrs, max_n * 8);
        g_raw_free(inf_lens, max_n * 8);
        g_raw_free(ht, ht_cap * 8);
        g_buf_free(scratch);
        if !g_err_msg { return g_set_err("packfile entry scan failed"); }
        return -1;
    }

    return gp_finalize_pack_and_idx(repo, raw_pack, raw_len, is_mmap, src_file_path, rename_in_place,
        n_orig, max_n, entries, oids_arr, ht, mask, cs, calc_sha, scratch, out_pack_oid);
}

fn git_pack_index_and_install(repo, raw_pack, raw_len, out_pack_oid) {
    return gp_index_pack_core(repo, raw_pack, raw_len, 0, 0, 0, out_pack_oid);
}

fn git_pack_index_file(repo, pack_path, rename_in_place, out_pack_oid) {
    let sz_p = g_alloc(8);
    let mm = gp_mmap_ro(pack_path, sz_p);
    if !mm { return g_set_err("cannot mmap packfile"); }
    let sz = load64(sz_p);
    let rc = gp_index_pack_core(repo, mm, sz, 1, pack_path, rename_in_place, out_pack_oid);
    syscall(11, mm, sz, 0, 0, 0, 0);
    return rc;
}

// ---- Live Overlapped Streaming Pack Indexer (for HTTPS clone/fetch) ----
// Streams raw PACK bytes straight from network to disk WHILE concurrently running
// incremental SHA-1, zlib inflate, CRC32, and async double-buffered 8-thread verify!
// Total RAM during a 288 MiB Linux kernel download + index-pack: <85 MiB!
//
// Stream state `ps` (352 bytes):
// [0]=repo, [8]=tmp_pack_path, [16]=pack_fd, [24]=wbuf(256KiB), [32]=wused, [40]=total_bytes
// [48]=pack_sha_ctx(128B), [56]=hold20(24B), [64]=hold_len
// [72]=in_buf, [80]=in_cap, [88]=in_len, [96]=in_pos, [104]=in_file_off, [112]=min_need
// [120]=header_parsed, [128]=n_orig, [136]=max_n, [144]=parsed_i, [152]=use_native
// [160]=entries, [168]=oids_arr, [176]=inf_ptrs, [184]=inf_lens, [192]=exp_adls
// [200]=ht, [208]=mask, [216]=cs(48B), [224]=scratch(g_buf)
// [232]=batch_buf0(8MiB), [240]=batch_buf1(8MiB), [248]=cur_buf_idx(0/1)
// [256]=batch_start, [264]=batch_used, [272]=batch_count
// [280]=cur_ov_ptrs, [288]=cur_ov_lens, [296]=bg_ov_ptrs, [304]=bg_ov_lens
// [312]=bg_active, [320]=bg_lo, [328]=bg_hi, [336]=bg_ths(64B), [344]=bg_descs(1024B)
// [352]=bg_err_flag(8B), [360]=failed, [368]=tmp_3u64(24B: olen, cons, adl)

fn gp_stream_wflush(ps) {
    let wused = load64(ps + 32);
    if wused <= 0 { return 0; }
    if g_write_all(load64(ps + 16), load64(ps + 24), wused) < 0 {
        store64(ps + 360, 1);
        return g_set_err("failed writing streamed packfile");
    }
    store64(ps + 32, 0);
    return 0;
}

fn gp_stream_write_disk(ps, ptr, len) {
    if len <= 0 || load64(ps + 360) { return 0; }
    let wbuf = load64(ps + 24);
    let wused = load64(ps + 32);
    let off = 0;
    while off < len {
        let rem = len - off;
        if wused == 0 && rem >= 262144 {
            if g_write_all(load64(ps + 16), ptr + off, rem) < 0 {
                store64(ps + 360, 1);
                return g_set_err("failed writing streamed packfile");
            }
            off = len;
        } else {
            let space = 262144 - wused;
            let take = rem;
            if take > space { take = space; }
            g_memcpy(wbuf + wused, ptr + off, take);
            wused = wused + take;
            off = off + take;
            store64(ps + 32, wused);
            if wused >= 262144 {
                if gp_stream_wflush(ps) < 0 { return -1; }
                wused = 0;
            }
        }
    }
    return 0;
}

fn gp_stream_join_bg(ps) {
    if !load64(ps + 312) { return 0; }
    let bg_lo = load64(ps + 320);
    let bg_hi = load64(ps + 328);
    let ths = load64(ps + 336);
    let t = 0;
    while t < 8 {
        let h = load64(ths + t * 8);
        if h { gn_thread_join(h); store64(ths + t * 8, 0); }
        t = t + 1;
    }
    store64(ps + 312, 0);

    let ok = (load64(load64(ps + 352)) == 0);
    let entries = load64(ps + 160);
    let ht = load64(ps + 200);
    let mask = load64(ps + 208);
    let cs = load64(ps + 216);
    let inf_ptrs = load64(ps + 176);
    let inf_lens = load64(ps + 184);
    let scratch = load64(ps + 224);

    if ok {
        let k = bg_lo;
        while k < bg_hi {
            if load64(entries + k * 64 + 8) > 0 { gp_ht_insert(ht, mask, entries, k); }
            k = k + 1;
        }
        // In-batch fast delta pass while batch_buf payloads are still hot!
        k = bg_lo;
        while k < bg_hi && ok {
            let rec = entries + k * 64;
            if load64(rec + 8) == 0 {
                let rtype = load64(rec + 16);
                let bidx = -1;
                if rtype == 6 { bidx = gp_bsearch_offset(entries, bg_hi, load64(rec + 40)); }
                else if rtype == 7 { bidx = gp_ht_find(ht, mask, entries, load64(rec + 40)); }
                if bidx >= 0 && load64(entries + bidx * 64 + 8) > 0 && load64(inf_ptrs + bidx * 8) != 0 {
                    let bdata = load64(inf_ptrs + bidx * 8);
                    let blen = load64(inf_lens + bidx * 8);
                    let ddata = load64(inf_ptrs + k * 8);
                    let dlen = load64(inf_lens + k * 8);
                    if git_apply_delta(bdata, blen, ddata, dlen, scratch) < 0 {
                        ok = 0;
                    } else {
                        let rt = load64(entries + bidx * 64 + 8);
                        let rlen = g_buf_len(scratch);
                        g_oid_hash_object(git_type_name(rt), g_buf_data(scratch), rlen, load64(rec + 32));
                        store64(rec + 8, rt);
                        gp_ht_insert(ht, mask, entries, k);
                        store64(inf_ptrs + k * 8, 0);
                        gp_cache_put(cs, k, g_buf_data(scratch), rlen, 1);
                    }
                }
            }
            k = k + 1;
        }
    }

    // Evict batch_buf & overflow pointers (preserving base_cache pointers!)
    let cmem = load64(cs);
    let cend = cmem + load64(cs + 16);
    let k = bg_lo;
    while k < bg_hi {
        let p = load64(inf_ptrs + k * 8);
        if p != 0 && (p < cmem || p >= cend) { store64(inf_ptrs + k * 8, 0); }
        k = k + 1;
    }

    let bg_ov_p = load64(ps + 296);
    let bg_ov_l = load64(ps + 304);
    let oi = 0;
    while oi < g_vec_len(bg_ov_p) {
        g_raw_free(g_vec_get(bg_ov_p, oi), g_vec_get(bg_ov_l, oi));
        oi = oi + 1;
    }
    store64(bg_ov_p + 8, 0);
    store64(bg_ov_l + 8, 0);

    if !ok {
        store64(ps + 360, 1);
        return g_set_err("streamed packfile verification failed");
    }
    return 0;
}

fn gp_stream_launch_bg(ps) {
    let b_cnt = load64(ps + 272);
    if b_cnt <= 0 { return 0; }
    if gp_stream_join_bg(ps) < 0 { return -1; }

    let b_lo = load64(ps + 256);
    let b_hi = load64(ps + 144);
    let use_native = load64(ps + 152);
    let entries = load64(ps + 160);
    let inf_ptrs = load64(ps + 176);
    let inf_lens = load64(ps + 184);
    let exp_adls = load64(ps + 192);
    let err_flag = load64(ps + 352);
    store64(err_flag, 0);

    // Swap cur_ov <-> bg_ov and flip cur_buf_idx so main thread immediately fills the other 8 MiB buffer!
    let tmp_p = load64(ps + 280);
    let tmp_l = load64(ps + 288);
    store64(ps + 280, load64(ps + 296));
    store64(ps + 288, load64(ps + 304));
    store64(ps + 296, tmp_p);
    store64(ps + 304, tmp_l);
    store64(ps + 248, 1 - load64(ps + 248));
    store64(ps + 256, b_hi);
    store64(ps + 264, 0);
    store64(ps + 272, 0);
    store64(ps + 320, b_lo);
    store64(ps + 328, b_hi);
    store64(ps + 312, 1);

    let ths = load64(ps + 336);
    let descs = load64(ps + 344);
    let t = 0;
    while t < 8 { store64(ths + t * 8, 0); t = t + 1; }

    if use_native && (b_hi - b_lo) >= 64 {
        let tab8 = gn_init_crc_tab8();
        let nthreads = 8;
        if (b_hi - b_lo) < 256 { nthreads = 4; }
        let chunk = ((b_hi - b_lo) + nthreads - 1) / nthreads;
        t = 0;
        while t < nthreads {
            let lo = b_lo + t * chunk;
            let hi = lo + chunk;
            if hi > b_hi { hi = b_hi; }
            if lo < hi {
                let d = descs + t * 128;
                store64(d + 0, 0); // pack=0 -> skip CRC32 (already computed inline from L1-hot in_buf!)
                store64(d + 8, entries);
                store64(d + 16, lo);
                store64(d + 24, hi);
                store64(d + 32, tab8);
                store64(d + 40, gn_k_sha1_blocks);
                store64(d + 48, gn_k_crc32_sb8);
                store64(d + 56, gn_k_adler32);
                store64(d + 64, inf_ptrs);
                store64(d + 72, inf_lens);
                store64(d + 80, exp_adls);
                store64(d + 88, err_flag);
                store64(ths + t * 8, gn_thread_start(gn_k_pack_verify, d));
            }
            t = t + 1;
        }
        return 0;
    }

    // Small batch / portable fallback: verify synchronously then let join_bg finalize it
    let k = b_lo;
    let ok = 1;
    while k < b_hi && ok {
        let rec = entries + k * 64;
        let idata = load64(inf_ptrs + k * 8);
        let ilen = load64(inf_lens + k * 8);
        if g_adler32(idata, ilen) != load64(exp_adls + k * 8) { ok = 0; }
        else {
            let otype = load64(rec + 16);
            if otype >= 1 && otype <= 4 {
                g_oid_hash_object(git_type_name(otype), idata, ilen, load64(rec + 32));
                store64(rec + 8, otype);
            }
        }
        k = k + 1;
    }
    if !ok { store64(err_flag, 1); }
    return gp_stream_join_bg(ps);
}

fn gp_stream_init_tables(ps, n_orig) {
    let max_n = n_orig * 2 + 64;
    let entries = g_raw_alloc(max_n * 64);
    let oids_arr = g_raw_alloc(max_n * 24);
    let inf_ptrs = g_raw_alloc(max_n * 8);
    let inf_lens = g_raw_alloc(max_n * 8);
    let exp_adls = g_raw_alloc(max_n * 8);

    let ht_cap = 16;
    while ht_cap < max_n * 2 { ht_cap = ht_cap * 2; }
    let ht = g_raw_alloc(ht_cap * 8);
    let mask = ht_cap - 1;

    let cache_cap = 33554432; // 32 MiB bounded base cache (demand-paged!)
    let cache_mem = g_raw_alloc(cache_cap);
    let cs = g_alloc(48);
    store64(cs + 0, cache_mem);
    store64(cs + 8, 0);
    store64(cs + 16, cache_cap);
    store64(cs + 24, g_vec_new(1024));
    store64(cs + 32, inf_ptrs);
    store64(cs + 40, inf_lens);

    let batch_cap = 8388608;
    if n_orig < 20000 { batch_cap = 1048576; }
    store64(ps + 448, batch_cap);

    store64(ps + 128, n_orig);
    store64(ps + 136, max_n);
    store64(ps + 144, 0);
    store64(ps + 152, gn_init());
    store64(ps + 160, entries);
    store64(ps + 168, oids_arr);
    store64(ps + 176, inf_ptrs);
    store64(ps + 184, inf_lens);
    store64(ps + 192, exp_adls);
    store64(ps + 200, ht);
    store64(ps + 208, mask);
    store64(ps + 216, cs);
    store64(ps + 224, g_buf_new(65536));
    store64(ps + 232, g_raw_alloc(batch_cap)); // double-buffer A
    store64(ps + 240, g_raw_alloc(batch_cap)); // double-buffer B
    store64(ps + 248, 0);
    store64(ps + 256, 0);
    store64(ps + 264, 0);
    store64(ps + 272, 0);
    store64(ps + 280, g_vec_new(16));
    store64(ps + 288, g_vec_new(16));
    store64(ps + 296, g_vec_new(16));
    store64(ps + 304, g_vec_new(16));
    store64(ps + 312, 0);
    return 0;
}

fn gp_stream_parse_avail(ps, is_eof) {
    let n_orig = load64(ps + 128);
    let in_buf = load64(ps + 72);
    let in_len = load64(ps + 88);
    let in_pos = load64(ps + 96);
    let in_file_off = load64(ps + 104);
    let min_need = load64(ps + 112);
    let use_native = load64(ps + 152);
    let entries = load64(ps + 160);
    let oids_arr = load64(ps + 168);
    let inf_ptrs = load64(ps + 176);
    let inf_lens = load64(ps + 184);
    let exp_adls = load64(ps + 192);
    let scratch = load64(ps + 224);
    let tmp3 = load64(ps + 368);
    let olen_p = tmp3;
    let cons_p = tmp3 + 8;
    let adl_p = tmp3 + 16;
    let batch_cap = load64(ps + 448);

    let stop = 0;
    while load64(ps + 144) < n_orig && !load64(ps + 360) && !stop {
        // Continue streaming an active >8 MiB base object immediately (keeps in_buf <= 4 MiB!)
        if load64(ps + 376) {
            let his = load64(ps + 384);
            let hsha = load64(ps + 392);
            let hcrc = load64(ps + 400);
            let hobuf = load64(ps + 408);
            let hloop = 1;
            while hloop && !load64(ps + 360) {
                let st = g_zlib_inflate_stream_step(his, in_buf + in_pos, in_len - in_pos, hobuf, 262144, cons_p, olen_p);
                let used = load64(cons_p);
                let olen = load64(olen_p);
                if used > 0 {
                    hcrc = g_crc32_update(hcrc, in_buf + in_pos, used);
                    in_pos = in_pos + used;
                }
                if olen > 0 { g_sha1_update(hsha, hobuf, olen); }
                if st < 0 {
                    store64(ps + 360, 1);
                    g_set_err("corrupt huge packfile object stream");
                    hloop = 0;
                } else if st == 0 {
                    let h_ilen = g_zlib_inflate_stream_total_out(his);
                    let exp_sz = load64(ps + 440);
                    g_zlib_inflate_stream_free(his);
                    store64(ps + 384, 0);
                    store64(ps + 376, 0);
                    if h_ilen != exp_sz {
                        store64(ps + 360, 1);
                        g_set_err("huge packfile object size mismatch");
                    } else {
                        let idx = load64(ps + 144);
                        let oid_dst = oids_arr + idx * 24;
                        let htype = load64(ps + 432);
                        g_sha1_final(hsha, oid_dst);
                        store64(inf_ptrs + idx * 8, 0);
                        store64(inf_lens + idx * 8, h_ilen);
                        store64(exp_adls + idx * 8, 0);
                        let rec = entries + idx * 64;
                        store64(rec, load64(ps + 416));
                        store64(rec + 8, htype);
                        store64(rec + 16, htype);
                        store64(rec + 24, hcrc);
                        store64(rec + 32, oid_dst);
                        store64(rec + 40, 0);
                        store64(rec + 48, load64(ps + 424));
                        store64(rec + 56, in_file_off + in_pos);
                        gp_ht_insert(load64(ps + 200), load64(ps + 208), entries, idx);
                        store64(ps + 144, idx + 1);
                        store64(ps + 256, idx + 1);
                        store64(ps + 264, 0);
                        store64(ps + 272, 0);
                        store64(ps + 112, 262144);
                    }
                    hloop = 0;
                } else if st == 1 {
                    if is_eof && in_pos >= in_len {
                        store64(ps + 360, 1);
                        g_set_err("truncated huge packfile object stream");
                    }
                    store64(ps + 400, hcrc);
                    hloop = 0;
                    stop = 1;
                }
            }
            if load64(ps + 376) { store64(ps + 400, hcrc); }
        } else {
        let avail = in_len - in_pos;
        if !is_eof && avail < min_need {
            stop = 1;
        } else if avail <= 0 {
            if is_eof { store64(ps + 360, 1); g_set_err("truncated packfile stream"); }
            stop = 1;
        } else {
            let entry_start = in_pos;
            let p = in_pos;
            let hdr_ok = 1;
            let c = load8(in_buf + p);
            p = p + 1;
            let otype = (c >> 4) & 7;
            let sz = c & 15;
            let shift = 4;
            while (c & 128) != 0 && hdr_ok {
                if p >= in_len { hdr_ok = 0; }
                else {
                    c = load8(in_buf + p);
                    p = p + 1;
                    sz = sz | ((c & 127) << shift);
                    shift = shift + 7;
                }
            }
            let base_ref = 0;
            let ref_oid_off = -1;
            if hdr_ok && otype == 6 {
                if p >= in_len { hdr_ok = 0; }
                else {
                    c = load8(in_buf + p);
                    p = p + 1;
                    let rel = c & 127;
                    while (c & 128) != 0 && hdr_ok {
                        if p >= in_len { hdr_ok = 0; }
                        else {
                            rel = rel + 1;
                            c = load8(in_buf + p);
                            p = p + 1;
                            rel = (rel << 7) | (c & 127);
                        }
                    }
                    base_ref = (in_file_off + entry_start) - rel;
                }
            } else if hdr_ok && otype == 7 {
                if p + 20 > in_len { hdr_ok = 0; }
                else { ref_oid_off = p; p = p + 20; }
            }

            if !hdr_ok || p >= in_len {
                if is_eof { store64(ps + 360, 1); g_set_err("truncated packfile entry header"); }
                else { store64(ps + 112, avail + 65536); }
                stop = 1;
            } else if use_native && otype >= 1 && otype <= 4 && sz > 2097152 {
                // Begin constant-RAM incremental streaming for >2 MiB base object!
                let data_p = p;
                if load64(ps + 272) > 0 {
                    if gp_stream_launch_bg(ps) < 0 { stop = 1; }
                }
                if !stop && gp_stream_join_bg(ps) < 0 { stop = 1; }
                if !stop {
                    let his = g_zlib_inflate_stream_new(1);
                    if !his {
                        store64(ps + 360, 1);
                        g_set_err("cannot init huge inflate stream");
                        stop = 1;
                    } else {
                        let hsha = load64(ps + 392);
                        if !hsha { hsha = g_alloc(128); store64(ps + 392, hsha); }
                        g_sha1_init(hsha);
                        let ohdr = g_strjoin3(git_type_name(otype), " ", g_i64_to_str(sz));
                        g_sha1_update(hsha, ohdr, g_strlen(ohdr) + 1);
                        let hobuf = load64(ps + 408);
                        if !hobuf { hobuf = g_raw_alloc(262144); store64(ps + 408, hobuf); }
                        store64(ps + 376, 1);
                        store64(ps + 384, his);
                        store64(ps + 400, g_crc32(in_buf + entry_start, data_p - entry_start));
                        store64(ps + 416, in_file_off + entry_start);
                        store64(ps + 424, in_file_off + data_p);
                        store64(ps + 432, otype);
                        store64(ps + 440, sz);
                        in_pos = data_p;
                    }
                }
            } else {
                let data_p = p;
                let b_used = load64(ps + 264);
                let b_cnt = load64(ps + 272);
                if b_cnt > 0 && (b_used + sz + 512 > batch_cap || b_cnt >= 2048) {
                    if gp_stream_launch_bg(ps) < 0 { stop = 1; }
                    else { b_used = 0; b_cnt = 0; }
                }
                if !stop {
                    let cur_bbuf = load64(ps + 232);
                    if load64(ps + 248) == 1 { cur_bbuf = load64(ps + 240); }
                    let dst_mem = 0;
                    let ilen = 0;
                    let cons = 0;
                    let inf_ok = 0;
                    if use_native && b_used + sz + 512 <= batch_cap {
                        let rc_d = g_zlib_inflate_to_ptr(in_buf + data_p, in_len - data_p, cur_bbuf + b_used, batch_cap - b_used, olen_p, cons_p, adl_p);
                        if rc_d == 0 {
                            dst_mem = cur_bbuf + b_used;
                            ilen = load64(olen_p);
                            cons = load64(cons_p);
                            let adv = ((ilen + 7) / 8) * 8;
                            if adv < 8 { adv = 8; }
                            store64(ps + 264, b_used + adv);
                            inf_ok = 1;
                        } else if rc_d == 1 {
                            // Need fallback into scratch (e.g. sz slightly underestimated)
                            inf_ok = 2;
                        }
                    } else {
                        inf_ok = 2;
                    }
                    if inf_ok == 2 {
                        inf_ok = 0;
                        g_buf_clear(scratch);
                        if g_buf_reserve(scratch, sz + 268) && g_zlib_inflate_ex(in_buf + data_p, in_len - data_p, scratch, cons_p, adl_p) == 0 {
                            cons = load64(cons_p);
                            ilen = g_buf_len(scratch);
                            let adv = ((ilen + 7) / 8) * 8;
                            if adv < 8 { adv = 8; }
                            if b_used + adv <= batch_cap {
                                dst_mem = cur_bbuf + b_used;
                                store64(ps + 264, b_used + adv);
                            } else {
                                let ov_sz = ilen;
                                if ov_sz < 4096 { ov_sz = 4096; }
                                dst_mem = g_raw_alloc(ov_sz);
                                g_vec_push(load64(ps + 280), dst_mem);
                                g_vec_push(load64(ps + 288), ov_sz);
                            }
                            if dst_mem {
                                if ilen > 0 { g_memcpy(dst_mem, g_buf_data(scratch), ilen); }
                                inf_ok = 1;
                            }
                        }
                    }

                    if !inf_ok {
                        if is_eof {
                            store64(ps + 360, 1);
                            g_set_err("corrupt packfile entry stream");
                        } else {
                            // Incomplete compressed stream in in_buf: wait for more bytes from network!
                            g_clear_err();
                            let next_min = avail + 131072;
                            if next_min > 33554432 { next_min = avail + 262144; }
                            store64(ps + 112, next_min);
                        }
                        stop = 1;
                    } else {
                        let end_p = data_p + cons;
                        let crc = g_crc32(in_buf + entry_start, end_p - entry_start);
                        if otype == 7 {
                            let br = g_alloc(24);
                            g_oid_copy(br, in_buf + ref_oid_off);
                            base_ref = br;
                        }
                        let idx = load64(ps + 144);
                        store64(inf_ptrs + idx * 8, dst_mem);
                        store64(inf_lens + idx * 8, ilen);
                        store64(exp_adls + idx * 8, load64(adl_p));

                        let rec = entries + idx * 64;
                        store64(rec, in_file_off + entry_start);
                        store64(rec + 8, 0);
                        store64(rec + 16, otype);
                        store64(rec + 24, crc);
                        store64(rec + 32, oids_arr + idx * 24);
                        store64(rec + 40, base_ref);
                        store64(rec + 48, in_file_off + data_p);
                        store64(rec + 56, in_file_off + end_p);

                        store64(ps + 144, idx + 1);
                        store64(ps + 272, b_cnt + 1);
                        in_pos = end_p;
                        store64(ps + 112, 262144);
                    }
                }
            }
        }
        }
    }

    // Compact remaining unparsed tail to start of in_buf
    if in_pos > 0 {
        let rem = in_len - in_pos;
        if rem > 0 { g_memmove(in_buf, in_buf + in_pos, rem); }
        store64(ps + 88, rem);
        store64(ps + 96, 0);
        store64(ps + 104, in_file_off + in_pos);
    }
    if load64(ps + 360) { return -1; }
    return 0;
}

fn gp_stream_feed_body(ps, ptr, len) {
    if len <= 0 || load64(ps + 360) { return 0; }
    g_sha1_update(load64(ps + 48), ptr, len);

    let in_buf = load64(ps + 72);
    let in_cap = load64(ps + 80);
    let in_len = load64(ps + 88);
    if in_len + len > in_cap {
        let ncap = in_cap * 2;
        while ncap < in_len + len { ncap = ncap * 2; }
        let nbuf = g_raw_alloc(ncap);
        if !nbuf { store64(ps + 360, 1); return g_set_err("stream pack out of memory"); }
        if in_len > 0 { g_memcpy(nbuf, in_buf, in_len); }
        g_raw_free(in_buf, in_cap);
        in_buf = nbuf;
        in_cap = ncap;
        store64(ps + 72, in_buf);
        store64(ps + 80, in_cap);
    }
    g_memcpy(in_buf + in_len, ptr, len);
    in_len = in_len + len;
    store64(ps + 88, in_len);

    if !load64(ps + 120) && in_len >= 12 {
        if g_memcmp(in_buf, "PACK", 4) != 0 {
            store64(ps + 360, 1);
            return g_set_err("invalid packfile header");
        }
        let ver = g_be32(in_buf + 4);
        if ver != 2 && ver != 3 {
            store64(ps + 360, 1);
            return g_set_err("unsupported packfile version");
        }
        let n_orig = g_be32(in_buf + 8);
        store64(ps + 120, 1);
        store64(ps + 96, 12);
        if n_orig > 0 { gp_stream_init_tables(ps, n_orig); }
    }

    if load64(ps + 120) && load64(ps + 128) > 0 {
        return gp_stream_parse_avail(ps, 0);
    }
    return 0;
}

fn git_pack_stream_begin(repo, tmp_pack_path) {
    let fd = syscall(2, tmp_pack_path, 577, 420, 0, 0, 0);
    return gp_stream_from_fd(repo, tmp_pack_path, fd);
}

// Takes ownership of the temporary file on successful open. Callers
// choosing exclusive creation can supply their own descriptor.
fn gp_stream_from_fd(repo, tmp_pack_path, fd) {
    if fd < 0 { g_set_err("cannot create temporary packfile"); return 0; }
    let ps = g_alloc(464);
    g_memset(ps, 0, 464);
    store64(ps + 0, repo);
    store64(ps + 8, tmp_pack_path);
    store64(ps + 16, fd);
    store64(ps + 24, g_raw_alloc(262144));
    let sctx = g_alloc(128);
    g_sha1_init(sctx);
    store64(ps + 48, sctx);
    store64(ps + 56, g_alloc(24));
    store64(ps + 72, g_raw_alloc(524288)); // 512 KiB initial sliding window (grows on demand)
    store64(ps + 80, 524288);
    store64(ps + 112, 262144);
    store64(ps + 336, g_alloc(64));
    store64(ps + 344, g_alloc(1024));
    store64(ps + 352, g_alloc(8));
    store64(ps + 368, g_alloc(24));
    return ps;
}

fn git_pack_stream_feed(ps, data, len) {
    if len <= 0 || load64(ps + 360) { return 0; }
    if gp_stream_write_disk(ps, data, len) < 0 { return -1; }
    store64(ps + 40, load64(ps + 40) + len);

    // 20-byte holdback keeps the final 20-byte pack SHA-1 trailer out of body/inflate!
    let hold = load64(ps + 56);
    let hlen = load64(ps + 64);
    if hlen + len <= 20 {
        g_memcpy(hold + hlen, data, len);
        store64(ps + 64, hlen + len);
        return 0;
    }
    let emit = hlen + len - 20;
    if emit <= hlen {
        if gp_stream_feed_body(ps, hold, emit) < 0 { return -1; }
        let keep = hlen - emit;
        if keep > 0 { g_memmove(hold, hold + emit, keep); }
        g_memcpy(hold + keep, data, len);
        store64(ps + 64, 20);
    } else {
        if hlen > 0 {
            if gp_stream_feed_body(ps, hold, hlen) < 0 { return -1; }
        }
        let from_data = len - 20;
        if from_data > 0 {
            if gp_stream_feed_body(ps, data, from_data) < 0 { return -1; }
        }
        g_memcpy(hold, data + from_data, 20);
        store64(ps + 64, 20);
    }
    return 0;
}

fn gp_stream_cleanup_partial(ps) {
    if load64(ps + 312) {
        let ths = load64(ps + 336);
        let t = 0;
        while t < 8 {
            let h = load64(ths + t * 8);
            if h { gn_thread_join(h); store64(ths + t * 8, 0); }
            t = t + 1;
        }
        store64(ps + 312, 0);
    }
    if load64(ps + 16) >= 0 { syscall(3, load64(ps + 16), 0, 0, 0, 0, 0); store64(ps + 16, -1); }
    if load64(ps + 24) { g_raw_free(load64(ps + 24), 262144); store64(ps + 24, 0); }
    if load64(ps + 72) { g_raw_free(load64(ps + 72), load64(ps + 80)); store64(ps + 72, 0); }
    let bcap = load64(ps + 448);
    if bcap <= 0 { bcap = 8388608; }
    if load64(ps + 232) { g_raw_free(load64(ps + 232), bcap); store64(ps + 232, 0); }
    if load64(ps + 240) { g_raw_free(load64(ps + 240), bcap); store64(ps + 240, 0); }
    if load64(ps + 192) { g_raw_free(load64(ps + 192), load64(ps + 136) * 8); store64(ps + 192, 0); }
    if load64(ps + 280) {
        let v = load64(ps + 280); let vl = load64(ps + 288); let i = 0;
        while i < g_vec_len(v) { g_raw_free(g_vec_get(v, i), g_vec_get(vl, i)); i = i + 1; }
        g_vec_free(v); g_vec_free(vl); store64(ps + 280, 0);
    }
    if load64(ps + 296) {
        let v = load64(ps + 296); let vl = load64(ps + 304); let i = 0;
        while i < g_vec_len(v) { g_raw_free(g_vec_get(v, i), g_vec_get(vl, i)); i = i + 1; }
        g_vec_free(v); g_vec_free(vl); store64(ps + 296, 0);
    }
    if load64(ps + 384) { g_zlib_inflate_stream_free(load64(ps + 384)); store64(ps + 384, 0); store64(ps + 376, 0); }
    if load64(ps + 408) { g_raw_free(load64(ps + 408), 262144); store64(ps + 408, 0); }
    return 0;
}

fn git_pack_stream_abort(ps) {
    if !ps { return 0; }
    gp_stream_cleanup_partial(ps);
    let max_n = load64(ps + 136);
    if load64(ps + 216) {
        let cs = load64(ps + 216);
        g_raw_free(load64(cs), load64(cs + 16));
        g_vec_free(load64(cs + 24));
    }
    if load64(ps + 160) { g_raw_free(load64(ps + 160), max_n * 64); }
    if load64(ps + 168) { g_raw_free(load64(ps + 168), max_n * 24); }
    if load64(ps + 176) { g_raw_free(load64(ps + 176), max_n * 8); }
    if load64(ps + 184) { g_raw_free(load64(ps + 184), max_n * 8); }
    if load64(ps + 200) { g_raw_free(load64(ps + 200), (load64(ps + 208) + 1) * 8); }
    if load64(ps + 224) { g_buf_free(load64(ps + 224)); }
    g_unlink(load64(ps + 8));
    return 0;
}

fn git_pack_stream_finish(ps, out_pack_oid) {
    if !ps { return 0; }
    let rc = gp_stream_wflush(ps);
    syscall(3, load64(ps + 16), 0, 0, 0, 0, 0);
    store64(ps + 16, -1);

    let total_bytes = load64(ps + 40);
    if rc < 0 || load64(ps + 360) {
        git_pack_stream_abort(ps);
        return -1;
    }
    if total_bytes == 0 {
        git_pack_stream_abort(ps);
        return 0;
    }
    if total_bytes < 32 || !load64(ps + 120) {
        git_pack_stream_abort(ps);
        return g_set_err("streamed packfile too small");
    }

    let n_orig = load64(ps + 128);
    let calc_sha = g_alloc(24);
    g_sha1_final(load64(ps + 48), calc_sha);
    if !g_oid_eq(calc_sha, load64(ps + 56)) {
        git_pack_stream_abort(ps);
        return g_set_err("packfile SHA-1 checksum mismatch");
    }

    if n_orig == 0 {
        git_pack_stream_abort(ps);
        if out_pack_oid { g_oid_copy(out_pack_oid, calc_sha); }
        return 0;
    }

    // Parse remaining objects in in_buf, launch & join final batch!
    if gp_stream_parse_avail(ps, 1) < 0 { git_pack_stream_abort(ps); return -1; }
    if load64(ps + 272) > 0 {
        if gp_stream_launch_bg(ps) < 0 { git_pack_stream_abort(ps); return -1; }
    }
    if gp_stream_join_bg(ps) < 0 { git_pack_stream_abort(ps); return -1; }

    let rem_in = load64(ps + 88);
    let parsed_i = load64(ps + 144);
    // Free streaming Pass-1 buffers BEFORE Pass 2 / .idx write (minimizes peak RSS!)
    gp_stream_cleanup_partial(ps);

    if parsed_i != n_orig || rem_in != 0 {
        let max_n = load64(ps + 136);
        let cs = load64(ps + 216);
        g_raw_free(load64(cs), load64(cs + 16)); g_vec_free(load64(cs + 24));
        g_raw_free(load64(ps + 160), max_n * 64); g_raw_free(load64(ps + 168), max_n * 24);
        g_raw_free(load64(ps + 176), max_n * 8); g_raw_free(load64(ps + 184), max_n * 8);
        g_raw_free(load64(ps + 200), (load64(ps + 208) + 1) * 8);
        g_buf_free(load64(ps + 224));
        g_unlink(load64(ps + 8));
        return g_set_err("packfile entry count or length mismatch");
    }

    let fin_rc = gp_finalize_pack_and_idx(
        load64(ps + 0), 0, total_bytes, 0, load64(ps + 8), 1,
        n_orig, load64(ps + 136), load64(ps + 160), load64(ps + 168),
        load64(ps + 200), load64(ps + 208), load64(ps + 216), calc_sha,
        load64(ps + 224), out_pack_oid
    );
    if fin_rc < 0 { g_unlink(load64(ps + 8)); }
    return fin_rc;
}

fn git_pack_build(repo, oid_vec, out_buf) {
    let n = g_vec_len(oid_vec);
    g_buf_clear(out_buf);
    g_buf_puts(out_buf, "PACK");
    g_buf_put_u32be(out_buf, 2);
    g_buf_put_u32be(out_buf, n);

    let obj = g_buf_new(16384);
    let t_p = g_alloc(8);
    let i = 0;
    while i < n {
        let oid = g_vec_get(oid_vec, i);
        if gp_read_any_pack_or_loose(repo, oid, t_p, obj, 0) < 0 {
            g_buf_free(obj);
            return g_set_err("pack build: missing object");
        }
        let ot = load64(t_p);
        gp_write_entry_header(out_buf, ot, g_buf_len(obj));
        if g_zlib_deflate(g_buf_data(obj), g_buf_len(obj), out_buf) < 0 {
            g_buf_free(obj);
            return g_set_err("pack build: deflate failed");
        }
        i = i + 1;
    }
    g_buf_free(obj);

    let sha = g_alloc(24);
    g_sha1(g_buf_data(out_buf), g_buf_len(out_buf), sha);
    g_buf_append(out_buf, sha, 20);
    return 0;
}

// Find a non-delta packed entry's raw [off .. next_off) byte range for zero-recompress pack reuse!
// Writes out3: [0]=pd, [8]=off, [16]=raw_len. Returns 1 if reusable raw entry found, 0 otherwise.
fn gp_find_raw_pack_entry(repo, oid20, out3) {
    let packs = git_repo_load_packs(repo);
    let pi = 0;
    let np = g_vec_len(packs);
    while pi < np {
        let pd = g_vec_get(packs, pi);
        let off = gp_idx_find(pd, oid20);
        if off >= 12 && load64(pd + 32) == 2 {
            let pack = load64(pd + 16);
            let psz = load64(pd + 24);
            let otype = (load8(pack + off) >> 4) & 7;
            if otype >= 1 && otype <= 4 {
                let idx = load64(pd);
                let n = load64(pd + 40);
                let off_base = idx + 1032 + n * 24;
                let off64_base = idx + 1032 + n * 28;
                let next_off = psz - 20;
                let j = 0;
                while j < n {
                    let o32 = g_be32(off_base + j * 4) & 0xffffffff;
                    let eo = o32;
                    if (o32 & 0x80000000) != 0 {
                        eo = g_be64(off64_base + (o32 & 0x7fffffff) * 8);
                    }
                    if eo > off && eo < next_off { next_off = eo; }
                    j = j + 1;
                }
                if next_off > off {
                    store64(out3 + 0, pd);
                    store64(out3 + 8, off);
                    store64(out3 + 16, next_off - off);
                    return 1;
                }
            }
        }
        pi = pi + 1;
    }
    return 0;
}

fn gp_stream_pack_raw_copy(pd, off, raw_len, out_fd, sha_ctx) {
    let pack = load64(pd + 16);
    let cur = off;
    let end = off + raw_len;
    let adv_start = ((off + 4095) / 4096) * 4096;
    while cur < end {
        let take = end - cur;
        if take > 262144 { take = 262144; }
        g_sha1_update(sha_ctx, pack + cur, take);
        if g_write_all(out_fd, pack + cur, take) < 0 { return -1; }
        cur = cur + take;
        let cur_pg = (cur / 4096) * 4096;
        if cur_pg - adv_start >= 4194304 {
            syscall(28, pack + adv_start, cur_pg - adv_start, 4, 0, 0, 0);
            adv_start = cur_pg;
        }
    }
    let end_pg = (cur / 4096) * 4096;
    if end_pg > adv_start && raw_len >= 4194304 {
        syscall(28, pack + adv_start, end_pg - adv_start, 4, 0, 0, 0);
    }
    return 0;
}

// Constant-RAM streaming packfile builder directly to an open file descriptor (supports multi-GiB blobs!)
// Uses zero-recompress raw pack copy for non-delta packed objects (>= 64 KiB or small packs)!
fn git_pack_build_to_fd(repo, oid_vec, out_fd, out_sha20) {
    let n = g_vec_len(oid_vec);
    let sha_ctx = g_alloc(128);
    g_sha1_init(sha_ctx);

    let hdr = g_buf_new(64);
    g_buf_puts(hdr, "PACK");
    g_buf_put_u32be(hdr, 2);
    g_buf_put_u32be(hdr, n);
    g_sha1_update(sha_ctx, g_buf_data(hdr), 12);
    if g_write_all(out_fd, g_buf_data(hdr), 12) < 0 {
        g_buf_free(hdr);
        return g_set_err("pack build: header write failed");
    }

    let small_obj = g_buf_new(16384);
    let small_out = g_buf_new(16384);
    let t_p = g_alloc(8);
    let sz_p = g_alloc(8);
    let raw3 = g_alloc(24);
    let i = 0;
    let ok = 1;
    while i < n && ok {
        let oid = g_vec_get(oid_vec, i);
        if gp_stream_object_ex(repo, oid, -1, 0, t_p, sz_p, 0, 0) < 0 {
            g_set_err("pack build: missing object");
            ok = 0;
        } else {
            let ot = load64(t_p);
            let osz = load64(sz_p);
            if osz >= 65536 && gp_find_raw_pack_entry(repo, oid, raw3) {
                // Zero-recompress raw pack reuse (copies already-compressed entry straight from pack!)
                if gp_stream_pack_raw_copy(load64(raw3), load64(raw3 + 8), load64(raw3 + 16), out_fd, sha_ctx) < 0 {
                    g_set_err("pack build: raw copy failed");
                    ok = 0;
                }
            } else if osz < 1048576 {
                if gp_read_any_pack_or_loose(repo, oid, t_p, small_obj, 0) < 0 {
                    g_set_err("pack build: missing object");
                    ok = 0;
                } else {
                    g_buf_clear(small_out);
                    gp_write_entry_header(small_out, ot, g_buf_len(small_obj));
                    if g_zlib_deflate(g_buf_data(small_obj), g_buf_len(small_obj), small_out) < 0 {
                        g_set_err("pack build: deflate failed");
                        ok = 0;
                    } else {
                        g_sha1_update(sha_ctx, g_buf_data(small_out), g_buf_len(small_out));
                        if g_write_all(out_fd, g_buf_data(small_out), g_buf_len(small_out)) < 0 {
                            g_set_err("pack build: write failed");
                            ok = 0;
                        }
                    }
                }
            } else {
                // Streaming constant-RAM path for large loose/delta objects >= 1 MiB!
                g_buf_clear(hdr);
                gp_write_entry_header(hdr, ot, osz);
                g_sha1_update(sha_ctx, g_buf_data(hdr), g_buf_len(hdr));
                if g_write_all(out_fd, g_buf_data(hdr), g_buf_len(hdr)) < 0 {
                    g_set_err("pack build: entry header write failed");
                    ok = 0;
                } else {
                    let zs = g_zlib_deflate_stream_open(out_fd, sha_ctx);
                    if !zs {
                        g_set_err("pack build: stream deflate open failed");
                        ok = 0;
                    } else {
                        let rc = gp_stream_object_ex(repo, oid, -1, 0, 0, 0, 0, zs);
                        let crc = g_zlib_deflate_stream_close(zs);
                        if rc < 0 || crc < 0 {
                            g_set_err("pack build: stream deflate failed");
                            ok = 0;
                        }
                    }
                }
            }
        }
        i = i + 1;
    }

    g_buf_free(hdr);
    g_buf_free(small_obj);
    g_buf_free(small_out);
    if !ok { return -1; }

    let sha = g_alloc(24);
    g_sha1_final(sha_ctx, sha);
    if g_write_all(out_fd, sha, 20) < 0 {
        return g_set_err("pack build: trailer write failed");
    }
    if out_sha20 { g_oid_copy(out_sha20, sha); }
    return 0;
}
