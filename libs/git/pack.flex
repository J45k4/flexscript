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

// ---- Multi-Threaded Cached Packfile Indexer (index-pack) ----

// Chunked temporary slab allocator for inflated payloads during index-pack (freed cleanly at end)
// Slab list node (24 bytes): [0]=data (mmap), [8]=used, [16]=cap, [24]=next -> 32 bytes
fn gp_slab_push(slab_head_p, sz) {
    let need = ((sz + 7) / 8) * 8;
    if need < 8 { need = 8; }
    let cur = load64(slab_head_p);
    if !cur || load64(cur + 8) + need > load64(cur + 16) {
        let cap = 16777216; // 16 MiB slab
        if need > cap { cap = ((need + 4095) / 4096) * 4096; }
        let mem = alloc(cap);
        if mem <= 0 { return 0; }
        let node = g_alloc(32);
        store64(node, mem);
        store64(node + 8, 0);
        store64(node + 16, cap);
        store64(node + 24, cur);
        store64(slab_head_p, node);
        cur = node;
    }
    let out = load64(cur) + load64(cur + 8);
    store64(cur + 8, load64(cur + 8) + need);
    return out;
}

fn gp_slab_free_all(slab_head) {
    let cur = slab_head;
    while cur {
        syscall(11, load64(cur), load64(cur + 16), 0, 0, 0, 0);
        cur = load64(cur + 24);
    }
    return 0;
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

fn git_pack_index_and_install(repo, raw_pack, raw_len, out_pack_oid) {
    if raw_len < 32 { return g_set_err("packfile too small"); }
    if g_memcmp(raw_pack, "PACK", 4) != 0 { return g_set_err("invalid packfile header"); }
    let ver = g_be32(raw_pack + 4);
    if ver != 2 && ver != 3 { return g_set_err("unsupported packfile version"); }

    // Verify incoming packfile SHA-1 checksum (fast native SHA-1!)
    let calc_sha = g_alloc(24);
    g_sha1(raw_pack, raw_len - 20, calc_sha);
    if !g_oid_eq(calc_sha, raw_pack + raw_len - 20) {
        return g_set_err("packfile SHA-1 checksum mismatch");
    }

    let n_orig = g_be32(raw_pack + 8);
    if n_orig == 0 {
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
    let slab_head_p = g_alloc(8);
    store64(slab_head_p, 0);

    let ht_cap = 16;
    while ht_cap < max_n * 2 { ht_cap = ht_cap * 2; }
    let ht = g_raw_alloc(ht_cap * 8);
    let mask = ht_cap - 1;

    // Pass 1: Scan & inflate all n_orig entries once directly into slab cache,
    // deferring Adler-32 + CRC32 + SHA-1 to parallel worker threads!
    let scratch = g_buf_new(262144);
    let consumed_p = g_alloc(8);
    let adler_p = g_alloc(8);
    let pos = 12;
    let body_end = raw_len - 20;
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
                base_ref = raw_pack + pos; // points directly into raw_pack (immutable!)
                pos = pos + 20;
            }
            let data_off = pos;
            g_buf_clear(scratch);
            if !g_buf_reserve(scratch, sz + 268) { ok = 0; }
            else if g_zlib_inflate_ex(raw_pack + pos, body_end - pos, scratch, consumed_p, adler_p) < 0 {
                ok = 0;
            } else {
                let cons = load64(consumed_p);
                pos = pos + cons;
                let ilen = g_buf_len(scratch);
                let dst_mem = gp_slab_push(slab_head_p, ilen);
                if !dst_mem { ok = 0; }
                else {
                    if ilen > 0 { g_memcpy(dst_mem, g_buf_data(scratch), ilen); }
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
                }
            }
        }
        i = i + 1;
    }

    if !ok || pos != body_end {
        gp_slab_free_all(load64(slab_head_p));
        g_raw_free(entries, max_n * 64);
        g_raw_free(oids_arr, max_n * 24);
        g_raw_free(inf_ptrs, max_n * 8);
        g_raw_free(inf_lens, max_n * 8);
        g_raw_free(exp_adls, max_n * 8);
        g_raw_free(ht, ht_cap * 8);
        g_buf_free(scratch);
        return g_set_err("packfile entry scan failed");
    }

    // Pass 1.5: Parallel CRC32 + Adler-32 verification + base SHA-1 hashing across 8 kernel threads!
    if use_native && n_orig >= 64 {
        let tab8 = gn_init_crc_tab8();
        let nthreads = 8;
        if n_orig < 256 { nthreads = 4; }
        let err_flag = g_alloc(8);
        store64(err_flag, 0);
        let ths = g_alloc(nthreads * 8);
        let descs = g_alloc(nthreads * 128);
        let chunk = (n_orig + nthreads - 1) / nthreads;
        let t = 0;
        while t < nthreads {
            let lo = t * chunk;
            let hi = lo + chunk;
            if hi > n_orig { hi = n_orig; }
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
        // Sequential fallback for small packs or non-x86
        i = 0;
        while i < n_orig && ok {
            let rec = entries + i * 64;
            let eoff = load64(rec);
            let eend = load64(rec + 56);
            store64(rec + 24, g_crc32(raw_pack + eoff, eend - eoff));
            let idata = load64(inf_ptrs + i * 8);
            let ilen = load64(inf_lens + i * 8);
            if g_adler32(idata, ilen) != load64(exp_adls + i * 8) { ok = 0; }
            else {
                let otype = load64(rec + 16);
                if otype >= 1 && otype <= 4 {
                    g_oid_hash_object(git_type_name(otype), idata, ilen, load64(rec + 32));
                    store64(rec + 8, otype);
                }
            }
            i = i + 1;
        }
    }

    // Insert all resolved base entries into OID hash table
    i = 0;
    while i < n_orig && ok {
        if load64(entries + i * 64 + 8) > 0 {
            gp_ht_insert(ht, mask, entries, i);
        }
        i = i + 1;
    }

    // Pass 2: Resolve all delta entries directly from cached slab payloads (ZERO re-inflation!)
    let pack_buf = 0; // Lazily allocated ONLY if thin-pack external bases need appending!
    let n_total = n_orig;
    let changed = 1;
    let unresolved = 1;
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
                        // Thin pack external base! Fetch from local ODB & append to pack_buf!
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
                                let emem = gp_slab_push(slab_head_p, g_buf_len(ext_buf));
                                if g_buf_len(ext_buf) > 0 { g_memcpy(emem, g_buf_data(ext_buf), g_buf_len(ext_buf)); }
                                store64(inf_ptrs + n_total * 8, emem);
                                store64(inf_lens + n_total * 8, g_buf_len(ext_buf));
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
                    let bdata = load64(inf_ptrs + bidx * 8);
                    let blen = load64(inf_lens + bidx * 8);
                    let ddata = load64(inf_ptrs + i * 8);
                    let dlen = load64(inf_lens + i * 8);
                    if git_apply_delta(bdata, blen, ddata, dlen, scratch) < 0 {
                        ok = 0;
                    } else {
                        let rlen = g_buf_len(scratch);
                        let rmem = gp_slab_push(slab_head_p, rlen);
                        if !rmem { ok = 0; }
                        else {
                            if rlen > 0 { g_memcpy(rmem, g_buf_data(scratch), rlen); }
                            store64(inf_ptrs + i * 8, rmem);
                            store64(inf_lens + i * 8, rlen);
                            let rt = load64(entries + bidx * 64 + 8);
                            store64(rec + 8, rt);
                            g_oid_hash_object(git_type_name(rt), rmem, rlen, load64(rec + 32));
                            gp_ht_insert(ht, mask, entries, i);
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

    gp_slab_free_all(load64(slab_head_p));
    g_raw_free(inf_ptrs, max_n * 8);
    g_raw_free(inf_lens, max_n * 8);
    g_raw_free(exp_adls, max_n * 8);
    g_raw_free(ht, ht_cap * 8);
    g_buf_free(scratch);

    if !ok || unresolved {
        g_raw_free(entries, max_n * 64);
        g_raw_free(oids_arr, max_n * 24);
        if pack_buf { g_buf_free(pack_buf); }
        return g_set_err("cannot resolve all packfile deltas");
    }

    // Final pack bytes & SHA-1
    let final_pack_ptr = raw_pack;
    let final_pack_len = raw_len;
    let final_pack_sha = calc_sha;
    if pack_buf {
        g_put_be32(g_buf_data(pack_buf) + 8, n_total);
        final_pack_sha = g_alloc(24);
        g_sha1(g_buf_data(pack_buf), g_buf_len(pack_buf), final_pack_sha);
        g_buf_append(pack_buf, final_pack_sha, 20);
        final_pack_ptr = g_buf_data(pack_buf);
        final_pack_len = g_buf_len(pack_buf);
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

    let rc = g_write_file_atomic(pack_path, final_pack_ptr, final_pack_len, 420);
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
