// High-speed working tree operations: parallel native add/status, TREE cache-tree
// skip, d_type zero-lstat directory walk, checkout/switch, restore, and reset.

import "ignore.flex";

global gw_dent_bufs = 0;

fn git_wt_rel_path(repo, user_path) {
    let wt = git_repo_work_tree(repo);
    if !wt { return 0; }
    let abs = user_path;
    if load8(abs) != 47 {
        let cwd = g_getcwd();
        if !cwd { return 0; }
        abs = g_path_join(cwd, user_path);
    }
    let segs = g_vec_new(16);
    let n = g_strlen(abs);
    let i = 0;
    while i < n {
        while i < n && load8(abs + i) == 47 { i = i + 1; }
        let s0 = i;
        while i < n && load8(abs + i) != 47 { i = i + 1; }
        if i > s0 {
            let seg = g_strndup(abs + s0, i - s0);
            if g_streq(seg, ".") { }
            else if g_streq(seg, "..") { if g_vec_len(segs) > 0 { g_vec_pop(segs); } }
            else { g_vec_push(segs, seg); }
        }
    }
    let b = g_buf_new(256);
    if g_vec_len(segs) == 0 {
        g_buf_puts(b, "/");
    } else {
        let k = 0;
        while k < g_vec_len(segs) {
            g_buf_push(b, 47);
            g_buf_puts(b, g_vec_get(segs, k));
            k = k + 1;
        }
    }
    g_vec_free(segs);
    let norm = g_buf_to_str(b);
    g_buf_free(b);

    let wt_n = g_strlen(wt);
    if g_streq(norm, wt) { return ""; }
    if g_strncmp(norm, wt, wt_n) == 0 && load8(norm + wt_n) == 47 {
        return g_strdup(norm + wt_n + 1);
    }
    if load8(user_path) != 47 {
        let p = user_path;
        if g_streq(p, ".") || g_streq(p, "./") { return ""; }
        while g_starts_with(p, "./") { p = p + 2; }
        return g_strip_trailing_slash(p);
    }
    return 0;
}

fn git_wt_hash_file(repo, abs_path, write_odb, out_mode_ptr, out_oid20, out_st) {
    let st = out_st;
    if !st { st = g_alloc(144); }
    if g_lstat(abs_path, st) != 0 { return -1; }
    let smode = g_stat_mode(st);
    let ftype = smode & 61440;

    if ftype == 40960 {
        let target = g_readlink(abs_path);
        if !target { return -1; }
        let tlen = g_strlen(target);
        if out_mode_ptr { store64(out_mode_ptr, 40960); }
        if write_odb { return git_odb_write(repo, 3, target, tlen, out_oid20); }
        g_oid_hash_object("blob", target, tlen, out_oid20);
        return 0;
    }

    if ftype != 32768 { return -1; }
    let gmode = 33188;
    if (smode & 73) != 0 { gmode = 33261; }
    if out_mode_ptr { store64(out_mode_ptr, gmode); }

    let fsz = g_stat_size(st);
    if fsz >= 1048576 {
        if write_odb {
            return git_odb_write_file(repo, 3, abs_path, out_oid20, 0);
        }
        // Streaming constant-RAM SHA-1 for large files (>= 1 MiB)
        let fd = syscall(2, abs_path, 0, 0, 0, 0, 0);
        if fd < 0 { return -1; }
        let sctx = g_alloc(128);
        g_sha1_init(sctx);
        let hdr = g_strjoin3("blob", " ", g_i64_to_str(fsz));
        g_sha1_update(sctx, hdr, g_strlen(hdr) + 1);
        let cbuf = g_raw_alloc(262144);
        let ok = (cbuf != 0);
        let done = 0;
        while !done && ok {
            let nr = syscall(0, fd, cbuf, 262144, 0, 0, 0);
            if nr == -4 { nr = 0; }
            else if nr < 0 { ok = 0; }
            else if nr == 0 { done = 1; }
            else { g_sha1_update(sctx, cbuf, nr); }
        }
        if cbuf { g_raw_free(cbuf, 262144); }
        syscall(3, fd, 0, 0, 0, 0, 0);
        if !ok { return -1; }
        g_sha1_final(sctx, out_oid20);
        return 0;
    }

    let buf = g_buf_new(4096);
    if g_read_file(abs_path, buf) < 0 { g_buf_free(buf); return -1; }
    let rc = 0;
    if write_odb { rc = git_odb_write(repo, 3, g_buf_data(buf), g_buf_len(buf), out_oid20); }
    else { g_oid_hash_object("blob", g_buf_data(buf), g_buf_len(buf), out_oid20); }
    g_buf_free(buf);
    return rc;
}

fn git_wt_entry_dirty(repo, entry) {
    let wt = git_repo_work_tree(repo);
    let rel = git_idx_entry_path(entry);
    let abs = g_path_join(wt, rel);
    let st = g_alloc(144);
    if g_lstat(abs, st) != 0 { return 2; }

    let smode = g_stat_mode(st);
    let ftype = smode & 61440;
    if git_idx_entry_mode(entry) == 57344 {
        if ftype == 16384 { return 0; }
        return 1;
    }
    let gmode = 0;
    if ftype == 40960 { gmode = 40960; }
    else if ftype == 32768 {
        if (smode & 73) != 0 { gmode = 33261; } else { gmode = 33188; }
    } else { return 1; }
    if gmode != git_idx_entry_mode(entry) { return 1; }

    let mtime_s = load64(st + 88) & 0xffffffff;
    let mtime_ns = load64(st + 96) & 0xffffffff;
    let fsz = load64(st + 48) & 0xffffffff;
    let ino = load64(st + 8) & 0xffffffff;
    if load64(entry + 16) != 0
        && load64(entry + 16) == mtime_s
        && load64(entry + 24) == mtime_ns
        && load64(entry + 72) == fsz
        && load64(entry + 40) == ino {
        return 0;
    }

    let oid = g_alloc(24);
    let m_p = g_alloc(8);
    if git_wt_hash_file(repo, abs, 0, m_p, oid, st) < 0 { return 1; }
    if load64(m_p) != git_idx_entry_mode(entry) { return 1; }
    if !g_oid_eq(oid, git_idx_entry_oid(entry)) { return 1; }
    return 0;
}

fn gw_get_dent_buf(depth) {
    if !gw_dent_bufs { gw_dent_bufs = g_alloc(64 * 8); }
    if depth >= 64 { return g_raw_alloc(32768); }
    let p = load64(gw_dent_bufs + depth * 8);
    if !p {
        p = g_raw_alloc(32768);
        store64(gw_dent_bufs + depth * 8, p);
    }
    return p;
}

// Fast d_type directory walker using per-depth reusable getdents64 buffers.
// If skip_tracked_entries != 0, skips any file already present in sorted index (O(log N))
// without even running .gitignore rules on tracked files!
fn gw_walk_dir_ex(wt, rel_dir, rules, out_paths, skip_tracked_entries, depth) {
    let abs_dir = wt;
    let rlen = g_strlen(rel_dir);
    if rlen > 0 { abs_dir = g_path_join(wt, rel_dir); }

    let fd = syscall(2, abs_dir, 65536, 0, 0, 0, 0);
    if fd < 0 { return 0; }
    let buf = gw_get_dent_buf(depth);
    if !buf { syscall(3, fd, 0, 0, 0, 0, 0); return 0; }

    // First collect dir names & types in this directory (detecting local .gitignore without extra syscall!)
    let names = g_vec_new(32);
    let types = g_vec_new(32);
    let has_local_gi = 0;
    let done = 0;
    while !done {
        let n = syscall(217, fd, buf, 32768, 0, 0, 0);
        if n <= 0 { done = 1; }
        else {
            let off = 0;
            while off < n {
                let reclen = g_le16(buf + off + 16);
                let dtype = load8(buf + off + 18);
                let nm = buf + off + 19;
                if !(load8(nm) == 46 && (load8(nm + 1) == 0 || (load8(nm + 1) == 46 && load8(nm + 2) == 0))) {
                    if rlen > 0 && load8(nm) == 46 && g_streq(nm, ".gitignore") {
                        has_local_gi = 1;
                    }
                    g_vec_push(names, g_strdup(nm));
                    g_vec_push(types, dtype);
                }
                if reclen <= 0 { off = n; } else { off = off + reclen; }
            }
        }
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    if depth >= 64 { g_raw_free(buf, 32768); }

    let saved_rules = g_vec_len(rules);
    if has_local_gi {
        git_ignore_add_file(rules, g_path_join(abs_dir, ".gitignore"), rel_dir);
    }

    let i = 0;
    let cnt = g_vec_len(names);
    while i < cnt {
        let name = g_vec_get(names, i);
        let dt = g_vec_get(types, i);
        let is_d = 0;
        if dt == 4 { is_d = 1; }
        else if dt == 0 { is_d = g_is_lstat_dir(g_path_join(abs_dir, name)); }

        // Fast skip ".git" at top level without building string
        if is_d && rlen == 0 && g_streq(name, ".git") {
            // skip .git
        } else {
            let rel = name;
            if rlen > 0 { rel = g_strjoin3(rel_dir, "/", name); }
            if is_d {
                if !git_ignore_is_ignored(rules, rel, 1) {
                    gw_walk_dir_ex(wt, rel, rules, out_paths, skip_tracked_entries, depth + 1);
                }
            } else {
                let tracked = 0;
                if skip_tracked_entries {
                    tracked = (git_index_find_any_stage(skip_tracked_entries, rel) >= 0);
                }
                if !tracked && !git_ignore_is_ignored(rules, rel, 0) {
                    g_vec_push(out_paths, rel);
                }
            }
        }
        i = i + 1;
    }

    g_vec_free(names);
    g_vec_free(types);
    store64(rules + 8, saved_rules);
    return 0;
}

fn gw_walk_dir(wt, rel_dir, rules, out_paths) {
    return gw_walk_dir_ex(wt, rel_dir, rules, out_paths, 0, 0);
}

// ---- Staging (git add / git rm) with 8-thread parallel blob hashing & deflation ----

fn gw_stage_one_file(repo, entries, rel) {
    let abs = g_path_join(git_repo_work_tree(repo), rel);
    let st = g_alloc(144);
    let m_p = g_alloc(8);
    let oid = g_alloc(24);
    if git_wt_hash_file(repo, abs, 1, m_p, oid, st) < 0 {
        return g_set_err("cannot hash file for staging");
    }
    let e = git_idx_entry_new(rel, load64(m_p), oid, 0);
    git_idx_entry_set_stat(e, st);
    git_index_upsert(entries, e);
    return 0;
}

fn gw_stage_batch_parallel(repo, entries, files) {
    let n = g_vec_len(files);
    if n == 0 { return 0; }
    let wt = git_repo_work_tree(repo);
    let odb = git_repo_odb_dir(repo);

    // Pre-allocate index entry structs for all n files on main thread
    let slab = g_alloc(n * 128);
    let out_ents = g_raw_alloc(n * 8);
    let i = 0;
    while i < n {
        let rel = g_vec_get(files, i);
        let e = slab + i * 128;
        g_memset(e, 0, 128);
        store64(e + 80, e + 104);
        let nlen = g_strlen(rel);
        let fl = nlen;
        if fl > 4095 { fl = 4095; }
        store64(e + 88, fl);
        store64(e + 96, rel);
        store64(out_ents + i * 8, e);
        i = i + 1;
    }

    if n >= 32 && gn_init() {
        gz_init_tables();
        let nthreads = 8;
        if n < 128 { nthreads = 4; }
        let scratch_all = g_raw_alloc(nthreads * 524288);
        let ths = g_alloc(nthreads * 8);
        let descs = g_alloc(nthreads * 144);
        let chunk = (n + nthreads - 1) / nthreads;
        let t = 0;
        while t < nthreads {
            let lo = t * chunk;
            let hi = lo + chunk;
            if hi > n { hi = n; }
            if lo < hi {
                let d = descs + t * 144;
                store64(d + 0, load64(files));
                store64(d + 8, lo);
                store64(d + 16, hi);
                store64(d + 24, wt);
                store64(d + 32, odb);
                store64(d + 40, out_ents);
                store64(d + 48, scratch_all + t * 524288);
                store64(d + 56, gn_k_sha1_blocks);
                store64(d + 64, gn_k_deflate_fast);
                store64(d + 72, gn_k_adler32);
                store64(d + 80, gz_fixed_lit_enc);
                store64(d + 88, gz_len_base);
                store64(d + 96, gz_len_extra);
                store64(d + 104, gz_dist_base);
                store64(d + 112, gz_dist_extra);
                store64(d + 120, gz_rev5);
                store64(ths + t * 8, gn_thread_start(gn_k_add_blob, d));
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
        g_raw_free(scratch_all, nthreads * 524288);
    }

    // Handle any entries not processed by workers (symlinks, >200KiB, or small batches) on main thread,
    // and insert into index cleanly with a single sort!
    let had_existing = g_vec_len(entries) > 0;
    let st = g_alloc(144);
    let m_p = g_alloc(8);
    i = 0;
    while i < n {
        let e = load64(out_ents + i * 8);
        let rel = load64(e + 96);
        if load64(e + 48) == 0 {
            let abs = g_path_join(wt, rel);
            if git_wt_hash_file(repo, abs, 1, m_p, load64(e + 80), st) < 0 {
                g_raw_free(out_ents, n * 8);
                return g_set_err("cannot hash file for staging");
            }
            store64(e + 48, load64(m_p));
            git_idx_entry_set_stat(e, st);
        }
        if had_existing {
            // Fast O(log N) replace if already in stage 0, else mark for batch push
            let idx = git_index_find(entries, rel, 0);
            if idx >= 0 && git_index_find(entries, rel, 1) < 0 && git_index_find(entries, rel, 2) < 0 && git_index_find(entries, rel, 3) < 0 {
                g_vec_set(entries, idx, e);
            } else {
                git_index_remove_path(entries, rel);
                g_vec_push(entries, e);
            }
        } else {
            g_vec_push(entries, e);
        }
        i = i + 1;
    }
    g_raw_free(out_ents, n * 8);
    git_index_sort(entries);
    return 0;
}

fn git_wt_add_path(repo, entries, user_path, include_deleted) {
    let rel = git_wt_rel_path(repo, user_path);
    if !rel { return g_set_err("path is outside repository"); }
    let wt = git_repo_work_tree(repo);
    let abs = wt;
    if g_strlen(rel) > 0 { abs = g_path_join(wt, rel); }

    let rules = git_ignore_load(repo);
    if !g_exists(abs) {
        let removed = git_index_remove_path(entries, rel);
        g_vec_free(rules);
        if removed > 0 { return 0; }
        return g_set_err("pathspec did not match any files");
    }

    if g_is_lstat_dir(abs) {
        let files = g_vec_new(256);
        gw_walk_dir(wt, rel, rules, files);
        if gw_stage_batch_parallel(repo, entries, files) < 0 {
            g_vec_free(files);
            g_vec_free(rules);
            return -1;
        }
        g_vec_free(files);

        if include_deleted {
            let plen = g_strlen(rel);
            let k = 0;
            let to_del = g_vec_new(16);
            while k < g_vec_len(entries) {
                let ep = git_idx_entry_path(g_vec_get(entries, k));
                let in_dir = (plen == 0) || (g_strncmp(ep, rel, plen) == 0 && load8(ep + plen) == 47);
                if in_dir && !g_exists(g_path_join(wt, ep)) { g_vec_push(to_del, ep); }
                k = k + 1;
            }
            k = 0;
            while k < g_vec_len(to_del) { git_index_remove_path(entries, g_vec_get(to_del, k)); k = k + 1; }
            g_vec_free(to_del);
        }
    } else {
        if gw_stage_one_file(repo, entries, rel) < 0 {
            g_vec_free(rules);
            return -1;
        }
    }
    g_vec_free(rules);
    return 0;
}

fn gw_cleanup_empty_dirs(wt, rel_path) {
    let dir = g_path_dirname(rel_path);
    while g_strlen(dir) > 0 && !g_streq(dir, ".") && !g_streq(dir, "/") {
        let abs = g_path_join(wt, dir);
        if g_rmdir(abs) != 0 { return 0; }
        dir = g_path_dirname(dir);
    }
    return 0;
}

fn git_wt_rm(repo, entries, user_path, cached_only) {
    let rel = git_wt_rel_path(repo, user_path);
    if !rel || g_strlen(rel) == 0 { return g_set_err("invalid path for rm"); }
    let wt = git_repo_work_tree(repo);
    let rlen = g_strlen(rel);

    let matched = g_vec_new(16);
    let i = 0;
    while i < g_vec_len(entries) {
        let ep = git_idx_entry_path(g_vec_get(entries, i));
        if g_streq(ep, rel) || (g_strncmp(ep, rel, rlen) == 0 && load8(ep + rlen) == 47) {
            g_vec_push(matched, ep);
        }
        i = i + 1;
    }
    if g_vec_len(matched) == 0 {
        g_vec_free(matched);
        return g_set_err("pathspec did not match any tracked files");
    }
    i = 0;
    while i < g_vec_len(matched) {
        let ep = g_vec_get(matched, i);
        git_index_remove_path(entries, ep);
        if !cached_only {
            g_unlink(g_path_join(wt, ep));
            gw_cleanup_empty_dirs(wt, ep);
        }
        i = i + 1;
    }
    g_vec_free(matched);
    return 0;
}

// ---- High-Speed O(N) + Parallel Status Engine ----

fn gw_find_flat(flat, path) {
    let lo = 0;
    let hi = g_vec_len(flat);
    while lo < hi {
        let mid = lo + (hi - lo) / 2;
        let c = g_strcmp(load64(g_vec_get(flat, mid) + 8), path);
        if c == 0 { return g_vec_get(flat, mid); }
        if c < 0 { lo = mid + 1; } else { hi = mid; }
    }
    return 0;
}

fn gw_sort_flat_range(items, lo, hi, tmp) {
    if hi - lo <= 1 { return 0; }
    let mid = lo + (hi - lo) / 2;
    gw_sort_flat_range(items, lo, mid, tmp);
    gw_sort_flat_range(items, mid, hi, tmp);
    let i = lo;
    let j = mid;
    let k = lo;
    while i < mid && j < hi {
        let a = load64(items + i * 8);
        let b = load64(items + j * 8);
        if g_strcmp(load64(a + 8), load64(b + 8)) <= 0 { store64(tmp + k * 8, a); i = i + 1; }
        else { store64(tmp + k * 8, b); j = j + 1; }
        k = k + 1;
    }
    while i < mid { store64(tmp + k * 8, load64(items + i * 8)); i = i + 1; k = k + 1; }
    while j < hi { store64(tmp + k * 8, load64(items + j * 8)); j = j + 1; k = k + 1; }
    g_memcpy(items + lo * 8, tmp + lo * 8, (hi - lo) * 8);
    return 0;
}

fn git_tree_flatten_sorted(repo, tree_oid20) {
    let flat = g_vec_new(64);
    if !tree_oid20 { return flat; }
    git_tree_flatten(repo, tree_oid20, "", flat);
    let n = g_vec_len(flat);
    if n > 1 {
        let tmp = g_raw_alloc(n * 8);
        if tmp {
            gw_sort_flat_range(load64(flat), 0, n, tmp);
            g_raw_free(tmp, n * 8);
        }
    }
    return flat;
}

fn gw_sort_status_range(items, lo, hi, tmp) {
    if hi - lo <= 1 { return 0; }
    let mid = lo + (hi - lo) / 2;
    gw_sort_status_range(items, lo, mid, tmp);
    gw_sort_status_range(items, mid, hi, tmp);
    let i = lo;
    let j = mid;
    let k = lo;
    while i < mid && j < hi {
        let a = load64(items + i * 8);
        let b = load64(items + j * 8);
        if g_strcmp(load64(a), load64(b)) <= 0 { store64(tmp + k * 8, a); i = i + 1; }
        else { store64(tmp + k * 8, b); j = j + 1; }
        k = k + 1;
    }
    while i < mid { store64(tmp + k * 8, load64(items + i * 8)); i = i + 1; k = k + 1; }
    while j < hi { store64(tmp + k * 8, load64(items + j * 8)); j = j + 1; k = k + 1; }
    g_memcpy(items + lo * 8, tmp + lo * 8, (hi - lo) * 8);
    return 0;
}

fn git_wt_status(repo) {
    let entries = git_index_read(repo);
    if !entries { return 0; }
    let n = g_vec_len(entries);
    let wt = git_repo_work_tree(repo);

    // 1. Check HEAD tree vs index: if TREE cache-tree matches HEAD^{tree} and no conflicts, skip HEAD flatten!
    let head_oid = g_alloc(24);
    let has_head = git_head_resolve(repo, head_oid);
    let head_matches_index = 0;
    let head_flat = 0;
    if has_head {
        let cm = git_commit_read(repo, head_oid);
        if cm {
            let ct_root = load64(repo + 48);
            if ct_root && g_oid_eq(ct_root, load64(cm)) && !git_index_has_conflicts(entries) {
                head_matches_index = 1;
            } else {
                head_flat = git_tree_flatten_sorted(repo, load64(cm));
            }
        }
    }
    if !head_matches_index && !head_flat { head_flat = g_vec_new(4); }

    // 2. Parallel lstat across 8 kernel threads for all tracked index entries!
    let wt_dirty = g_raw_alloc(n + 16);
    if n >= 256 && gn_init() {
        let nthreads = 8;
        let ths = g_alloc(nthreads * 8);
        let descs = g_alloc(nthreads * 64);
        let wt_len = g_strlen(wt);
        let chunk = (n + nthreads - 1) / nthreads;
        let t = 0;
        while t < nthreads {
            let lo = t * chunk;
            let hi = lo + chunk;
            if hi > n { hi = n; }
            if lo < hi {
                let d = descs + t * 64;
                store64(d + 0, load64(entries));
                store64(d + 8, lo);
                store64(d + 16, hi);
                store64(d + 24, wt);
                store64(d + 32, wt_len);
                store64(d + 40, wt_dirty);
                store64(ths + t * 8, gn_thread_start(gn_k_lstat_worker, d));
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
    } else if n > 0 && gn_init() {
        let d = g_alloc(64);
        store64(d + 0, load64(entries));
        store64(d + 8, 0);
        store64(d + 16, n);
        store64(d + 24, wt);
        store64(d + 32, g_strlen(wt));
        store64(d + 40, wt_dirty);
        native_call1(gn_k_lstat_worker, d);
    } else {
        let i = 0;
        while i < n { store8(wt_dirty + i, 1); i = i + 1; }
    }

    // 3. Combine staged status + worktree status in O(N)
    let items = g_vec_new(32);
    let i = 0;
    let hi_ptr = 0;
    let hlen = 0;
    if head_flat { hlen = g_vec_len(head_flat); }
    let prev_path = "";

    while i < n {
        let e = g_vec_get(entries, i);
        let path = git_idx_entry_path(e);
        if !g_streq(path, prev_path) {
            prev_path = path;
            let stage = git_idx_entry_stage(e);
            if stage != 0 {
                let rec = g_alloc(24);
                store64(rec, path);
                store64(rec + 8, 85);
                store64(rec + 16, 85);
                g_vec_push(items, rec);
            } else {
                let sc = 32;
                if !head_matches_index {
                    // Advance head_flat pointer in lockstep (both sorted!)
                    while hi_ptr < hlen && g_strcmp(load64(g_vec_get(head_flat, hi_ptr) + 8), path) < 0 {
                        let del_p = load64(g_vec_get(head_flat, hi_ptr) + 8);
                        if git_index_find_any_stage(entries, del_p) < 0 {
                            let drec = g_alloc(24);
                            store64(drec, del_p);
                            store64(drec + 8, 68);
                            store64(drec + 16, 32);
                            g_vec_push(items, drec);
                        }
                        hi_ptr = hi_ptr + 1;
                    }
                    if hi_ptr < hlen && g_streq(load64(g_vec_get(head_flat, hi_ptr) + 8), path) {
                        let hf = g_vec_get(head_flat, hi_ptr);
                        if load64(hf) != git_idx_entry_mode(e) || !g_oid_eq(load64(hf + 16), git_idx_entry_oid(e)) {
                            sc = 77;
                        }
                        hi_ptr = hi_ptr + 1;
                    } else {
                        sc = 65;
                    }
                }

                let wc = 32;
                let code = load8(wt_dirty + i);
                if code == 2 { wc = 68; }
                else if code == 3 { wc = 77; }
                else if code == 1 {
                    let dirty = git_wt_entry_dirty(repo, e);
                    if dirty == 1 { wc = 77; }
                    else if dirty == 2 { wc = 68; }
                }

                if sc != 32 || wc != 32 {
                    let rec = g_alloc(24);
                    store64(rec, path);
                    store64(rec + 8, sc);
                    store64(rec + 16, wc);
                    g_vec_push(items, rec);
                }
            }
        }
        i = i + 1;
    }

    // Remaining deleted files from HEAD
    if !head_matches_index {
        while hi_ptr < hlen {
            let del_p = load64(g_vec_get(head_flat, hi_ptr) + 8);
            if git_index_find_any_stage(entries, del_p) < 0 {
                let drec = g_alloc(24);
                store64(drec, del_p);
                store64(drec + 8, 68);
                store64(drec + 16, 32);
                g_vec_push(items, drec);
            }
            hi_ptr = hi_ptr + 1;
        }
    }

    g_raw_free(wt_dirty, n + 16);

    // 4. Native fast untracked walk (work-stealing 8-thread parallel walk for large repos!)
    // Skip loading .gitignore completely when there are zero untracked candidates!
    let untracked = g_vec_new(32);
    if n >= 2048 && gn_init() {
        // Phase A: Depth-2 seed walk on main thread collects ~300-500 independent tracked subtrees!
        let d_sc = g_raw_alloc(524288);
        let c_buf = g_raw_alloc(131072);
        let gi_buf = g_raw_alloc(32768);
        let j_buf = g_raw_alloc(262144);
        let wd = g_alloc(112);
        store64(wd + 0, wt);
        store64(wd + 8, load64(entries));
        store64(wd + 16, n);
        store64(wd + 24, d_sc);
        store64(wd + 32, c_buf);
        store64(wd + 40, 131072);
        store64(wd + 48, 0);
        store64(wd + 56, gi_buf);
        store64(wd + 64, 32768);
        store64(wd + 72, 0);
        store64(wd + 80, 2); // stop_depth = 2
        store64(wd + 88, j_buf);
        store64(wd + 96, 262144);
        store64(wd + 104, 0);
        native_call1(gn_k_walk_untracked, wd);

        let jlen = load64(wd + 104);
        let jobs = g_vec_new(512);
        let jpos = 0;
        while jpos < jlen {
            let jp = j_buf + jpos;
            let jl = g_strlen(jp);
            g_vec_push(jobs, jp);
            jpos = jpos + jl + 1;
        }

        // Phase B: 8-thread dynamic work-stealing walk across all tracked subtrees!
        let nw = 8;
        let nj = g_vec_len(jobs);
        if nj < nw { nw = nj; }
        let next_job = g_alloc(8);
        store64(next_job, 0);
        let w_dent = 0;
        let w_cand = 0;
        let w_gi = 0;
        let w_descs = 0;
        let w_ths = 0;
        if nw > 0 {
            w_dent = g_raw_alloc(nw * 491520);
            w_cand = g_raw_alloc(nw * 131072);
            w_gi = g_raw_alloc(nw * 32768);
            w_descs = g_alloc(nw * 104);
            w_ths = g_alloc(nw * 8);
            let t = 0;
            while t < nw {
                let d = w_descs + t * 104;
                store64(d + 0, wt);
                store64(d + 8, load64(entries));
                store64(d + 16, n);
                store64(d + 24, w_dent + t * 491520);
                store64(d + 32, w_cand + t * 131072);
                store64(d + 40, 131072);
                store64(d + 48, 0);
                store64(d + 56, w_gi + t * 32768);
                store64(d + 64, 32768);
                store64(d + 72, 0);
                store64(d + 80, load64(jobs));
                store64(d + 88, nj);
                store64(d + 96, next_job);
                store64(w_ths + t * 8, gn_thread_start(gn_k_walk_worker, d));
                t = t + 1;
            }
            t = 0;
            while t < nw {
                let h = load64(w_ths + t * 8);
                if h { gn_thread_join(h); }
                t = t + 1;
            }
        }

        let total_cand = load64(wd + 48);
        let t = 0;
        while t < nw {
            total_cand = total_cand + load64(w_descs + t * 104 + 48);
            t = t + 1;
        }

        if total_cand > 0 {
            let rules = git_ignore_load(repo);
            // Add .gitignore files from seed walk + all workers
            let gi_len = load64(wd + 72);
            let gpos = 0;
            while gpos < gi_len {
                let dir_rel = gi_buf + gpos;
                let dlen = g_strlen(dir_rel);
                git_ignore_add_file(rules, g_path_join(g_path_join(wt, dir_rel), ".gitignore"), dir_rel);
                gpos = gpos + dlen + 1;
            }
            t = 0;
            while t < nw {
                let d = w_descs + t * 104;
                let wgb = load64(d + 56);
                let wgl = load64(d + 72);
                gpos = 0;
                while gpos < wgl {
                    let dir_rel = wgb + gpos;
                    let dlen = g_strlen(dir_rel);
                    git_ignore_add_file(rules, g_path_join(g_path_join(wt, dir_rel), ".gitignore"), dir_rel);
                    gpos = gpos + dlen + 1;
                }
                t = t + 1;
            }

            // Filter candidates from seed walk + all workers
            let clen = load64(wd + 48);
            let cpos = 0;
            while cpos < clen {
                let ctype = load8(c_buf + cpos);
                let cpath = c_buf + cpos + 1;
                let plen = g_strlen(cpath);
                if ctype == 1 {
                    if !git_ignore_is_ignored(rules, cpath, 0) { g_vec_push(untracked, g_strdup(cpath)); }
                } else if ctype == 2 {
                    if !git_ignore_is_ignored(rules, cpath, 1) { gw_walk_dir_ex(wt, g_strdup(cpath), rules, untracked, entries, 0); }
                }
                cpos = cpos + 1 + plen + 1;
            }
            t = 0;
            while t < nw {
                let d = w_descs + t * 104;
                let wcb = load64(d + 32);
                let wcl = load64(d + 48);
                cpos = 0;
                while cpos < wcl {
                    let ctype = load8(wcb + cpos);
                    let cpath = wcb + cpos + 1;
                    let plen = g_strlen(cpath);
                    if ctype == 1 {
                        if !git_ignore_is_ignored(rules, cpath, 0) { g_vec_push(untracked, g_strdup(cpath)); }
                    } else if ctype == 2 {
                        if !git_ignore_is_ignored(rules, cpath, 1) { gw_walk_dir_ex(wt, g_strdup(cpath), rules, untracked, entries, 0); }
                    }
                    cpos = cpos + 1 + plen + 1;
                }
                t = t + 1;
            }
            g_vec_free(rules);
        }

        if nw > 0 {
            g_raw_free(w_dent, nw * 491520);
            g_raw_free(w_cand, nw * 131072);
            g_raw_free(w_gi, nw * 32768);
        }
        g_vec_free(jobs);
        g_raw_free(d_sc, 524288);
        g_raw_free(c_buf, 131072);
        g_raw_free(gi_buf, 32768);
        g_raw_free(j_buf, 262144);
    } else if n > 0 && gn_init() {
        let d_sc = g_raw_alloc(524288);
        let c_buf = g_raw_alloc(1048576);
        let gi_buf = g_raw_alloc(262144);
        let wd = g_alloc(112);
        store64(wd + 0, wt);
        store64(wd + 8, load64(entries));
        store64(wd + 16, n);
        store64(wd + 24, d_sc);
        store64(wd + 32, c_buf);
        store64(wd + 40, 1048576);
        store64(wd + 48, 0);
        store64(wd + 56, gi_buf);
        store64(wd + 64, 262144);
        store64(wd + 72, 0);
        store64(wd + 80, 0); // stop_depth = 0 (full walk)
        store64(wd + 88, 0);
        store64(wd + 96, 0);
        store64(wd + 104, 0);
        native_call1(gn_k_walk_untracked, wd);

        let clen = load64(wd + 48);
        if clen > 0 {
            let rules = git_ignore_load(repo);
            let gi_len = load64(wd + 72);
            let gpos = 0;
            while gpos < gi_len {
                let dir_rel = gi_buf + gpos;
                let dlen = g_strlen(dir_rel);
                git_ignore_add_file(rules, g_path_join(g_path_join(wt, dir_rel), ".gitignore"), dir_rel);
                gpos = gpos + dlen + 1;
            }

            let cpos = 0;
            while cpos < clen {
                let ctype = load8(c_buf + cpos);
                let cpath = c_buf + cpos + 1;
                let plen = g_strlen(cpath);
                if ctype == 1 {
                    if !git_ignore_is_ignored(rules, cpath, 0) {
                        g_vec_push(untracked, g_strdup(cpath));
                    }
                } else if ctype == 2 {
                    if !git_ignore_is_ignored(rules, cpath, 1) {
                        gw_walk_dir_ex(wt, g_strdup(cpath), rules, untracked, entries, 0);
                    }
                }
                cpos = cpos + 1 + plen + 1;
            }
            g_vec_free(rules);
        }

        g_raw_free(d_sc, 524288);
        g_raw_free(c_buf, 1048576);
        g_raw_free(gi_buf, 262144);
    } else {
        let rules = git_ignore_load(repo);
        gw_walk_dir_ex(wt, "", rules, untracked, entries, 0);
        g_vec_free(rules);
    }
    i = 0;
    while i < g_vec_len(untracked) {
        let rec = g_alloc(24);
        store64(rec, g_vec_get(untracked, i));
        store64(rec + 8, 63);
        store64(rec + 16, 63);
        g_vec_push(items, rec);
        i = i + 1;
    }

    g_vec_free(untracked);
    if head_flat { g_vec_free(head_flat); }
    g_vec_free(entries);

    let m = g_vec_len(items);
    if m > 1 {
        let tmp = g_raw_alloc(m * 8);
        if tmp {
            gw_sort_status_range(load64(items), 0, m, tmp);
            g_raw_free(tmp, m * 8);
        }
    }
    return items;
}

// ---- Materialize / Checkout / Restore / Reset ----

fn git_wt_materialize_entry(repo, rel_path, mode, oid20, out_st) {
    let wt = git_repo_work_tree(repo);
    let abs = g_path_join(wt, rel_path);

    // Gitlink (submodule): empty directory on disk, not a blob object!
    if (mode & 61440) == 57344 {
        if g_mkdir_p(abs, 493) < 0 { return g_set_err("cannot create submodule directory"); }
        if out_st { g_lstat(abs, out_st); }
        return 0;
    }

    g_mkdir_p(g_path_dirname(abs), 493);

    if (mode & 61440) == 40960 {
        let buf = g_buf_new(4096);
        let t_p = g_alloc(8);
        if git_odb_read(repo, oid20, t_p, buf) < 0 || load64(t_p) != 3 {
            g_buf_free(buf);
            return g_set_err("cannot read blob during checkout");
        }
        if g_exists(abs) { g_unlink(abs); }
        let target = g_buf_to_str(buf);
        let rc = g_symlink(target, abs);
        g_buf_free(buf);
        if rc < 0 { return g_set_err("cannot write symlink"); }
        if out_st { g_lstat(abs, out_st); }
        return 0;
    }

    // Stream regular/executable files straight from ODB -> fd (constant ~2-16 MiB RAM for multi-GiB blobs!)
    let t_p = g_alloc(8);
    let sz_p = g_alloc(8);
    if git_odb_object_info(repo, oid20, t_p, sz_p) < 0 || load64(t_p) != 3 {
        return g_set_err("cannot read blob during checkout");
    }
    let osz = load64(sz_p);
    if g_exists(abs) { g_unlink(abs); }
    let perm = 420;
    if (mode & 73) != 0 { perm = 493; }
    let fd = syscall(2, abs, 577, perm, 0, 0, 0);
    if fd < 0 { return g_set_err("cannot create working tree file"); }
    let rc = git_odb_stream_to_fd(repo, oid20, fd, 0, t_p, 0, 0);
    if rc == 0 {
        syscall(91, fd, perm, 0, 0, 0, 0); // fchmod (umask-safe)
        if out_st { syscall(5, fd, out_st, 0, 0, 0, 0); } // fstat
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    if rc < 0 {
        g_unlink(abs);
        return g_set_err("cannot write working tree file");
    }
    return 0;
}

// Fast relative mkdir: tries single mkdir(wt/rel) first (1 syscall in 99% of sorted paths!),
// only creates intermediate components inside wt/ on ENOENT (never touches parent prefixes above wt!).
fn gw_mkdir_rel(wt, wt_len, rel_dir, rel_len, path_buf) {
    g_memcpy(path_buf, wt, wt_len);
    store8(path_buf + wt_len, 47);
    g_memcpy(path_buf + wt_len + 1, rel_dir, rel_len);
    let total = wt_len + 1 + rel_len;
    store8(path_buf + total, 0);
    let r = syscall(83, path_buf, 493, 0, 0, 0, 0);
    if r == 0 || r == -17 { return 0; }
    let i = wt_len + 1;
    while i < total {
        if load8(path_buf + i) == 47 {
            store8(path_buf + i, 0);
            syscall(83, path_buf, 493, 0, 0, 0, 0);
            store8(path_buf + i, 47);
        }
        i = i + 1;
    }
    return syscall(83, path_buf, 493, 0, 0, 0, 0);
}

fn gw_checkout_tree_parallel(repo, wt, target_flat, new_entries, best_pd) {
    let n = g_vec_len(target_flat);
    let wt_len = g_strlen(wt);
    // 1. Pre-create all unique parent directories in one sorted pass (1 syscall/dir!)
    let dir_buf = g_alloc(4096);
    let last_dir = "";
    let last_dlen = 0;
    let i = 0;
    while i < n {
        let path = load64(g_vec_get(target_flat, i) + 8);
        let plen = g_strlen(path);
        let slash = plen - 1;
        while slash >= 0 && load8(path + slash) != 47 { slash = slash - 1; }
        if slash > 0 {
            if slash != last_dlen || g_memcmp(path, last_dir, slash) != 0 {
                gw_mkdir_rel(wt, wt_len, path, slash, dir_buf);
                last_dir = path;
                last_dlen = slash;
            }
        }
        i = i + 1;
    }

    // 2. Pre-allocate all n index entries in one contiguous slab
    let slab = g_alloc(n * 128);
    i = 0;
    while i < n {
        let tf = g_vec_get(target_flat, i);
        let mode = load64(tf);
        let path = load64(tf + 8);
        let oid = load64(tf + 16);
        let e = slab + i * 128;
        g_memset(e, 0, 128);
        store64(e + 48, mode);
        g_oid_copy(e + 104, oid);
        store64(e + 80, e + 104);
        let nlen = g_strlen(path);
        let fl = nlen;
        if fl > 4095 { fl = 4095; }
        store64(e + 88, fl);
        store64(e + 96, path);
        g_vec_push(new_entries, e);
        i = i + 1;
    }

    // 3. Fan out direct-from-pack inflate + OFS_DELTA + write + fstat across 12 kernel threads
    // in waves of 4,096 files, releasing mmap'd packfile PTEs via madvise(MADV_DONTNEED) after
    // each wave so peak RSS stays <100 MiB even on 288+ MiB packfiles (without evicting page cache)!
    gz_init_tables();
    let tabs = g_alloc(64);
    store64(tabs + 0, gz_len_base);
    store64(tabs + 8, gz_len_extra);
    store64(tabs + 16, gz_dist_base);
    store64(tabs + 24, gz_dist_extra);
    store64(tabs + 32, gz_clen_order);
    store64(tabs + 40, gn_k_adler32);
    store64(tabs + 48, 1);

    let nthreads = 12;
    if n < 1024 { nthreads = 8; }
    if n < 256 { nthreads = 4; }
    let sc_per = 1335296;
    let scratch_all = g_raw_alloc(nthreads * sc_per);
    let ths = g_alloc(nthreads * 8);
    let descs = g_alloc(nthreads * 144);
    let idx_data = load64(best_pd);
    let idx_n = load64(best_pd + 40);
    let pack_data = load64(best_pd + 16);
    let pack_sz = load64(best_pd + 24);
    let pack_aligned = (pack_sz / 4096) * 4096;

    // Release pack pages touched during tree flattening before starting waves
    if pack_aligned >= 4096 { syscall(28, pack_data, pack_aligned, 4, 0, 0, 0); }

    let wave_sz = 4096;
    let w_lo = 0;
    while w_lo < n {
        let w_hi = w_lo + wave_sz;
        if w_hi > n { w_hi = n; }
        let wn = w_hi - w_lo;
        let chunk = (wn + nthreads - 1) / nthreads;
        let t = 0;
        while t < nthreads {
            let lo = w_lo + t * chunk;
            let hi = lo + chunk;
            if hi > w_hi { hi = w_hi; }
            if lo < hi {
                let d = descs + t * 144;
                store64(d + 0, load64(new_entries));
                store64(d + 8, lo);
                store64(d + 16, hi);
                store64(d + 24, wt);
                store64(d + 32, wt_len);
                store64(d + 40, idx_data);
                store64(d + 48, idx_n);
                store64(d + 56, pack_data);
                store64(d + 64, pack_sz);
                store64(d + 72, scratch_all + t * sc_per);
                store64(d + 80, gn_k_inflate_full);
                store64(d + 88, gz_fixed_lit + 2688);
                store64(d + 96, gz_fixed_lit);
                store64(d + 104, gz_fixed_lit + 128);
                store64(d + 112, gz_fixed_dist + 2688);
                store64(d + 120, gz_fixed_dist);
                store64(d + 128, gz_fixed_dist + 128);
                store64(d + 136, tabs);
                store64(ths + t * 8, gn_thread_start(gn_k_checkout_worker, d));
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
        if pack_aligned >= 4096 { syscall(28, pack_data, pack_aligned, 4, 0, 0, 0); }
        w_lo = w_hi;
    }
    g_raw_free(scratch_all, nthreads * sc_per);

    // 4. Main-thread fallback for symlinks, gitlinks, blobs >512KiB, REF_DELTA, or secondary packs
    let st = g_alloc(144);
    i = 0;
    while i < n {
        let e = g_vec_get(new_entries, i);
        if load64(e + 48) == 0 {
            let tf = g_vec_get(target_flat, i);
            let mode = load64(tf);
            let path = load64(tf + 8);
            let oid = load64(tf + 16);
            if git_wt_materialize_entry(repo, path, mode, oid, st) < 0 { return -1; }
            store64(e + 48, mode);
            git_idx_entry_set_stat(e, st);
        }
        i = i + 1;
    }
    if pack_aligned >= 4096 { syscall(28, pack_data, pack_aligned, 4, 0, 0, 0); }
    return 0;
}

fn git_wt_checkout_tree(repo, target_tree_oid20, force) {
    let old_entries = git_index_read(repo);
    if !old_entries { return -1; }
    let target_flat = g_vec_new(256);
    let ct_buf = g_buf_new(4096);
    if git_index_flatten_tree_with_ct(repo, target_tree_oid20, target_flat, ct_buf) < 0 {
        g_vec_free(old_entries); g_vec_free(target_flat); g_buf_free(ct_buf);
        return -1;
    }
    let tn = g_vec_len(target_flat);
    if tn > 1 {
        let tmp = g_raw_alloc(tn * 8);
        if tmp {
            gw_sort_flat_range(load64(target_flat), 0, tn, tmp);
            g_raw_free(tmp, tn * 8);
        }
    }

    // Batched promisor prefetch: fetch all missing blobs for this checkout in ONE round-trip!
    if git_promisor_remote(repo) && tn > 0 {
        let miss = g_vec_new(64);
        let mi = 0;
        while mi < tn {
            let tf = g_vec_get(target_flat, mi);
            if (load64(tf) & 61440) != 57344 {
                let oid = load64(tf + 16);
                if !git_odb_exists(repo, oid) { g_vec_push(miss, oid); }
            }
            mi = mi + 1;
        }
        if g_vec_len(miss) > 0 {
            if git_promisor_fetch_oids(repo, miss) < 0 {
                g_vec_free(miss); g_vec_free(old_entries); g_vec_free(target_flat); g_buf_free(ct_buf);
                return -1;
            }
        }
        g_vec_free(miss);
    }

    let wt = git_repo_work_tree(repo);

    // Fast 12-thread parallel checkout path for fresh/empty worktree (e.g. git clone)!
    if g_vec_len(old_entries) == 0 && tn >= 64 && gn_init() {
        let packs = git_repo_load_packs(repo);
        let best_pd = 0;
        let best_n = 0;
        let pi = 0;
        while pi < g_vec_len(packs) {
            let pd = g_vec_get(packs, pi);
            if load64(pd + 32) == 2 && load64(pd + 40) > best_n {
                best_pd = pd;
                best_n = load64(pd + 40);
            }
            pi = pi + 1;
        }
        if best_pd {
            let new_entries = g_vec_new(tn + 8);
            let rc = gw_checkout_tree_parallel(repo, wt, target_flat, new_entries, best_pd);
            g_vec_free(old_entries); g_vec_free(target_flat);
            if rc == 0 {
                rc = git_index_write_ex(repo, new_entries, ct_buf);
            }
            g_vec_free(new_entries); g_buf_free(ct_buf);
            return rc;
        }
    }

    if !force {
        let i = 0;
        while i < g_vec_len(old_entries) {
            let e = g_vec_get(old_entries, i);
            let path = git_idx_entry_path(e);
            let tf = gw_find_flat(target_flat, path);
            let will_change = 0;
            if !tf { will_change = 1; }
            else if load64(tf) != git_idx_entry_mode(e) || !g_oid_eq(load64(tf + 16), git_idx_entry_oid(e)) {
                will_change = 1;
            }
            if will_change && git_wt_entry_dirty(repo, e) == 1 {
                g_vec_free(old_entries); g_vec_free(target_flat); g_buf_free(ct_buf);
                return g_set_err(g_strjoin2("local changes would be overwritten: ", path));
            }
            i = i + 1;
        }
    }

    let i = 0;
    while i < g_vec_len(old_entries) {
        let path = git_idx_entry_path(g_vec_get(old_entries, i));
        if !gw_find_flat(target_flat, path) {
            g_unlink(g_path_join(wt, path));
            gw_cleanup_empty_dirs(wt, path);
        }
        i = i + 1;
    }

    let new_entries = g_vec_new(tn + 8);
    let st = g_alloc(144);
    i = 0;
    while i < tn {
        let tf = g_vec_get(target_flat, i);
        let mode = load64(tf);
        let path = load64(tf + 8);
        let oid = load64(tf + 16);

        let need_write = 1;
        if !force {
            let oi = git_index_find(old_entries, path, 0);
            if oi >= 0 {
                let oe = g_vec_get(old_entries, oi);
                if git_idx_entry_mode(oe) == mode && g_oid_eq(git_idx_entry_oid(oe), oid) && git_wt_entry_dirty(repo, oe) == 0 {
                    need_write = 0;
                    g_vec_push(new_entries, oe);
                }
            }
        }
        if need_write {
            if git_wt_materialize_entry(repo, path, mode, oid, st) < 0 {
                g_vec_free(old_entries); g_vec_free(target_flat); g_vec_free(new_entries); g_buf_free(ct_buf);
                return -1;
            }
            let ne = git_idx_entry_new(path, mode, oid, 0);
            git_idx_entry_set_stat(ne, st);
            g_vec_push(new_entries, ne);
        }
        i = i + 1;
    }

    let rc = git_index_write_ex(repo, new_entries, ct_buf);
    g_vec_free(old_entries); g_vec_free(target_flat); g_vec_free(new_entries); g_buf_free(ct_buf);
    return rc;
}

fn git_wt_restore_file(repo, user_path, tree_oid20) {
    let rel = git_wt_rel_path(repo, user_path);
    if !rel || g_strlen(rel) == 0 { return g_set_err("invalid path"); }
    if tree_oid20 {
        let oid = g_alloc(24);
        let m_p = g_alloc(8);
        if git_tree_lookup_path(repo, tree_oid20, rel, oid, m_p) < 0 { return -1; }
        let st = g_alloc(144);
        return git_wt_materialize_entry(repo, rel, load64(m_p), oid, st);
    }
    let entries = git_index_read(repo);
    if !entries { return -1; }
    let idx = git_index_find(entries, rel, 0);
    if idx < 0 { g_vec_free(entries); return g_set_err("path not in index"); }
    let e = g_vec_get(entries, idx);
    let st = g_alloc(144);
    let rc = git_wt_materialize_entry(repo, rel, git_idx_entry_mode(e), git_idx_entry_oid(e), st);
    if rc == 0 {
        git_idx_entry_set_stat(e, st);
        git_index_write(repo, entries);
    }
    g_vec_free(entries);
    return rc;
}

// Checkout one or more file/directory paths from tree_oid20 (or index if tree_oid20==0).
// Batches all missing blobs into ONE promisor fetch on partial clones, then materializes & updates index!
fn git_wt_checkout_paths(repo, tree_oid20, paths_vec) {
    let entries = git_index_read(repo);
    if !entries { return -1; }
    let targets = g_vec_new(32); // each rec (24B): [0]=mode, [8]=rel, [16]=oid20

    let i = 0;
    while i < g_vec_len(paths_vec) {
        let up = g_vec_get(paths_vec, i);
        let rel = git_wt_rel_path(repo, up);
        if !rel { g_vec_free(targets); g_vec_free(entries); return g_set_err("invalid path"); }
        if tree_oid20 {
            let oid = g_alloc(24);
            let m_p = g_alloc(8);
            if git_tree_lookup_path(repo, tree_oid20, rel, oid, m_p) < 0 {
                g_vec_free(targets); g_vec_free(entries);
                return -1;
            }
            let mode = load64(m_p);
            if (mode & 61440) == 16384 {
                if git_tree_flatten(repo, oid, rel, targets) < 0 {
                    g_vec_free(targets); g_vec_free(entries);
                    return -1;
                }
            } else {
                let rec = g_alloc(24);
                store64(rec, mode);
                store64(rec + 8, rel);
                store64(rec + 16, oid);
                g_vec_push(targets, rec);
            }
        } else {
            let rlen = g_strlen(rel);
            let found = 0;
            let k = 0;
            while k < g_vec_len(entries) {
                let e = g_vec_get(entries, k);
                let ep = git_idx_entry_path(e);
                if git_idx_entry_stage(e) == 0 && (rlen == 0 || g_streq(ep, rel)
                    || (g_starts_with(ep, rel) && load8(ep + rlen) == 47)) {
                    let rec = g_alloc(24);
                    store64(rec, git_idx_entry_mode(e));
                    store64(rec + 8, ep);
                    store64(rec + 16, git_idx_entry_oid(e));
                    g_vec_push(targets, rec);
                    found = 1;
                }
                k = k + 1;
            }
            if !found {
                g_vec_free(targets); g_vec_free(entries);
                return g_set_err(g_strjoin2("pathspec did not match any files: ", up));
            }
        }
        i = i + 1;
    }

    // Batched promisor fetch for all requested paths in ONE round-trip!
    if git_promisor_remote(repo) && g_vec_len(targets) > 0 {
        let miss = g_vec_new(32);
        let k = 0;
        while k < g_vec_len(targets) {
            let t = g_vec_get(targets, k);
            if (load64(t) & 61440) != 57344 {
                let oid = load64(t + 16);
                if !git_odb_exists(repo, oid) { g_vec_push(miss, oid); }
            }
            k = k + 1;
        }
        if g_vec_len(miss) > 0 {
            if git_promisor_fetch_oids(repo, miss) < 0 {
                g_vec_free(miss); g_vec_free(targets); g_vec_free(entries);
                return -1;
            }
        }
        g_vec_free(miss);
    }

    let st = g_alloc(144);
    let k = 0;
    while k < g_vec_len(targets) {
        let t = g_vec_get(targets, k);
        let mode = load64(t);
        let rel = load64(t + 8);
        let oid = load64(t + 16);
        if git_wt_materialize_entry(repo, rel, mode, oid, st) < 0 {
            g_vec_free(targets); g_vec_free(entries);
            return -1;
        }
        let ne = git_idx_entry_new(rel, mode, oid, 0);
        git_idx_entry_set_stat(ne, st);
        git_index_upsert(entries, ne);
        k = k + 1;
    }
    let rc = git_index_write(repo, entries);
    g_vec_free(targets);
    g_vec_free(entries);
    return rc;
}

fn git_wt_checkout(repo, target, create_branch, start_spec, force) {
    if create_branch {
        let refname = g_strjoin2("refs/heads/", target);
        let dummy = g_alloc(24);
        if git_ref_resolve(repo, refname, dummy) {
            return g_set_err(g_strjoin2("branch already exists: ", target));
        }
        let base_oid = g_alloc(24);
        if start_spec && g_strlen(start_spec) > 0 {
            if git_rev_parse(repo, start_spec, base_oid) < 0 { return -1; }
            if git_peel_to_type(repo, base_oid, 1, base_oid) < 0 { return g_set_err("start point is not a commit"); }
            let cm = git_commit_read(repo, base_oid);
            if !cm { return g_set_err("cannot read commit"); }
            if git_wt_checkout_tree(repo, load64(cm), force) < 0 { return -1; }
            if git_ref_update(repo, refname, base_oid, g_strjoin2("branch: Created from ", start_spec)) < 0 { return -1; }
        } else if git_head_resolve(repo, base_oid) {
            if git_ref_update(repo, refname, base_oid, "branch: Created from HEAD") < 0 { return -1; }
        }
        return git_ref_update_sym(repo, "HEAD", refname);
    }

    let branch_ref = g_strjoin2("refs/heads/", target);
    let target_oid = g_alloc(24);
    let is_branch = git_ref_resolve(repo, branch_ref, target_oid);
    let dwim_track = 0;
    if !is_branch {
        let rem_ref = g_strjoin2("refs/remotes/origin/", target);
        if git_ref_resolve(repo, rem_ref, target_oid) {
            is_branch = 1;
            dwim_track = 1;
        } else if git_rev_parse(repo, target, target_oid) < 0 {
            return -1;
        }
    }
    if git_peel_to_type(repo, target_oid, 1, target_oid) < 0 {
        return g_set_err("target is not a commit");
    }
    let cm = git_commit_read(repo, target_oid);
    if !cm { return g_set_err("cannot read target commit"); }
    if git_wt_checkout_tree(repo, load64(cm), force) < 0 { return -1; }

    if dwim_track {
        if git_ref_update(repo, branch_ref, target_oid, g_strjoin2("checkout: moving from HEAD to ", target)) < 0 { return -1; }
    }
    if is_branch { return git_ref_update_sym(repo, "HEAD", branch_ref); }
    return git_ref_update(repo, "HEAD", target_oid, g_strjoin2("checkout: moving to ", target));
}

fn git_wt_reset(repo, target_spec, mode) {
    let oid = g_alloc(24);
    if !target_spec || g_strlen(target_spec) == 0 { target_spec = "HEAD"; }
    if git_rev_parse(repo, target_spec, oid) < 0 { return -1; }
    if git_peel_to_type(repo, oid, 1, oid) < 0 { return g_set_err("reset target is not a commit"); }
    let cm = git_commit_read(repo, oid);
    if !cm { return g_set_err("cannot read commit"); }

    let sym = git_head_symref(repo);
    let ref_to_move = "HEAD";
    if sym { ref_to_move = sym; }
    if git_ref_update(repo, ref_to_move, oid, g_strjoin2("reset: moving to ", target_spec)) < 0 {
        return -1;
    }

    g_unlink(g_path_join(git_repo_git_dir(repo), "MERGE_HEAD"));
    g_unlink(g_path_join(git_repo_git_dir(repo), "MERGE_MSG"));

    if mode == 0 { return 0; }
    if mode == 2 { return git_wt_checkout_tree(repo, load64(cm), 1); }
    let new_entries = git_index_from_tree(repo, load64(cm));
    if !new_entries { return -1; }
    let rc = git_index_write(repo, new_entries);
    g_vec_free(new_entries);
    return rc;
}
