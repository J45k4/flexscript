// Unified Git Object Database (pack-first + loose + automatic lazy promisor fetch),
// Tree/Commit/Tag codecs, streaming ls-tree, short-SHA prefix expansion, and rev-parse.

import "promisor.flex";

global go_read_buf = 0;
global go_tree_bufs = 0;

// ---- Unified Object Store (pack-first to avoid ENOENT syscalls on packed repos) ----

fn git_odb_exists(repo, oid20) {
    if git_pack_exists(repo, oid20) { return 1; }
    let p = gp_loose_path(git_repo_odb_dir(repo), oid20);
    return g_exists(p);
}

fn go_read_local(repo, oid20, out_type_ptr, out_buf) {
    let packs = git_repo_load_packs(repo);
    if g_vec_len(packs) > 0 {
        if git_pack_read_object(repo, oid20, out_type_ptr, out_buf) == 0 { return 0; }
        return gp_read_loose_raw(git_repo_odb_dir(repo), oid20, out_type_ptr, out_buf);
    }
    return gp_read_loose_raw(git_repo_odb_dir(repo), oid20, out_type_ptr, out_buf);
}

fn git_odb_read(repo, oid20, out_type_ptr, out_buf) {
    if go_read_local(repo, oid20, out_type_ptr, out_buf) == 0 { return 0; }
    if git_promisor_remote(repo) && git_promisor_fetch_one(repo, oid20) == 0 {
        return go_read_local(repo, oid20, out_type_ptr, out_buf);
    }
    return -1;
}

fn git_odb_object_info(repo, oid20, out_type_p, out_size_p) {
    if gp_stream_object_ex(repo, oid20, -1, 0, out_type_p, out_size_p, 0, 0) == 0 { return 0; }
    if git_promisor_remote(repo) && git_promisor_fetch_one(repo, oid20) == 0 {
        return gp_stream_object_ex(repo, oid20, -1, 0, out_type_p, out_size_p, 0, 0);
    }
    return -1;
}

fn git_odb_stream_to_fd(repo, oid20, out_fd, max_bytes_opt, out_type_p, out_size_p, out_buf_opt) {
    if gp_stream_object_ex(repo, oid20, out_fd, max_bytes_opt, out_type_p, out_size_p, out_buf_opt, 0) == 0 { return 0; }
    if git_promisor_remote(repo) && git_promisor_fetch_one(repo, oid20) == 0 {
        return gp_stream_object_ex(repo, oid20, out_fd, max_bytes_opt, out_type_p, out_size_p, out_buf_opt, 0);
    }
    return -1;
}

fn git_odb_write(repo, otype, data, len, out_oid20) {
    let tname = git_type_name(otype);
    let oid = g_alloc(24);
    g_oid_hash_object(tname, data, len, oid);
    if out_oid20 { g_oid_copy(out_oid20, oid); }

    if git_odb_exists(repo, oid) { return 0; }
    let path = gp_loose_path(git_repo_odb_dir(repo), oid);

    let hdr = g_strjoin3(tname, " ", g_i64_to_str(len));
    let hlen = g_strlen(hdr);
    let full = g_buf_new(hlen + 1 + len + 16);
    g_buf_append(full, hdr, hlen + 1);
    if len > 0 { g_buf_append(full, data, len); }

    let comp = g_buf_new(g_buf_len(full) + 64);
    if g_zlib_deflate(g_buf_data(full), g_buf_len(full), comp) < 0 {
        g_buf_free(full); g_buf_free(comp);
        return g_set_err("odb deflate failed");
    }
    g_buf_free(full);

    g_mkdir_p(g_path_dirname(path), 493);
    let rc = g_write_file_atomic(path, g_buf_data(comp), g_buf_len(comp), 292);
    g_buf_free(comp);
    if rc < 0 { return g_set_err("cannot write loose object"); }
    return 0;
}

// Single-pass constant-RAM (~2 MiB) streaming loose-object writer for large files (1 MiB .. multi-GiB!)
fn git_odb_write_file(repo, otype, abs_path, out_oid20, out_st) {
    let fd = syscall(2, abs_path, 0, 0, 0, 0, 0);
    if fd < 0 { return g_set_err("cannot open file for odb write"); }
    let st = out_st;
    if !st { st = g_alloc(144); }
    if syscall(5, fd, st, 0, 0, 0, 0) < 0 {
        syscall(3, fd, 0, 0, 0, 0, 0);
        return g_set_err("cannot stat file for odb write");
    }
    let fsz = g_stat_size(st);
    if fsz < 1048576 {
        let buf = g_buf_new(fsz + 64);
        let ok = (g_read_fd_all(fd, buf) == 0);
        syscall(3, fd, 0, 0, 0, 0, 0);
        if !ok { g_buf_free(buf); return g_set_err("cannot read file for odb write"); }
        let rc = git_odb_write(repo, otype, g_buf_data(buf), g_buf_len(buf), out_oid20);
        g_buf_free(buf);
        return rc;
    }

    let odb = git_repo_odb_dir(repo);
    let pid = syscall(39, 0, 0, 0, 0, 0, 0);
    let tmp_path = g_path_join(odb, g_strjoin2("tmp_obj_", g_i64_to_str(pid)));
    let wfd = syscall(2, tmp_path, 577, 292, 0, 0, 0);
    if wfd < 0 {
        syscall(3, fd, 0, 0, 0, 0, 0);
        return g_set_err("cannot create temp loose object");
    }

    let zs = g_zlib_deflate_stream_open(wfd, 0);
    if !zs {
        syscall(3, wfd, 0, 0, 0, 0, 0);
        syscall(3, fd, 0, 0, 0, 0, 0);
        g_unlink(tmp_path);
        return g_set_err("cannot open streaming deflate");
    }

    let tname = git_type_name(otype);
    let hdr = g_strjoin3(tname, " ", g_i64_to_str(fsz));
    let hlen = g_strlen(hdr) + 1;
    let sctx = g_alloc(128);
    g_sha1_init(sctx);
    g_sha1_update(sctx, hdr, hlen);

    let ok = (g_zlib_deflate_stream_write(zs, hdr, hlen) == 0);
    let cbuf = g_raw_alloc(262144);
    if !cbuf { ok = 0; }
    let rem = fsz;
    let done = 0;
    while !done && ok {
        let nr = syscall(0, fd, cbuf, 262144, 0, 0, 0);
        if nr == -4 { nr = 0; }
        else if nr < 0 { ok = 0; }
        else if nr == 0 { done = 1; }
        else {
            g_sha1_update(sctx, cbuf, nr);
            if g_zlib_deflate_stream_write(zs, cbuf, nr) < 0 { ok = 0; }
            rem = rem - nr;
        }
    }
    if cbuf { g_raw_free(cbuf, 262144); }
    syscall(3, fd, 0, 0, 0, 0, 0);

    let close_rc = 0;
    if ok { close_rc = g_zlib_deflate_stream_close(zs); }
    else { g_zlib_deflate_stream_abort(zs); close_rc = -1; }
    if ok && close_rc == 0 { syscall(91, wfd, 292, 0, 0, 0, 0); } // fchmod 0444
    syscall(3, wfd, 0, 0, 0, 0, 0);

    if !ok || close_rc < 0 || rem != 0 {
        g_unlink(tmp_path);
        return g_set_err("streaming loose object write failed");
    }

    let oid = g_alloc(24);
    g_sha1_final(sctx, oid);
    if out_oid20 { g_oid_copy(out_oid20, oid); }

    if git_odb_exists(repo, oid) {
        g_unlink(tmp_path);
        return 0;
    }

    let dst = gp_loose_path(odb, oid);
    g_mkdir_p(g_path_dirname(dst), 493);
    if g_rename(tmp_path, dst) < 0 {
        g_unlink(tmp_path);
        if git_odb_exists(repo, oid) { return 0; }
        return g_set_err("cannot install loose object");
    }
    return 0;
}

fn git_odb_resolve_prefix(repo, hex_prefix, out20) {
    let plen = g_strlen(hex_prefix);
    if plen < 4 || plen > 40 { return 0; }
    let low = g_str_lower(hex_prefix);
    let i = 0;
    while i < plen {
        if g_hex_val(load8(low + i)) < 0 { return 0; }
        i = i + 1;
    }
    if plen == 40 {
        let tmp = g_alloc(24);
        if !g_hex_to_oid(low, tmp) { return 0; }
        if git_odb_exists(repo, tmp) || git_promisor_remote(repo) {
            g_oid_copy(out20, tmp);
            return 1;
        }
        return 0;
    }

    let matches = g_vec_new(8);
    let dir2 = g_strndup(low, 2);
    let rest = low + 2;
    let rlen = plen - 2;
    let ldir = g_path_join(git_repo_odb_dir(repo), dir2);
    let ents = g_listdir(ldir);
    if ents {
        let j = 0;
        while j < g_vec_len(ents) {
            let nm = load64(g_vec_get(ents, j));
            if g_strlen(nm) == 38 && g_memcmp(nm, rest, rlen) == 0 {
                let full_hex = g_strjoin2(dir2, nm);
                let oid = g_alloc(24);
                if g_hex_to_oid(full_hex, oid) { g_vec_push(matches, oid); }
            }
            j = j + 1;
        }
        g_vec_free(ents);
    }

    let packs = git_repo_load_packs(repo);
    let p = 0;
    while p < g_vec_len(packs) {
        gp_idx_find_prefix(g_vec_get(packs, p), low, plen, matches);
        p = p + 1;
    }

    let unique = 0;
    let first = 0;
    let k = 0;
    while k < g_vec_len(matches) {
        let cur = g_vec_get(matches, k);
        if !first { first = cur; unique = 1; }
        else if !g_oid_eq(first, cur) { unique = unique + 1; }
        k = k + 1;
    }
    g_vec_free(matches);

    if unique == 0 { return 0; }
    if unique > 1 { return g_set_err("ambiguous short object ID"); }
    g_oid_copy(out20, first);
    return 1;
}

// ---- Tree Object Model ----

fn git_base_name_compare(n1, m1, n2, m2) {
    let l1 = g_strlen(n1);
    let l2 = g_strlen(n2);
    let l = l1;
    if l2 < l { l = l2; }
    let cmp = g_memcmp(n1, n2, l);
    if cmp != 0 { return cmp; }
    let c1 = load8(n1 + l);
    let c2 = load8(n2 + l);
    if !c1 && (m1 & 61440) == 16384 { c1 = 47; }
    if !c2 && (m2 & 61440) == 16384 { c2 = 47; }
    return c1 - c2;
}

fn go_sort_tree_range(items, lo, hi, tmp) {
    if hi - lo <= 1 { return 0; }
    let mid = lo + (hi - lo) / 2;
    go_sort_tree_range(items, lo, mid, tmp);
    go_sort_tree_range(items, mid, hi, tmp);
    let i = lo;
    let j = mid;
    let k = lo;
    while i < mid && j < hi {
        let a = load64(items + i * 8);
        let b = load64(items + j * 8);
        if git_base_name_compare(load64(a + 8), load64(a), load64(b + 8), load64(b)) <= 0 {
            store64(tmp + k * 8, a); i = i + 1;
        } else {
            store64(tmp + k * 8, b); j = j + 1;
        }
        k = k + 1;
    }
    while i < mid { store64(tmp + k * 8, load64(items + i * 8)); i = i + 1; k = k + 1; }
    while j < hi { store64(tmp + k * 8, load64(items + j * 8)); j = j + 1; k = k + 1; }
    g_memcpy(items + lo * 8, tmp + lo * 8, (hi - lo) * 8);
    return 0;
}

fn git_tree_parse(data, len) {
    let entries = g_vec_new(32);
    let pos = 0;
    while pos < len {
        let m0 = pos;
        while pos < len && load8(data + pos) != 32 { pos = pos + 1; }
        if pos >= len { return entries; }
        let mode = g_oct_to_i64(data + m0, pos - m0);
        pos = pos + 1;
        let n0 = pos;
        while pos < len && load8(data + pos) != 0 { pos = pos + 1; }
        if pos + 21 > len { return entries; }
        let name = g_strndup(data + n0, pos - n0);
        pos = pos + 1;
        let rec = g_alloc(48); // [0]=mode, [8]=name, [16]=oid_ptr, [24..43]=inline oid20
        let oid = rec + 24;
        g_oid_copy(oid, data + pos);
        pos = pos + 20;
        store64(rec, mode);
        store64(rec + 8, name);
        store64(rec + 16, oid);
        g_vec_push(entries, rec);
    }
    return entries;
}

fn git_tree_serialize(entries, out_buf) {
    let n = g_vec_len(entries);
    if n > 1 {
        let tmp = g_raw_alloc(n * 8);
        if tmp {
            go_sort_tree_range(load64(entries), 0, n, tmp);
            g_raw_free(tmp, n * 8);
        }
    }
    g_buf_clear(out_buf);
    let i = 0;
    while i < n {
        let rec = g_vec_get(entries, i);
        let mode = load64(rec);
        let name = load64(rec + 8);
        let oid = load64(rec + 16);
        let mstr = g_i64_to_oct(mode, 1);
        g_buf_puts(out_buf, mstr);
        g_buf_push(out_buf, 32);
        g_buf_puts(out_buf, name);
        g_buf_push(out_buf, 0);
        g_buf_append(out_buf, oid, 20);
        i = i + 1;
    }
    return 0;
}

// Reusable per-depth tree buffers (zero mmap/munmap during recursive walks!)
fn go_get_depth_buf(depth) {
    if !go_tree_bufs { go_tree_bufs = g_alloc(64 * 8); }
    if depth >= 64 { return g_buf_new(8192); }
    let b = load64(go_tree_bufs + depth * 8);
    if !b {
        b = g_buf_new(16384);
        store64(go_tree_bufs + depth * 8, b);
    }
    g_buf_clear(b);
    return b;
}

fn go_tree_flatten_rec(repo, tree_oid20, prefix, out_vec, depth) {
    let buf = go_get_depth_buf(depth);
    let t_p = g_alloc(8);
    if git_odb_read(repo, tree_oid20, t_p, buf) < 0 || load64(t_p) != 2 {
        if depth >= 64 { g_buf_free(buf); }
        return -1;
    }
    let data = g_buf_data(buf);
    let len = g_buf_len(buf);
    let pos = 0;
    let plen = g_strlen(prefix);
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
                    if go_tree_flatten_rec(repo, oid_in, full, out_vec, depth + 1) < 0 {
                        if depth >= 64 { g_buf_free(buf); }
                        return -1;
                    }
                } else {
                    let rec = g_alloc(48);
                    let oid = rec + 24;
                    g_oid_copy(oid, oid_in);
                    store64(rec, mode);
                    store64(rec + 8, full);
                    store64(rec + 16, oid);
                    g_vec_push(out_vec, rec);
                }
            }
        }
    }
    if depth >= 64 { g_buf_free(buf); }
    return 0;
}

fn git_tree_flatten(repo, tree_oid20, prefix, out_vec) {
    return go_tree_flatten_rec(repo, tree_oid20, prefix, out_vec, 0);
}

// High-speed streaming ls-tree directly into one output g_buf (zero intermediate structs!)
fn git_ls_tree_stream(repo, tree_oid20, prefix, plen, recursive, name_only, out_buf, depth) {
    let buf = go_get_depth_buf(depth);
    let t_p = g_alloc(8);
    if git_odb_read(repo, tree_oid20, t_p, buf) < 0 || load64(t_p) != 2 {
        if depth >= 64 { g_buf_free(buf); }
        return -1;
    }
    let data = g_buf_data(buf);
    let len = g_buf_len(buf);
    let pos = 0;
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
                let is_dir = (mode & 61440) == 16384;
                if is_dir && recursive {
                    let sub_len = nlen;
                    let sub = 0;
                    if plen > 0 {
                        sub_len = plen + 1 + nlen;
                        sub = g_alloc(sub_len + 1);
                        g_memcpy(sub, prefix, plen);
                        store8(sub + plen, 47);
                        g_memcpy(sub + plen + 1, data + n0, nlen);
                        store8(sub + sub_len, 0);
                    } else {
                        sub = data + n0;
                    }
                    if git_ls_tree_stream(repo, oid_in, sub, sub_len, 1, name_only, out_buf, depth + 1) < 0 {
                        if depth >= 64 { g_buf_free(buf); }
                        return -1;
                    }
                } else {
                    if !name_only {
                        g_buf_put_oct6(out_buf, mode);
                        if is_dir { g_buf_append(out_buf, " tree ", 6); }
                        else if (mode & 61440) == 57344 { g_buf_append(out_buf, " commit ", 8); }
                        else { g_buf_append(out_buf, " blob ", 6); }
                        g_buf_put_hex20(out_buf, oid_in);
                        g_buf_push(out_buf, 9);
                    }
                    if plen > 0 {
                        g_buf_append(out_buf, prefix, plen);
                        g_buf_push(out_buf, 47);
                    }
                    g_buf_append(out_buf, data + n0, nlen);
                    g_buf_push(out_buf, 10);
                    if g_buf_len(out_buf) >= 245760 {
                        g_write_all(1, g_buf_data(out_buf), g_buf_len(out_buf));
                        g_buf_clear(out_buf);
                    }
                }
            }
        }
    }
    if depth >= 64 { g_buf_free(buf); }
    return 0;
}

// ---- Commit Object Model ----

fn go_parse_ident_ts(line) {
    let gt = g_strrchr(line, 62);
    if !gt { return 0; }
    let p = gt + 1;
    while load8(p) == 32 { p = p + 1; }
    return g_str_to_i64(p);
}

fn git_commit_parse(data, len) {
    let c = g_alloc(88); // [64..83]=inline tree oid20
    let tree = c + 64;
    let parents = g_vec_new(4);
    store64(c, tree);
    store64(c + 8, parents);
    store64(c + 16, "");
    store64(c + 24, "");
    store64(c + 32, "");
    store64(c + 40, 0);
    store64(c + 48, 0);

    let pos = 0;
    let in_hdr = 1;
    while pos < len && in_hdr {
        let start = pos;
        while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
        let end = pos;
        if pos < len { pos = pos + 1; }
        let llen = end - start;
        if llen == 0 {
            in_hdr = 0;
        } else {
            let c0 = load8(data + start);
            if c0 == 116 && llen >= 45 && g_memcmp(data + start, "tree ", 5) == 0 {
                g_hex_to_oid(data + start + 5, tree);
            } else if c0 == 112 && llen >= 47 && g_memcmp(data + start, "parent ", 7) == 0 {
                let poid = g_alloc(24);
                if g_hex_to_oid(data + start + 7, poid) { g_vec_push(parents, poid); }
            } else if c0 == 97 && llen > 7 && g_memcmp(data + start, "author ", 7) == 0 {
                let a = g_strndup(data + start + 7, llen - 7);
                store64(c + 16, a);
                store64(c + 40, go_parse_ident_ts(a));
            } else if c0 == 99 && llen > 10 && g_memcmp(data + start, "committer ", 10) == 0 {
                let cm = g_strndup(data + start + 10, llen - 10);
                store64(c + 24, cm);
                store64(c + 48, go_parse_ident_ts(cm));
            }
        }
    }
    if pos <= len {
        store64(c + 32, g_strndup(data + pos, len - pos));
    }
    return c;
}

fn git_commit_read(repo, oid20) {
    if !go_read_buf { go_read_buf = g_buf_new(16384); }
    let t_p = g_alloc(8);
    if git_odb_read(repo, oid20, t_p, go_read_buf) < 0 { return 0; }
    if load64(t_p) != 1 { return 0; }
    return git_commit_parse(g_buf_data(go_read_buf), g_buf_len(go_read_buf));
}

// Prepare exactly the bytes to be stored, including the final LF. Signers
// consume this same buffer before the optional gpgsig header is inserted.
fn go_commit_buffer(tree_oid20, parents_vec, author_line, committer_line, msg) {
    if g_strchr(author_line, 10) || g_strchr(author_line, 13)
       || g_strchr(committer_line, 10) || g_strchr(committer_line, 13) {
        return g_set_err("invalid newline in commit identity");
    }
    let size = 96 + g_strlen(author_line) + g_strlen(committer_line) + g_strlen(msg);
    if parents_vec { size = size + 48 * g_vec_len(parents_vec); }
    let b = g_buf_new(size);
    if !b { return g_set_err("cannot allocate commit buffer"); }
    g_buf_puts(b, "tree ");
    g_buf_put_hex20(b, tree_oid20);
    g_buf_push(b, 10);
    if parents_vec {
        let i = 0;
        while i < g_vec_len(parents_vec) {
            g_buf_puts(b, "parent ");
            g_buf_put_hex20(b, g_vec_get(parents_vec, i));
            g_buf_push(b, 10);
            i = i + 1;
        }
    }
    g_buf_puts(b, "author ");
    g_buf_puts(b, author_line);
    g_buf_puts(b, "\ncommitter ");
    g_buf_puts(b, committer_line);
    g_buf_puts(b, "\n\n");
    g_buf_puts(b, msg);
    if g_strlen(msg) == 0 || load8(msg + g_strlen(msg) - 1) != 10 { g_buf_push(b, 10); }
    return b;
}

fn go_write_commit(repo, b, out_oid20) {
    if b <= 0 { return -1; }
    let rc = git_odb_write(repo, 1, g_buf_data(b), g_buf_len(b), out_oid20);
    g_buf_free(b);
    return rc;
}

fn git_commit_create(repo, tree_oid20, parents_vec, author_line, committer_line, msg, out_oid20) {
    let b = go_commit_buffer(tree_oid20, parents_vec, author_line, committer_line, msg);
    return go_write_commit(repo, b, out_oid20);
}

// ---- Annotated Tag Parser & Peel ----

fn git_tag_parse(data, len) {
    let t = g_alloc(40);
    let obj = g_alloc(24);
    store64(t, obj);
    store64(t + 8, 0);
    store64(t + 16, "");
    store64(t + 24, "");
    store64(t + 32, "");
    let pos = 0;
    let in_hdr = 1;
    while pos < len && in_hdr {
        let start = pos;
        while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
        let end = pos;
        if pos < len { pos = pos + 1; }
        if end == start { in_hdr = 0; }
        else {
            let line = g_strndup(data + start, end - start);
            if g_starts_with(line, "object ") && g_strlen(line) >= 47 { g_hex_to_oid(line + 7, obj); }
            else if g_starts_with(line, "type ") { store64(t + 8, git_type_from_name(line + 5)); }
            else if g_starts_with(line, "tag ") { store64(t + 16, g_strdup(line + 4)); }
            else if g_starts_with(line, "tagger ") { store64(t + 24, g_strdup(line + 7)); }
        }
    }
    if pos <= len { store64(t + 32, g_strndup(data + pos, len - pos)); }
    return t;
}

fn git_peel_to_type(repo, oid20, want_type, out20) {
    let cur = g_alloc(24);
    g_oid_copy(cur, oid20);
    if !go_read_buf { go_read_buf = g_buf_new(16384); }
    let t_p = g_alloc(8);
    let depth = 0;
    while depth < 16 {
        if git_odb_read(repo, cur, t_p, go_read_buf) < 0 { return -1; }
        let ot = load64(t_p);
        if want_type == 0 {
            if ot != 4 { g_oid_copy(out20, cur); return 0; }
            let tg = git_tag_parse(g_buf_data(go_read_buf), g_buf_len(go_read_buf));
            g_oid_copy(cur, load64(tg));
        } else if ot == want_type {
            g_oid_copy(out20, cur);
            return 0;
        } else if ot == 4 {
            let tg = git_tag_parse(g_buf_data(go_read_buf), g_buf_len(go_read_buf));
            g_oid_copy(cur, load64(tg));
        } else if ot == 1 && want_type == 2 {
            let cm = git_commit_parse(g_buf_data(go_read_buf), g_buf_len(go_read_buf));
            g_oid_copy(out20, load64(cm));
            return 0;
        } else {
            return -1;
        }
        depth = depth + 1;
    }
    return -1;
}

// ---- Revision Expression Parser ----

fn go_resolve_base_rev(repo, name, out20) {
    if g_streq(name, "@") || g_streq(name, "HEAD") {
        if git_ref_resolve(repo, "HEAD", out20) { return 0; }
        return -1;
    }
    if git_ref_resolve(repo, name, out20) { return 0; }
    if git_ref_resolve(repo, g_strjoin2("refs/", name), out20) { return 0; }
    if git_ref_resolve(repo, g_strjoin2("refs/tags/", name), out20) { return 0; }
    if git_ref_resolve(repo, g_strjoin2("refs/heads/", name), out20) { return 0; }
    if git_ref_resolve(repo, g_strjoin2("refs/remotes/", name), out20) { return 0; }
    if git_ref_resolve(repo, g_strjoin3("refs/remotes/", name, "/HEAD"), out20) { return 0; }

    let rc = git_odb_resolve_prefix(repo, name, out20);
    if rc == 1 { return 0; }
    return -1;
}

// Walk a relative path ("dir/sub/file") inside a tree OID, outputting target OID (and optional mode).
fn git_tree_lookup_path(repo, tree_oid20, rel_path, out_oid20, out_mode_p) {
    let cur = g_alloc(24);
    g_oid_copy(cur, tree_oid20);
    let p = rel_path;
    while load8(p) == 47 { p = p + 1; }
    if load8(p) == 0 {
        g_oid_copy(out_oid20, cur);
        if out_mode_p { store64(out_mode_p, 16384); }
        return 0;
    }
    let buf = g_buf_new(8192);
    let t_p = g_alloc(8);
    while load8(p) != 0 {
        let slash = g_strchr(p, 47);
        let seg_len = g_strlen(p);
        let next_p = p + seg_len;
        if slash {
            seg_len = slash - p;
            next_p = slash + 1;
            while load8(next_p) == 47 { next_p = next_p + 1; }
        }
        if git_odb_read(repo, cur, t_p, buf) < 0 || load64(t_p) != 2 {
            g_buf_free(buf);
            return g_set_err("not a tree while resolving path");
        }
        let data = g_buf_data(buf);
        let len = g_buf_len(buf);
        let pos = 0;
        let found = 0;
        let fmode = 0;
        while pos < len && !found {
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
                    if nlen == seg_len && g_memcmp(data + n0, p, seg_len) == 0 {
                        g_oid_copy(cur, data + pos + 1);
                        fmode = mode;
                        found = 1;
                    }
                    pos = pos + 21;
                }
            }
        }
        if !found {
            g_buf_free(buf);
            return g_set_err("path not found in tree");
        }
        if load8(next_p) == 0 {
            g_oid_copy(out_oid20, cur);
            if out_mode_p { store64(out_mode_p, fmode); }
            g_buf_free(buf);
            return 0;
        }
        if (fmode & 61440) != 16384 {
            g_buf_free(buf);
            return g_set_err("path component is not a tree");
        }
        p = next_p;
    }
    g_buf_free(buf);
    return g_set_err("path not found in tree");
}

fn git_rev_parse(repo, spec, out20) {
    if !spec || g_strlen(spec) == 0 { return g_set_err("empty revision spec"); }
    // Handle <rev>:<path> syntax (e.g. HEAD:README, main:src/app.c)
    let colon = g_strchr(spec, 58);
    if colon && colon > spec {
        let rev_part = g_strndup(spec, colon - spec);
        let path_part = colon + 1;
        let base_oid = g_alloc(24);
        if git_rev_parse(repo, rev_part, base_oid) < 0 { return -1; }
        let tree_oid = g_alloc(24);
        if git_peel_to_type(repo, base_oid, 2, tree_oid) < 0 { return g_set_err("not a tree-ish"); }
        return git_tree_lookup_path(repo, tree_oid, path_part, out20, 0);
    }
    let slen = g_strlen(spec);
    let cut = 0;
    while cut < slen && load8(spec + cut) != 126 && load8(spec + cut) != 94 { cut = cut + 1; }
    let base = g_strndup(spec, cut);
    let cur = g_alloc(24);
    if go_resolve_base_rev(repo, base, cur) < 0 { return g_set_err("unknown revision"); }

    let pos = cut;
    while pos < slen {
        let ch = load8(spec + pos);
        pos = pos + 1;
        if ch == 126 {
            let cnt = 1;
            if pos < slen && load8(spec + pos) >= 48 && load8(spec + pos) <= 57 {
                cnt = 0;
                while pos < slen && load8(spec + pos) >= 48 && load8(spec + pos) <= 57 {
                    cnt = cnt * 10 + (load8(spec + pos) - 48);
                    pos = pos + 1;
                }
            }
            let k = 0;
            while k < cnt {
                if git_peel_to_type(repo, cur, 1, cur) < 0 { return g_set_err("not a commit"); }
                let cm = git_commit_read(repo, cur);
                if !cm || g_vec_len(load64(cm + 8)) < 1 { return g_set_err("commit has no parent"); }
                g_oid_copy(cur, g_vec_get(load64(cm + 8), 0));
                k = k + 1;
            }
        } else if ch == 94 {
            if pos < slen && load8(spec + pos) == 123 {
                pos = pos + 1;
                let s0 = pos;
                while pos < slen && load8(spec + pos) != 125 { pos = pos + 1; }
                if pos >= slen { return g_set_err("unterminated ^{...}"); }
                let kind = g_strndup(spec + s0, pos - s0);
                pos = pos + 1;
                if g_strlen(kind) == 0 {
                    if git_peel_to_type(repo, cur, 0, cur) < 0 { return g_set_err("peel failed"); }
                } else {
                    let wt = git_type_from_name(kind);
                    if wt <= 0 || git_peel_to_type(repo, cur, wt, cur) < 0 {
                        return g_set_err("cannot peel object to requested type");
                    }
                }
            } else {
                let pnum = 1;
                if pos < slen && load8(spec + pos) >= 48 && load8(spec + pos) <= 57 {
                    pnum = 0;
                    while pos < slen && load8(spec + pos) >= 48 && load8(spec + pos) <= 57 {
                        pnum = pnum * 10 + (load8(spec + pos) - 48);
                        pos = pos + 1;
                    }
                }
                if pnum == 0 {
                    if git_peel_to_type(repo, cur, 1, cur) < 0 { return g_set_err("not a commit"); }
                } else {
                    if git_peel_to_type(repo, cur, 1, cur) < 0 { return g_set_err("not a commit"); }
                    let cm = git_commit_read(repo, cur);
                    if !cm || g_vec_len(load64(cm + 8)) < pnum { return g_set_err("parent index out of range"); }
                    g_oid_copy(cur, g_vec_get(load64(cm + 8), pnum - 1));
                }
            }
        } else {
            return g_set_err("invalid revision suffix");
        }
    }
    g_oid_copy(out20, cur);
    return 0;
}
