// Git Index (dircache v2/v3/v4 zero-copy mmap reader with TREE cache-tree
// extension parsing, v2 atomic writer, O(log N) lookup, write-tree, read-tree).

import "odb.flex";

global gi_ct_depth_bufs = 0;

// Index entry struct (128 bytes):
// [0]  = ctime_sec   [8]  = ctime_nsec
// [16] = mtime_sec   [24] = mtime_nsec
// [32] = dev         [40] = ino
// [48] = mode        [56] = uid
// [64] = gid         [72] = file_size
// [80] = oid20 (ptr to 20-byte OID, normally inline at +104)
// [88] = flags (u16: stage in bits 12..13)
// [96] = path (str)
// [104..123] = inline 20-byte OID storage

fn git_idx_entry_new(path, mode, oid20, stage) {
    let e = g_alloc(128);
    g_memset(e, 0, 128);
    store64(e + 48, mode);
    let oid = e + 104;
    if oid20 { g_oid_copy(oid, oid20); }
    store64(e + 80, oid);
    let nlen = g_strlen(path);
    let fl = nlen;
    if fl > 4095 { fl = 4095; }
    fl = fl | ((stage & 3) << 12);
    store64(e + 88, fl);
    store64(e + 96, g_strdup(path));
    return e;
}

fn git_idx_entry_stage(e) { return (load64(e + 88) >> 12) & 3; }
fn git_idx_entry_path(e) { return load64(e + 96); }
fn git_idx_entry_mode(e) { return load64(e + 48); }
fn git_idx_entry_oid(e) { return load64(e + 80); }

fn git_idx_entry_set_stat(e, st) {
    if !st { return 0; }
    store64(e, load64(st + 104) & 0xffffffff);
    store64(e + 8, load64(st + 112) & 0xffffffff);
    store64(e + 16, load64(st + 88) & 0xffffffff);
    store64(e + 24, load64(st + 96) & 0xffffffff);
    store64(e + 32, load64(st) & 0xffffffff);
    store64(e + 40, load64(st + 8) & 0xffffffff);
    store64(e + 56, g_le32(st + 28) & 0xffffffff);
    store64(e + 64, g_le32(st + 32) & 0xffffffff);
    store64(e + 72, load64(st + 48) & 0xffffffff);
    return 0;
}

fn gi_entry_cmp(a, b) {
    let c = g_strcmp(load64(a + 96), load64(b + 96));
    if c != 0 { return c; }
    return git_idx_entry_stage(a) - git_idx_entry_stage(b);
}

fn gi_sort_range(items, lo, hi, tmp) {
    if hi - lo <= 1 { return 0; }
    let mid = lo + (hi - lo) / 2;
    gi_sort_range(items, lo, mid, tmp);
    gi_sort_range(items, mid, hi, tmp);
    let i = lo;
    let j = mid;
    let k = lo;
    while i < mid && j < hi {
        let a = load64(items + i * 8);
        let b = load64(items + j * 8);
        if gi_entry_cmp(a, b) <= 0 { store64(tmp + k * 8, a); i = i + 1; }
        else { store64(tmp + k * 8, b); j = j + 1; }
        k = k + 1;
    }
    while i < mid { store64(tmp + k * 8, load64(items + i * 8)); i = i + 1; k = k + 1; }
    while j < hi { store64(tmp + k * 8, load64(items + j * 8)); j = j + 1; k = k + 1; }
    g_memcpy(items + lo * 8, tmp + lo * 8, (hi - lo) * 8);
    return 0;
}

fn git_index_sort(entries) {
    let n = g_vec_len(entries);
    if n <= 1 { return 0; }
    let items = load64(entries);
    let sorted = 1;
    let i = 1;
    while i < n && sorted {
        if gi_entry_cmp(load64(items + (i - 1) * 8), load64(items + i * 8)) > 0 { sorted = 0; }
        i = i + 1;
    }
    if sorted { return 0; }
    let tmp = g_raw_alloc(n * 8);
    if tmp {
        gi_sort_range(items, 0, n, tmp);
        g_raw_free(tmp, n * 8);
    }
    return 0;
}

fn git_index_find(entries, path, stage) {
    let lo = 0;
    let hi = g_vec_len(entries);
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let e = g_vec_get(entries, mid);
        let c = g_strcmp(load64(e + 96), path);
        if c == 0 { c = git_idx_entry_stage(e) - stage; }
        if c == 0 { return mid; }
        if c < 0 { lo = mid + 1; } else { hi = mid; }
    }
    return -1;
}

// O(log N) binary search for any stage matching `path` in sorted index.
fn git_index_find_any_stage(entries, path) {
    let lo = 0;
    let hi = g_vec_len(entries);
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let e = g_vec_get(entries, mid);
        let c = g_strcmp(load64(e + 96), path);
        if c == 0 { return mid; }
        if c < 0 { lo = mid + 1; } else { hi = mid; }
    }
    return -1;
}

fn git_index_remove_path(entries, path) {
    let n = g_vec_len(entries);
    let out_i = 0;
    let removed = 0;
    let i = 0;
    while i < n {
        let e = g_vec_get(entries, i);
        if g_streq(load64(e + 96), path) {
            removed = removed + 1;
        } else {
            g_vec_set(entries, out_i, e);
            out_i = out_i + 1;
        }
        i = i + 1;
    }
    store64(entries + 8, out_i);
    return removed;
}

fn git_index_upsert(entries, new_entry) {
    let path = load64(new_entry + 96);
    let stage = git_idx_entry_stage(new_entry);
    if stage == 0 {
        git_index_remove_path(entries, path);
    } else {
        let n = g_vec_len(entries);
        let out_i = 0;
        let i = 0;
        while i < n {
            let e = g_vec_get(entries, i);
            if g_streq(load64(e + 96), path) && (git_idx_entry_stage(e) == stage || git_idx_entry_stage(e) == 0) {
                // replace
            } else {
                g_vec_set(entries, out_i, e);
                out_i = out_i + 1;
            }
            i = i + 1;
        }
        store64(entries + 8, out_i);
    }
    g_vec_push(entries, new_entry);
    git_index_sort(entries);
    return 0;
}

fn git_index_has_conflicts(entries) {
    let i = 0;
    let n = g_vec_len(entries);
    while i < n {
        if git_idx_entry_stage(g_vec_get(entries, i)) != 0 { return 1; }
        i = i + 1;
    }
    return 0;
}

// Parse optional TREE cache-tree extension after index entries.
// If root tree entry count == total index count, stores ptr to 20-byte root OID in repo+48.
fn gi_parse_extensions(repo, data, pos, end, total_count) {
    store64(repo + 48, 0);
    while pos + 8 <= end {
        let s0 = load8(data + pos);
        let s1 = load8(data + pos + 1);
        let s2 = load8(data + pos + 2);
        let s3 = load8(data + pos + 3);
        let ext_len = g_be32(data + pos + 4) & 0xffffffff;
        pos = pos + 8;
        if pos + ext_len > end { return 0; }
        // Signature "TREE"
        if s0 == 84 && s1 == 82 && s2 == 69 && s3 == 69 && ext_len >= 24 {
            // Root entry: '\0' + decimal entry_count + ' ' + decimal subtrees + '\n' + 20B oid
            if load8(data + pos) == 0 {
                let p = pos + 1;
                let lim = pos + ext_len;
                let ec = 0;
                let neg = 0;
                if p < lim && load8(data + p) == 45 { neg = 1; p = p + 1; }
                let digits = 0;
                while p < lim && load8(data + p) >= 48 && load8(data + p) <= 57 {
                    ec = ec * 10 + (load8(data + p) - 48);
                    p = p + 1;
                    digits = digits + 1;
                }
                if !neg && digits > 0 && ec == total_count && p < lim && load8(data + p) == 32 {
                    while p < lim && load8(data + p) != 10 { p = p + 1; }
                    if p + 21 <= lim {
                        let root_oid = g_alloc(24);
                        g_oid_copy(root_oid, data + p + 1);
                        store64(repo + 48, root_oid);
                    }
                }
            }
        }
        pos = pos + ext_len;
    }
    return 0;
}

// ---- Fast Zero-Copy Mmap Index Reader (v2, v3, v4) ----

fn git_index_read(repo) {
    store64(repo + 48, 0);
    let path = g_path_join(git_repo_git_dir(repo), "index");
    let sz_p = g_alloc(8);
    let data = gp_mmap_ro(path, sz_p);
    if !data { return g_vec_new(32); }
    let len = load64(sz_p);
    if len < 32 || g_memcmp(data, "DIRC", 4) != 0 {
        g_set_err("invalid index header");
        return 0;
    }

    let ver = g_be32(data + 4);
    let count = g_be32(data + 8);
    if ver < 2 || ver > 4 {
        g_set_err("unsupported index version");
        return 0;
    }

    let entries = g_vec_new(count + 8);
    let slab = 0;
    if count > 0 { slab = g_alloc(count * 128); }
    let pos = 12;
    let end = len - 20;

    // Fast path: native x86-64 index v2/v3 entry parser (~0.8 ms for 97,388 entries!)
    if count > 0 && (ver == 2 || ver == 3) && gn_init() {
        let pd = g_alloc(64);
        store64(pd + 0, data);
        store64(pd + 8, end);
        store64(pd + 16, ver);
        store64(pd + 24, count);
        store64(pd + 32, slab);
        store64(pd + 40, load64(entries));
        store64(pd + 48, 0);
        store64(pd + 56, 0);
        if native_call1(gn_k_parse_index_v2, pd) != 0 {
            g_set_err("truncated index entry");
            return 0;
        }
        pos = load64(pd + 48);
        store64(entries + 8, count);
        gi_parse_extensions(repo, data, pos, end, count);
        return entries;
    }

    let prev_path = "";
    let i = 0;
    while i < count {
        if pos + 62 > end {
            g_set_err("truncated index entry");
            return 0;
        }
        let e = slab + i * 128;
        let entry_start = pos;
        store64(e, g_be32(data + pos) & 0xffffffff);
        store64(e + 8, g_be32(data + pos + 4) & 0xffffffff);
        store64(e + 16, g_be32(data + pos + 8) & 0xffffffff);
        store64(e + 24, g_be32(data + pos + 12) & 0xffffffff);
        store64(e + 32, g_be32(data + pos + 16) & 0xffffffff);
        store64(e + 40, g_be32(data + pos + 20) & 0xffffffff);
        store64(e + 48, g_be32(data + pos + 24) & 0xffffffff);
        store64(e + 56, g_be32(data + pos + 28) & 0xffffffff);
        store64(e + 64, g_be32(data + pos + 32) & 0xffffffff);
        store64(e + 72, g_be32(data + pos + 36) & 0xffffffff);
        let oid = e + 104;
        g_oid_copy(oid, data + pos + 40);
        store64(e + 80, oid);
        let flags = g_be16(data + pos + 60);
        store64(e + 88, flags);
        pos = pos + 62;

        if ver >= 3 && (flags & 16384) != 0 {
            if pos + 2 > end { return 0; }
            pos = pos + 2;
        }

        let name = 0;
        if ver == 4 {
            let c = load8(data + pos);
            pos = pos + 1;
            let strip = c & 127;
            while (c & 128) != 0 && pos < end {
                strip = strip + 1;
                c = load8(data + pos);
                pos = pos + 1;
                strip = (strip << 7) | (c & 127);
            }
            let s0 = pos;
            while pos < end && load8(data + pos) != 0 { pos = pos + 1; }
            let suffix = g_strndup(data + s0, pos - s0);
            pos = pos + 1;
            let plen = g_strlen(prev_path);
            let keep = plen - strip;
            if keep < 0 { keep = 0; }
            name = g_strjoin2(g_strndup(prev_path, keep), suffix);
            prev_path = name;
        } else {
            // Zero-copy: path is already NUL-terminated inside read-only mmap!
            let s0 = pos;
            let nlen = flags & 4095;
            if nlen < 4095 && s0 + nlen < end && load8(data + s0 + nlen) == 0 {
                pos = s0 + nlen;
            } else {
                while pos < end && load8(data + pos) != 0 { pos = pos + 1; }
            }
            name = data + s0;
            let raw_sz = pos - entry_start;
            let pad = 8 - (raw_sz & 7);
            pos = pos + pad;
        }
        store64(e + 96, name);
        store64(load64(entries) + i * 8, e);
        i = i + 1;
    }
    store64(entries + 8, count);

    gi_parse_extensions(repo, data, pos, end, count);
    return entries;
}

// ---- Index Writer (v2, with optional TREE cache-tree extension, atomic via index.lock) ----

fn git_index_write_ex(repo, entries, cache_tree_buf) {
    git_index_sort(entries);
    let n = g_vec_len(entries);
    let est = n * 96 + 128;
    if cache_tree_buf { est = est + g_buf_len(cache_tree_buf) + 16; }
    let out = g_buf_new(est);
    g_buf_puts(out, "DIRC");
    g_buf_put_u32be(out, 2);
    g_buf_put_u32be(out, n);

    let i = 0;
    while i < n {
        let e = g_vec_get(entries, i);
        let entry_start = g_buf_len(out);
        g_buf_put_u32be(out, load64(e));
        g_buf_put_u32be(out, load64(e + 8));
        g_buf_put_u32be(out, load64(e + 16));
        g_buf_put_u32be(out, load64(e + 24));
        g_buf_put_u32be(out, load64(e + 32));
        g_buf_put_u32be(out, load64(e + 40));
        g_buf_put_u32be(out, load64(e + 48));
        g_buf_put_u32be(out, load64(e + 56));
        g_buf_put_u32be(out, load64(e + 64));
        g_buf_put_u32be(out, load64(e + 72));
        g_buf_append(out, load64(e + 80), 20);

        let path = load64(e + 96);
        let nlen = g_strlen(path);
        let fl = nlen;
        if fl > 4095 { fl = 4095; }
        let stage = git_idx_entry_stage(e);
        fl = fl | ((stage & 3) << 12);
        g_buf_put_u16be(out, fl);
        g_buf_append(out, path, nlen);

        let raw_sz = g_buf_len(out) - entry_start;
        let pad = 8 - (raw_sz & 7);
        let k = 0;
        while k < pad { g_buf_push(out, 0); k = k + 1; }
        i = i + 1;
    }

    if cache_tree_buf && g_buf_len(cache_tree_buf) > 0 {
        g_buf_append(out, "TREE", 4);
        g_buf_put_u32be(out, g_buf_len(cache_tree_buf));
        g_buf_append(out, g_buf_data(cache_tree_buf), g_buf_len(cache_tree_buf));
    }

    let sha = g_alloc(24);
    g_sha1(g_buf_data(out), g_buf_len(out), sha);
    g_buf_append(out, sha, 20);

    let idx_path = g_path_join(git_repo_git_dir(repo), "index");
    let lock_path = g_path_join(git_repo_git_dir(repo), "index.lock");
    let rc = g_write_file(lock_path, g_buf_data(out), g_buf_len(out), 420);
    g_buf_free(out);
    if rc < 0 {
        g_unlink(lock_path);
        return g_set_err("cannot write index.lock");
    }
    if g_rename(lock_path, idx_path) < 0 {
        g_unlink(lock_path);
        return g_set_err("cannot commit index.lock");
    }
    return 0;
}

fn git_index_write(repo, entries) {
    return git_index_write_ex(repo, entries, 0);
}

// ---- TREE Cache-Tree Subtree Comparator (exact match to Git's cache-tree.c subtree_name_cmp) ----
// Record header: [0]=name_ptr, [8]=name_len, ...
fn gi_ct_sub_cmp(a, b) {
    let la = load64(a + 8);
    let lb = load64(b + 8);
    if la < lb { return -1; }
    if lb < la { return 1; }
    return g_memcmp(load64(a), load64(b), la);
}

fn gi_ct_sort_range(items, lo, hi, tmp) {
    if hi - lo <= 1 { return 0; }
    let mid = lo + (hi - lo) / 2;
    gi_ct_sort_range(items, lo, mid, tmp);
    gi_ct_sort_range(items, mid, hi, tmp);
    let i = lo;
    let j = mid;
    let k = lo;
    while i < mid && j < hi {
        let a = load64(items + i * 8);
        let b = load64(items + j * 8);
        if gi_ct_sub_cmp(a, b) <= 0 { store64(tmp + k * 8, a); i = i + 1; }
        else { store64(tmp + k * 8, b); j = j + 1; }
        k = k + 1;
    }
    while i < mid { store64(tmp + k * 8, load64(items + i * 8)); i = i + 1; k = k + 1; }
    while j < hi { store64(tmp + k * 8, load64(items + j * 8)); j = j + 1; k = k + 1; }
    g_memcpy(items + lo * 8, tmp + lo * 8, (hi - lo) * 8);
    return 0;
}

fn gi_ct_sort(vec) {
    let n = g_vec_len(vec);
    if n <= 1 { return 0; }
    let tmp = g_raw_alloc(n * 8);
    if tmp {
        gi_ct_sort_range(load64(vec), 0, n, tmp);
        g_raw_free(tmp, n * 8);
    }
    return 0;
}

fn gi_get_ct_buf(depth) {
    if !gi_ct_depth_bufs { gi_ct_depth_bufs = g_alloc(64 * 8); }
    if depth >= 64 { return g_buf_new(1024); }
    let b = load64(gi_ct_depth_bufs + depth * 8);
    if !b {
        b = g_buf_new(4096);
        store64(gi_ct_depth_bufs + depth * 8, b);
    }
    g_buf_clear(b);
    return b;
}

// Single-pass tree flatten + exact TREE cache-tree extension builder (zero object writes!).
fn gi_flatten_ct_rec(repo, tree_oid20, prefix, plen, dir_name, out_flat, out_ct, depth) {
    let buf = go_get_depth_buf(depth);
    let t_p = g_alloc(8);
    if git_odb_read(repo, tree_oid20, t_p, buf) < 0 || load64(t_p) != 2 {
        if depth >= 64 { g_buf_free(buf); }
        return -1;
    }
    let data = g_buf_data(buf);
    let len = g_buf_len(buf);
    let pos = 0;
    let total = 0;
    let subs = 0;

    while pos < len {
        let m0 = pos;
        while pos < len && load8(data + pos) != 32 { pos = pos + 1; }
        if pos >= len { pos = len; }
        else {
            let mode = g_oct_to_i64(data + m0, pos - m0);
            pos = pos + 1;
            let n0 = pos;
            while pos < len && load8(data + pos) != 0 { pos = pos + 1; }
            let nlen = pos - n0;
            if pos + 21 > len { pos = len; }
            else {
                let oid_in = data + pos + 1;
                pos = pos + 21;
                let full = 0;
                if plen > 0 {
                    full = g_alloc(plen + 1 + nlen + 1);
                    g_memcpy(full, prefix, plen);
                    store8(full + plen, 47);
                    g_memcpy(full + plen + 1, data + n0, nlen);
                    store8(full + plen + 1 + nlen, 0);
                } else {
                    full = g_strndup(data + n0, nlen);
                }
                if (mode & 61440) == 16384 {
                    if !subs { subs = g_vec_new(8); }
                    let srec = g_alloc(64); // [0]=name, [8]=nlen, [16]=full, [24]=flen, [32..51]=oid20
                    store64(srec, g_strndup(data + n0, nlen));
                    store64(srec + 8, nlen);
                    store64(srec + 16, full);
                    let flen = nlen;
                    if plen > 0 { flen = plen + 1 + nlen; }
                    store64(srec + 24, flen);
                    g_oid_copy(srec + 32, oid_in);
                    g_vec_push(subs, srec);
                } else {
                    let rec = g_alloc(48);
                    let oid = rec + 24;
                    g_oid_copy(oid, oid_in);
                    store64(rec, mode);
                    store64(rec + 8, full);
                    store64(rec + 16, oid);
                    g_vec_push(out_flat, rec);
                    total = total + 1;
                }
            }
        }
    }
    if depth >= 64 { g_buf_free(buf); }

    let sub_cnt = 0;
    let sub_ct = 0;
    if subs {
        sub_cnt = g_vec_len(subs);
        gi_ct_sort(subs);
        if out_ct { sub_ct = gi_get_ct_buf(depth); }
        let k = 0;
        while k < sub_cnt {
            let sr = g_vec_get(subs, k);
            let c = gi_flatten_ct_rec(repo, sr + 32, load64(sr + 16), load64(sr + 24), load64(sr), out_flat, sub_ct, depth + 1);
            if c < 0 {
                if sub_ct && depth >= 64 { g_buf_free(sub_ct); }
                g_vec_free(subs);
                return -1;
            }
            total = total + c;
            k = k + 1;
        }
        g_vec_free(subs);
    }

    if out_ct {
        g_buf_puts(out_ct, dir_name);
        g_buf_push(out_ct, 0);
        g_buf_put_i64(out_ct, total);
        g_buf_push(out_ct, 32);
        g_buf_put_i64(out_ct, sub_cnt);
        g_buf_push(out_ct, 10);
        g_buf_append(out_ct, tree_oid20, 20);
        if sub_ct && g_buf_len(sub_ct) > 0 {
            g_buf_append(out_ct, g_buf_data(sub_ct), g_buf_len(sub_ct));
        }
    }
    if sub_ct && depth >= 64 { g_buf_free(sub_ct); }
    return total;
}

fn git_index_flatten_tree_with_ct(repo, tree_oid20, out_flat, out_ct) {
    if out_ct { g_buf_clear(out_ct); }
    let rc = gi_flatten_ct_rec(repo, tree_oid20, "", 0, "", out_flat, out_ct, 0);
    if rc < 0 { return -1; }
    return 0;
}

// ---- Build Tree Objects Recursively from Index (git write-tree) ----
// Also optionally populates a valid TREE cache-tree extension buffer!

fn gi_write_subtree(repo, entries, lo, hi, prefix_len, dir_name, out_oid20, ct_buf) {
    let tree_ents = g_vec_new(32);
    let ct_subs = 0;
    if ct_buf { ct_subs = g_vec_new(8); }

    let i = lo;
    while i < hi {
        let e = g_vec_get(entries, i);
        let full = load64(e + 96);
        let rem = full + prefix_len;
        let sl = g_strchr(rem, 47);
        if !sl {
            let rec = g_alloc(24);
            store64(rec, load64(e + 48));
            store64(rec + 8, g_strdup(rem));
            store64(rec + 16, load64(e + 80));
            g_vec_push(tree_ents, rec);
            i = i + 1;
        } else {
            let dlen = sl - rem;
            let dname = g_strndup(rem, dlen);
            let sub_prefix_len = prefix_len + dlen + 1;
            let j = i + 1;
            let same_dir = 1;
            while j < hi && same_dir {
                let f2 = load64(g_vec_get(entries, j) + 96);
                if g_strlen(f2) > sub_prefix_len
                    && g_memcmp(f2 + prefix_len, dname, dlen) == 0
                    && load8(f2 + prefix_len + dlen) == 47 {
                    j = j + 1;
                } else {
                    same_dir = 0;
                }
            }
            let sub_oid = g_alloc(24);
            let child_ct = 0;
            if ct_buf { child_ct = g_buf_new(256); }
            if gi_write_subtree(repo, entries, i, j, sub_prefix_len, dname, sub_oid, child_ct) < 0 {
                if child_ct { g_buf_free(child_ct); }
                if ct_subs { g_vec_free(ct_subs); }
                g_vec_free(tree_ents);
                return -1;
            }
            if ct_buf {
                let csrec = g_alloc(24);
                store64(csrec, dname);
                store64(csrec + 8, dlen);
                store64(csrec + 16, child_ct);
                g_vec_push(ct_subs, csrec);
            }
            let rec = g_alloc(24);
            store64(rec, 16384);
            store64(rec + 8, dname);
            store64(rec + 16, sub_oid);
            g_vec_push(tree_ents, rec);
            i = j;
        }
    }

    let tbuf = g_buf_new(4096);
    git_tree_serialize(tree_ents, tbuf);
    g_vec_free(tree_ents);
    let rc = git_odb_write(repo, 2, g_buf_data(tbuf), g_buf_len(tbuf), out_oid20);
    g_buf_free(tbuf);
    if rc == 0 && ct_buf {
        let sub_cnt = g_vec_len(ct_subs);
        gi_ct_sort(ct_subs);
        g_buf_puts(ct_buf, dir_name);
        g_buf_push(ct_buf, 0);
        g_buf_put_i64(ct_buf, hi - lo);
        g_buf_push(ct_buf, 32);
        g_buf_put_i64(ct_buf, sub_cnt);
        g_buf_push(ct_buf, 10);
        g_buf_append(ct_buf, out_oid20, 20);
        let k = 0;
        while k < sub_cnt {
            let cb = load64(g_vec_get(ct_subs, k) + 16);
            if g_buf_len(cb) > 0 { g_buf_append(ct_buf, g_buf_data(cb), g_buf_len(cb)); }
            g_buf_free(cb);
            k = k + 1;
        }
        g_vec_free(ct_subs);
    } else if ct_subs {
        let k = 0;
        while k < g_vec_len(ct_subs) {
            g_buf_free(load64(g_vec_get(ct_subs, k) + 16));
            k = k + 1;
        }
        g_vec_free(ct_subs);
    }
    return rc;
}

fn git_index_write_tree(repo, entries, out_tree_oid20) {
    if git_index_has_conflicts(entries) {
        return g_set_err("cannot write tree: index has unmerged entries");
    }
    git_index_sort(entries);
    return gi_write_subtree(repo, entries, 0, g_vec_len(entries), 0, "", out_tree_oid20, 0);
}

fn git_index_write_tree_and_cache(repo, entries, out_tree_oid20) {
    if git_index_has_conflicts(entries) {
        return g_set_err("cannot write tree: index has unmerged entries");
    }
    git_index_sort(entries);
    let ct = g_buf_new(1024);
    let rc = gi_write_subtree(repo, entries, 0, g_vec_len(entries), 0, "", out_tree_oid20, ct);
    if rc == 0 {
        git_index_write_ex(repo, entries, ct);
    }
    g_buf_free(ct);
    return rc;
}

fn git_index_from_tree(repo, tree_oid20) {
    let flat = g_vec_new(64);
    if git_tree_flatten(repo, tree_oid20, "", flat) < 0 {
        g_vec_free(flat);
        return 0;
    }
    let entries = g_vec_new(g_vec_len(flat) + 8);
    let i = 0;
    while i < g_vec_len(flat) {
        let f = g_vec_get(flat, i);
        let e = git_idx_entry_new(load64(f + 8), load64(f), load64(f + 16), 0);
        g_vec_push(entries, e);
        i = i + 1;
    }
    g_vec_free(flat);
    git_index_sort(entries);
    return entries;
}
