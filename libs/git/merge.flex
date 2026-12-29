// Commit graph walking (log / rev-list), object reachability collection,
// merge-base (LCA), 3-way line & tree merge, and commit creation.

import "diff.flex";

// ---- OID Hash Set (for commit graph & object reachability) ----
// Set struct (24 bytes): [0]=buckets (mmap array of 20-byte OID ptrs), [8]=count, [16]=cap (power of 2)

fn g_oidset_new(init_cap) {
    let cap = 64;
    while cap < init_cap * 2 { cap = cap * 2; }
    let s = g_alloc(24);
    let b = g_raw_alloc(cap * 8);
    store64(s, b);
    store64(s + 8, 0);
    store64(s + 16, cap);
    return s;
}

fn g_oidset_free(s) {
    if !s { return 0; }
    let b = load64(s);
    let cap = load64(s + 16);
    if b && cap > 0 { g_raw_free(b, cap * 8); }
    store64(s, 0);
    return 0;
}

fn g_oidset_grow(s) {
    let old_b = load64(s);
    let old_cap = load64(s + 16);
    let ncap = old_cap * 2;
    let nb = g_raw_alloc(ncap * 8);
    let mask = ncap - 1;
    let i = 0;
    while i < old_cap {
        let p = load64(old_b + i * 8);
        if p {
            let h = g_be32(p) & mask;
            while load64(nb + h * 8) { h = (h + 1) & mask; }
            store64(nb + h * 8, p);
        }
        i = i + 1;
    }
    g_raw_free(old_b, old_cap * 8);
    store64(s, nb);
    store64(s + 16, ncap);
    return 0;
}

fn g_oidset_has(s, oid20) {
    let b = load64(s);
    let mask = load64(s + 16) - 1;
    let h = g_be32(oid20) & mask;
    while load64(b + h * 8) {
        if g_oid_eq(load64(b + h * 8), oid20) { return 1; }
        h = (h + 1) & mask;
    }
    return 0;
}

// Returns 1 if newly inserted, 0 if already present.
fn g_oidset_add(s, oid20) {
    if (load64(s + 8) + 1) * 2 >= load64(s + 16) {
        g_oidset_grow(s);
    }
    let b = load64(s);
    let mask = load64(s + 16) - 1;
    let h = g_be32(oid20) & mask;
    while load64(b + h * 8) {
        if g_oid_eq(load64(b + h * 8), oid20) { return 0; }
        h = (h + 1) & mask;
    }
    let copy = g_alloc(24);
    g_oid_copy(copy, oid20);
    store64(b + h * 8, copy);
    store64(s + 8, load64(s + 8) + 1);
    return 1;
}

// ---- Commit Graph Walker (ordered by committer timestamp descending, shallow-aware) ----
// Queue node (24 bytes): [0]=oid20, [8]=commit_obj, [16]=ts

fn gm_load_shallow_set(repo) {
    let sh = gr_read_shallow_oids(repo);
    if g_vec_len(sh) == 0 { g_vec_free(sh); return 0; }
    let s = g_oidset_new(g_vec_len(sh) + 4);
    let tmp = g_alloc(24);
    let i = 0;
    while i < g_vec_len(sh) {
        if g_hex_to_oid(g_vec_get(sh, i), tmp) { g_oidset_add(s, tmp); }
        i = i + 1;
    }
    g_vec_free(sh);
    return s;
}

fn gm_mark_reachable_commits(repo, start_oids, set) {
    let shallow_set = gm_load_shallow_set(repo);
    let q = g_vec_new(64);
    let i = 0;
    while i < g_vec_len(start_oids) {
        let o = g_vec_get(start_oids, i);
        if g_oidset_add(set, o) { g_vec_push(q, o); }
        i = i + 1;
    }
    let head = 0;
    while head < g_vec_len(q) {
        let cur = g_vec_get(q, head);
        head = head + 1;
        if !(shallow_set && g_oidset_has(shallow_set, cur)) {
            let cm = git_commit_read(repo, cur);
            if cm {
                let parents = load64(cm + 8);
                let k = 0;
                while k < g_vec_len(parents) {
                    let p = g_vec_get(parents, k);
                    if g_oidset_add(set, p) { g_vec_push(q, p); }
                    k = k + 1;
                }
            }
        }
    }
    g_vec_free(q);
    if shallow_set { g_oidset_free(shallow_set); }
    return 0;
}

// Walk commits starting from start_oids, excluding commits reachable from stop_oids.
// Respects .git/shallow boundary commits (never traverses past shallow commits).
// Returns g_vec of 20-byte commit OIDs in reverse chronological order (up to max_count, 0=unlimited).
fn git_rev_walk(repo, start_oids, stop_oids, max_count) {
    let shallow_set = gm_load_shallow_set(repo);
    let excluded = g_oidset_new(64);
    if stop_oids && g_vec_len(stop_oids) > 0 {
        gm_mark_reachable_commits(repo, stop_oids, excluded);
    }

    let seen = g_oidset_new(64);
    let pq = g_vec_new(64); // array of queue nodes
    let i = 0;
    while i < g_vec_len(start_oids) {
        let o = g_vec_get(start_oids, i);
        let peeled = g_alloc(24);
        if git_peel_to_type(repo, o, 1, peeled) == 0 {
            if !g_oidset_has(excluded, peeled) && g_oidset_add(seen, peeled) {
                let cm = git_commit_read(repo, peeled);
                if cm {
                    let node = g_alloc(24);
                    store64(node, peeled);
                    store64(node + 8, cm);
                    store64(node + 16, load64(cm + 48));
                    g_vec_push(pq, node);
                }
            }
        }
        i = i + 1;
    }

    let result = g_vec_new(64);
    while g_vec_len(pq) > 0 && (max_count <= 0 || g_vec_len(result) < max_count) {
        // Pick highest committer timestamp from pq
        let best_i = 0;
        let best_ts = load64(g_vec_get(pq, 0) + 16);
        let k = 1;
        while k < g_vec_len(pq) {
            let ts = load64(g_vec_get(pq, k) + 16);
            if ts > best_ts { best_ts = ts; best_i = k; }
            k = k + 1;
        }
        let node = g_vec_get(pq, best_i);
        let last = g_vec_pop(pq);
        if best_i < g_vec_len(pq) { g_vec_set(pq, best_i, last); }

        let cur_oid = load64(node);
        g_vec_push(result, cur_oid);
        if !(shallow_set && g_oidset_has(shallow_set, cur_oid)) {
            let cm = load64(node + 8);
            let parents = load64(cm + 8);
            k = 0;
            while k < g_vec_len(parents) {
                let p = g_vec_get(parents, k);
                if !g_oidset_has(excluded, p) && g_oidset_add(seen, p) {
                    let pcm = git_commit_read(repo, p);
                    if pcm {
                        let pnode = g_alloc(24);
                        store64(pnode, p);
                        store64(pnode + 8, pcm);
                        store64(pnode + 16, load64(pcm + 48));
                        g_vec_push(pq, pnode);
                    }
                }
                k = k + 1;
            }
        }
    }

    g_vec_free(pq);
    g_oidset_free(seen);
    g_oidset_free(excluded);
    if shallow_set { g_oidset_free(shallow_set); }
    return result;
}

// Parse partial-clone filter spec:
// Returns -2 (no filter), -1 (blob:none), or >= 0 (byte limit for blob:limit=<N>[k|m|g]).
fn gm_parse_blob_filter(filter_spec) {
    if !filter_spec || g_strlen(filter_spec) == 0 { return -2; }
    if g_streq(filter_spec, "blob:none") { return -1; }
    if g_starts_with(filter_spec, "blob:limit=") {
        let s = filter_spec + 11;
        let slen = g_strlen(s);
        if slen <= 0 { return -2; }
        let mult = 1;
        let last = load8(s + slen - 1);
        if last == 107 || last == 75 { mult = 1024; slen = slen - 1; }
        else if last == 109 || last == 77 { mult = 1048576; slen = slen - 1; }
        else if last == 103 || last == 71 { mult = 1073741824; slen = slen - 1; }
        let val = g_str_to_i64(g_strndup(s, slen));
        return val * mult;
    }
    return -2;
}

// Collect all objects (commits, trees, blobs, tags) reachable from want_oids
// that are NOT reachable from have_oids. Supports blob_limit (-2=all, -1=blob:none, >=0=limit).
fn gm_collect_tree_objs_ex(repo, tree_oid20, exclude_set, out_set, out_vec, blob_limit) {
    if g_oidset_has(exclude_set, tree_oid20) { return 0; }
    if !g_oidset_add(out_set, tree_oid20) { return 0; }
    if out_vec { g_vec_push(out_vec, tree_oid20); }

    let buf = g_buf_new(4096);
    let t_p = g_alloc(8);
    let sz_p = g_alloc(8);
    if git_odb_read(repo, tree_oid20, t_p, buf) < 0 || load64(t_p) != 2 {
        g_buf_free(buf);
        return 0;
    }
    let ents = git_tree_parse(g_buf_data(buf), g_buf_len(buf));
    g_buf_free(buf);
    let i = 0;
    while i < g_vec_len(ents) {
        let e = g_vec_get(ents, i);
        let mode = load64(e);
        let oid = load64(e + 16);
        if (mode & 61440) == 16384 {
            gm_collect_tree_objs_ex(repo, oid, exclude_set, out_set, out_vec, blob_limit);
        } else if (mode & 61440) != 57344 { // skip gitlinks
            if blob_limit != -1 && !g_oidset_has(exclude_set, oid) {
                let keep = 1;
                if blob_limit >= 0 {
                    if git_odb_object_info(repo, oid, 0, sz_p) == 0 && load64(sz_p) >= blob_limit {
                        keep = 0;
                    }
                }
                if keep && g_oidset_add(out_set, oid) {
                    if out_vec { g_vec_push(out_vec, oid); }
                }
            }
        }
        i = i + 1;
    }
    g_vec_free(ents);
    return 0;
}

fn gm_collect_tree_objs(repo, tree_oid20, exclude_set, out_set, out_vec) {
    return gm_collect_tree_objs_ex(repo, tree_oid20, exclude_set, out_set, out_vec, -2);
}

// Shallow + partial-filter aware object collector (for local file:// clone/fetch with --depth/--deepen/--unshallow/--filter!)
fn git_collect_objects_ex(repo, want_oids, have_oids, depth, deepen, unshallow, client_shallow_hex, filter_spec, out_add_shallow, out_unshallow) {
    let blob_limit = gm_parse_blob_filter(filter_spec);
    let exclude = g_oidset_new(128);
    if have_oids && g_vec_len(have_oids) > 0 && depth <= 0 && deepen <= 0 && !unshallow {
        let have_commits = git_rev_walk(repo, have_oids, 0, 0);
        let i = 0;
        while i < g_vec_len(have_commits) {
            let co = g_vec_get(have_commits, i);
            g_oidset_add(exclude, co);
            let cm = git_commit_read(repo, co);
            if cm {
                gm_collect_tree_objs_ex(repo, load64(cm), g_oidset_new(4), exclude, 0, -2);
            }
            i = i + 1;
        }
        g_vec_free(have_commits);
    }

    let out_set = g_oidset_new(128);
    let out_vec = g_vec_new(128);

    // Include annotated tags if any want_oid is a tag
    let i = 0;
    let buf = g_buf_new(1024);
    let t_p = g_alloc(8);
    while i < g_vec_len(want_oids) {
        let w = g_vec_get(want_oids, i);
        if git_odb_read(repo, w, t_p, buf) == 0 && load64(t_p) == 4 {
            if !g_oidset_has(exclude, w) && g_oidset_add(out_set, w) {
                g_vec_push(out_vec, w);
            }
        }
        i = i + 1;
    }
    g_buf_free(buf);

    let commits = 0;
    if depth > 0 {
        // BFS from want_oids up to `depth` commits; record new shallow boundaries
        commits = g_vec_new(64);
        let q_oid = g_vec_new(64);
        let q_dep = g_vec_new(64);
        let seen_c = g_oidset_new(64);
        i = 0;
        while i < g_vec_len(want_oids) {
            let peeled = g_alloc(24);
            if git_peel_to_type(repo, g_vec_get(want_oids, i), 1, peeled) == 0 {
                if g_oidset_add(seen_c, peeled) {
                    g_vec_push(q_oid, peeled);
                    g_vec_push(q_dep, 1);
                }
            }
            i = i + 1;
        }
        let qh = 0;
        while qh < g_vec_len(q_oid) {
            let co = g_vec_get(q_oid, qh);
            let cd = g_vec_get(q_dep, qh);
            qh = qh + 1;
            g_vec_push(commits, co);
            let cm = git_commit_read(repo, co);
            if cm {
                let parents = load64(cm + 8);
                if cd >= depth {
                    if g_vec_len(parents) > 0 && out_add_shallow {
                        g_vec_push(out_add_shallow, g_oid_hex_alloc(co));
                    }
                } else {
                    let k = 0;
                    while k < g_vec_len(parents) {
                        let p = g_vec_get(parents, k);
                        if g_oidset_add(seen_c, p) {
                            g_vec_push(q_oid, p);
                            g_vec_push(q_dep, cd + 1);
                        }
                        k = k + 1;
                    }
                }
            }
        }
        if client_shallow_hex && out_unshallow {
            i = 0;
            while i < g_vec_len(client_shallow_hex) {
                let ch = g_vec_get(client_shallow_hex, i);
                if !(out_add_shallow && gr_vec_has_str(out_add_shallow, ch)) {
                    g_vec_push(out_unshallow, ch);
                }
                i = i + 1;
            }
        }
        g_vec_free(q_oid); g_vec_free(q_dep); g_oidset_free(seen_c);
    } else if deepen > 0 && client_shallow_hex && g_vec_len(client_shallow_hex) > 0 {
        // Relative deepening from existing client shallow commits by `deepen` hops
        commits = g_vec_new(64);
        let q_oid = g_vec_new(64);
        let q_dep = g_vec_new(64);
        let seen_c = g_oidset_new(64);
        i = 0;
        while i < g_vec_len(client_shallow_hex) {
            let ch = g_vec_get(client_shallow_hex, i);
            let soid = g_alloc(24);
            if g_hex_to_oid(ch, soid) {
                let cm = git_commit_read(repo, soid);
                if cm {
                    let parents = load64(cm + 8);
                    if g_vec_len(parents) > 0 {
                        if out_unshallow { g_vec_push(out_unshallow, ch); }
                        let k = 0;
                        while k < g_vec_len(parents) {
                            let p = g_vec_get(parents, k);
                            if g_oidset_add(seen_c, p) {
                                g_vec_push(q_oid, p);
                                g_vec_push(q_dep, 1);
                            }
                            k = k + 1;
                        }
                    }
                }
            }
            i = i + 1;
        }
        let qh = 0;
        while qh < g_vec_len(q_oid) {
            let co = g_vec_get(q_oid, qh);
            let cd = g_vec_get(q_dep, qh);
            qh = qh + 1;
            g_vec_push(commits, co);
            let cm = git_commit_read(repo, co);
            if cm {
                let parents = load64(cm + 8);
                if cd >= deepen {
                    if g_vec_len(parents) > 0 && out_add_shallow {
                        g_vec_push(out_add_shallow, g_oid_hex_alloc(co));
                    }
                } else {
                    let k = 0;
                    while k < g_vec_len(parents) {
                        let p = g_vec_get(parents, k);
                        if g_oidset_add(seen_c, p) {
                            g_vec_push(q_oid, p);
                            g_vec_push(q_dep, cd + 1);
                        }
                        k = k + 1;
                    }
                }
            }
        }
        g_vec_free(q_oid); g_vec_free(q_dep); g_oidset_free(seen_c);
    } else {
        let stop_v = have_oids;
        if unshallow {
            stop_v = 0;
            if client_shallow_hex && out_unshallow {
                i = 0;
                while i < g_vec_len(client_shallow_hex) {
                    g_vec_push(out_unshallow, g_vec_get(client_shallow_hex, i));
                    i = i + 1;
                }
            }
        }
        commits = git_rev_walk(repo, want_oids, stop_v, 0);
    }

    i = 0;
    while i < g_vec_len(commits) {
        let co = g_vec_get(commits, i);
        if !g_oidset_has(exclude, co) && g_oidset_add(out_set, co) {
            g_vec_push(out_vec, co);
        }
        let cm = git_commit_read(repo, co);
        if cm {
            gm_collect_tree_objs_ex(repo, load64(cm), exclude, out_set, out_vec, blob_limit);
        }
        i = i + 1;
    }

    g_vec_free(commits);
    g_oidset_free(exclude);
    g_oidset_free(out_set);
    return out_vec;
}

fn git_collect_objects(repo, want_oids, have_oids) {
    return git_collect_objects_ex(repo, want_oids, have_oids, 0, 0, 0, 0, 0, 0, 0);
}

// ---- Ancestry & Merge-Base (LCA) ----

fn git_is_ancestor(repo, anc20, desc20) {
    if g_oid_eq(anc20, desc20) { return 1; }
    let s = g_oidset_new(64);
    let starts = g_vec_new(2);
    g_vec_push(starts, desc20);
    gm_mark_reachable_commits(repo, starts, s);
    let ok = g_oidset_has(s, anc20);
    g_vec_free(starts);
    g_oidset_free(s);
    return ok;
}

// Finds best common ancestor of commits A and B. Returns 1 if found (written to out20), 0 if unrelated.
fn git_merge_base(repo, oid_a, oid_b, out20) {
    let set_a = g_oidset_new(64);
    let va = g_vec_new(2);
    g_vec_push(va, oid_a);
    gm_mark_reachable_commits(repo, va, set_a);
    g_vec_free(va);

    let vb = g_vec_new(2);
    g_vec_push(vb, oid_b);
    let walk_b = git_rev_walk(repo, vb, 0, 0);
    g_vec_free(vb);

    // Since walk_b is in reverse chronological order, the first commit in set_a
    // is the most recent common ancestor (and not dominated by any newer ancestor).
    let found = 0;
    let i = 0;
    while i < g_vec_len(walk_b) && !found {
        let cur = g_vec_get(walk_b, i);
        if g_oidset_has(set_a, cur) {
            g_oid_copy(out20, cur);
            found = 1;
        }
        i = i + 1;
    }

    g_vec_free(walk_b);
    g_oidset_free(set_a);
    return found;
}

// ---- 3-Way Line Merge ----
// Hunk record (32 bytes): [0]=b0, [8]=b1, [16]=s0, [24]=s1

fn gm_diff_to_hunks(ops) {
    let hunks = g_vec_new(32);
    let bi = 0;
    let si = 0;
    let i = 0;
    let n = g_vec_len(ops);
    while i < n {
        let op = load64(g_vec_get(ops, i));
        if op == 0 {
            bi = bi + 1;
            si = si + 1;
            i = i + 1;
        } else {
            let b0 = bi;
            let s0 = si;
            while i < n && load64(g_vec_get(ops, i)) != 0 {
                let c = load64(g_vec_get(ops, i));
                if c == 1 { bi = bi + 1; }
                else if c == 2 { si = si + 1; }
                i = i + 1;
            }
            let h = g_alloc(32);
            store64(h, b0);
            store64(h + 8, bi);
            store64(h + 16, s0);
            store64(h + 24, si);
            g_vec_push(hunks, h);
        }
    }
    return hunks;
}

fn gm_append_lines(out, lines, lo, hi) {
    let i = lo;
    while i < hi {
        let rec = g_vec_get(lines, i);
        g_buf_append(out, load64(rec), load64(rec + 8));
        i = i + 1;
    }
    return 0;
}

fn gm_apply_hunk_range(base_lines, side_lines, hunks, h_lo, h_hi, span_b0, span_b1, out_buf) {
    g_buf_clear(out_buf);
    let cur = span_b0;
    let k = h_lo;
    while k < h_hi {
        let h = g_vec_get(hunks, k);
        let b0 = load64(h);
        let b1 = load64(h + 8);
        if b0 > cur { gm_append_lines(out_buf, base_lines, cur, b0); }
        gm_append_lines(out_buf, side_lines, load64(h + 16), load64(h + 24));
        cur = b1;
        k = k + 1;
    }
    if span_b1 > cur { gm_append_lines(out_buf, base_lines, cur, span_b1); }
    return 0;
}

fn gm_hunks_overlap(ha, hb) {
    let a0 = load64(ha); let a1 = load64(ha + 8);
    let b0 = load64(hb); let b1 = load64(hb + 8);
    if a0 < b1 && b0 < a1 { return 1; }
    if a0 == a1 && b0 == b1 && a0 == b0 { return 1; }
    if a0 == a1 && a0 >= b0 && a0 <= b1 { return 1; }
    if b0 == b1 && b0 >= a0 && b0 <= a1 { return 1; }
    return 0;
}

fn git_merge_3way_content(base, base_len, ours, ours_len, theirs, theirs_len, label_ours, label_theirs, out_buf, out_conflicts_p) {
    g_buf_clear(out_buf);
    store64(out_conflicts_p, 0);

    // Fast paths
    if ours_len == theirs_len && g_memcmp(ours, theirs, ours_len) == 0 {
        g_buf_append(out_buf, ours, ours_len);
        return 0;
    }
    if base_len == ours_len && g_memcmp(base, ours, base_len) == 0 {
        g_buf_append(out_buf, theirs, theirs_len);
        return 0;
    }
    if base_len == theirs_len && g_memcmp(base, theirs, base_len) == 0 {
        g_buf_append(out_buf, ours, ours_len);
        return 0;
    }

    let lb = git_split_lines(base, base_len);
    let lo = git_split_lines(ours, ours_len);
    let lt = git_split_lines(theirs, theirs_len);

    let ops_o = git_myers_diff(lb, lo);
    let ops_t = git_myers_diff(lb, lt);
    let ho_vec = gm_diff_to_hunks(ops_o);
    let ht_vec = gm_diff_to_hunks(ops_t);

    let nb = g_vec_len(lb);
    let nho = g_vec_len(ho_vec);
    let nht = g_vec_len(ht_vec);
    let io = 0;
    let it = 0;
    let cur_b = 0;
    let conflicts = 0;

    let tmp_o = g_buf_new(1024);
    let tmp_t = g_buf_new(1024);

    while io < nho || it < nht {
        let has_o = io < nho;
        let has_t = it < nht;
        let overlap = 0;
        if has_o && has_t {
            overlap = gm_hunks_overlap(g_vec_get(ho_vec, io), g_vec_get(ht_vec, it));
        }

        if !overlap {
            let pick_o = 0;
            if has_o && !has_t { pick_o = 1; }
            else if has_o && has_t {
                let ho = g_vec_get(ho_vec, io);
                let ht = g_vec_get(ht_vec, it);
                if load64(ho) < load64(ht) || (load64(ho) == load64(ht) && load64(ho + 8) <= load64(ht + 8)) {
                    pick_o = 1;
                }
            }
            if pick_o {
                let h = g_vec_get(ho_vec, io);
                if load64(h) > cur_b { gm_append_lines(out_buf, lb, cur_b, load64(h)); }
                gm_append_lines(out_buf, lo, load64(h + 16), load64(h + 24));
                cur_b = load64(h + 8);
                io = io + 1;
            } else {
                let h = g_vec_get(ht_vec, it);
                if load64(h) > cur_b { gm_append_lines(out_buf, lb, cur_b, load64(h)); }
                gm_append_lines(out_buf, lt, load64(h + 16), load64(h + 24));
                cur_b = load64(h + 8);
                it = it + 1;
            }
        } else {
            // Coalesce overlapping hunks across both sides
            let ho0 = io;
            let ht0 = it;
            let span_b0 = load64(g_vec_get(ho_vec, io));
            if load64(g_vec_get(ht_vec, it)) < span_b0 { span_b0 = load64(g_vec_get(ht_vec, it)); }
            let span_b1 = load64(g_vec_get(ho_vec, io) + 8);
            if load64(g_vec_get(ht_vec, it) + 8) > span_b1 { span_b1 = load64(g_vec_get(ht_vec, it) + 8); }
            io = io + 1;
            it = it + 1;
            let growing = 1;
            while growing {
                growing = 0;
                if io < nho && load64(g_vec_get(ho_vec, io)) <= span_b1 {
                    let e1 = load64(g_vec_get(ho_vec, io) + 8);
                    if e1 > span_b1 { span_b1 = e1; }
                    io = io + 1;
                    growing = 1;
                }
                if it < nht && load64(g_vec_get(ht_vec, it)) <= span_b1 {
                    let e1 = load64(g_vec_get(ht_vec, it) + 8);
                    if e1 > span_b1 { span_b1 = e1; }
                    it = it + 1;
                    growing = 1;
                }
            }

            if span_b0 > cur_b { gm_append_lines(out_buf, lb, cur_b, span_b0); }
            gm_apply_hunk_range(lb, lo, ho_vec, ho0, io, span_b0, span_b1, tmp_o);
            gm_apply_hunk_range(lb, lt, ht_vec, ht0, it, span_b0, span_b1, tmp_t);

            if g_buf_len(tmp_o) == g_buf_len(tmp_t) && g_memcmp(g_buf_data(tmp_o), g_buf_data(tmp_t), g_buf_len(tmp_o)) == 0 {
                g_buf_append(out_buf, g_buf_data(tmp_o), g_buf_len(tmp_o));
            } else {
                conflicts = conflicts + 1;
                g_buf_puts(out_buf, "<<<<<<< ");
                g_buf_puts(out_buf, label_ours);
                g_buf_push(out_buf, 10);
                g_buf_append(out_buf, g_buf_data(tmp_o), g_buf_len(tmp_o));
                if g_buf_len(tmp_o) > 0 && load8(g_buf_data(tmp_o) + g_buf_len(tmp_o) - 1) != 10 {
                    g_buf_push(out_buf, 10);
                }
                g_buf_puts(out_buf, "=======\n");
                g_buf_append(out_buf, g_buf_data(tmp_t), g_buf_len(tmp_t));
                if g_buf_len(tmp_t) > 0 && load8(g_buf_data(tmp_t) + g_buf_len(tmp_t) - 1) != 10 {
                    g_buf_push(out_buf, 10);
                }
                g_buf_puts(out_buf, ">>>>>>> ");
                g_buf_puts(out_buf, label_theirs);
                g_buf_push(out_buf, 10);
            }
            cur_b = span_b1;
        }
    }

    if cur_b < nb { gm_append_lines(out_buf, lb, cur_b, nb); }

    g_buf_free(tmp_o);
    g_buf_free(tmp_t);
    g_vec_free(ho_vec);
    g_vec_free(ht_vec);
    g_vec_free(ops_o);
    g_vec_free(ops_t);
    g_vec_free(lb);
    g_vec_free(lo);
    g_vec_free(lt);

    store64(out_conflicts_p, conflicts);
    return conflicts;
}

// ---- Commit Creation (porcelain git commit, supports MERGE_HEAD and --amend) ----

fn gm_commit_prepare(repo, message, allow_empty, amend) {
    let entries = git_index_read(repo);
    if !entries { return -1; }
    if git_index_has_conflicts(entries) {
        g_vec_free(entries);
        return g_set_err("cannot commit: you have unmerged paths");
    }

    let tree_oid = g_alloc(24);
    if git_index_write_tree_and_cache(repo, entries, tree_oid) < 0 {
        g_vec_free(entries);
        return -1;
    }
    g_vec_free(entries);

    let parents = g_vec_new(4);
    let head_oid = g_alloc(24);
    let has_head = git_head_resolve(repo, head_oid);
    if has_head {
        let hcm = git_commit_read(repo, head_oid);
        if amend {
            if hcm {
                let hp = load64(hcm + 8);
                let i = 0;
                while i < g_vec_len(hp) { g_vec_push(parents, g_vec_get(hp, i)); i = i + 1; }
            }
        } else {
            if !allow_empty && hcm && g_oid_eq(load64(hcm), tree_oid) {
                // Allow empty tree diff if completing a merge
                let mh_path = g_path_join(git_repo_git_dir(repo), "MERGE_HEAD");
                if !g_exists(mh_path) {
                    g_vec_free(parents);
                    return g_set_err("nothing to commit, working tree clean");
                }
            }
            g_vec_push(parents, head_oid);
        }
    }

    // Check .git/MERGE_HEAD for additional merge parents
    let mh_path = g_path_join(git_repo_git_dir(repo), "MERGE_HEAD");
    let mh_buf = g_buf_new(128);
    if g_read_file(mh_path, mh_buf) == 0 {
        let data = g_buf_data(mh_buf);
        let len = g_buf_len(mh_buf);
        let pos = 0;
        while pos < len {
            let s0 = pos;
            while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
            if pos - s0 >= 40 {
                let poid = g_alloc(24);
                if g_hex_to_oid(data + s0, poid) { g_vec_push(parents, poid); }
            }
            if pos < len { pos = pos + 1; }
        }
    }
    g_buf_free(mh_buf);

    let ts = g_now_sec();
    let author = git_format_ident(git_user_name(repo), git_user_email(repo), ts, "+0000");
    let committer = git_format_ident(git_committer_name(repo), git_committer_email(repo), ts, "+0000");

    let b = go_commit_buffer(tree_oid, parents, author, committer, message);
    g_vec_free(parents);
    return b;
}

fn gm_commit_publish(repo, message, new_oid, out_commit_oid20) {
    let sym = git_head_symref(repo);
    let target_ref = "HEAD";
    if sym { target_ref = sym; }
    let first_line = message;
    let nl = g_strchr(message, 10);
    if nl { first_line = g_strndup(message, nl - message); }
    if git_ref_update(repo, target_ref, new_oid, g_strjoin2("commit: ", first_line)) < 0 {
        return -1;
    }

    g_unlink(g_path_join(git_repo_git_dir(repo), "MERGE_HEAD"));
    g_unlink(g_path_join(git_repo_git_dir(repo), "MERGE_MSG"));
    if out_commit_oid20 { g_oid_copy(out_commit_oid20, new_oid); }
    return 0;
}

fn git_commit_staged(repo, message, allow_empty, amend, out_commit_oid20) {
    let b = gm_commit_prepare(repo, message, allow_empty, amend);
    let new_oid = g_alloc(24);
    if go_write_commit(repo, b, new_oid) < 0 { return -1; }
    return gm_commit_publish(repo, message, new_oid, out_commit_oid20);
}

// ---- High-level 3-Way Merge (Fast-Forward + 3-Way Tree/Content Merge) ----
// Returns: 0 = merged cleanly (or up-to-date), 1 = conflicts written to worktree & index, -1 = error.

fn gm_collect_union_paths(fa, fb, fc) {
    let all = g_vec_new(64);
    let i = 0;
    while i < g_vec_len(fa) { g_vec_push(all, load64(g_vec_get(fa, i) + 8)); i = i + 1; }
    i = 0;
    while i < g_vec_len(fb) { g_vec_push(all, load64(g_vec_get(fb, i) + 8)); i = i + 1; }
    i = 0;
    while i < g_vec_len(fc) { g_vec_push(all, load64(g_vec_get(fc, i) + 8)); i = i + 1; }
    g_vec_sort_strings(all);
    let uniq = g_vec_new(g_vec_len(all) + 4);
    let prev = 0;
    i = 0;
    while i < g_vec_len(all) {
        let cur = g_vec_get(all, i);
        if !prev || !g_streq(prev, cur) {
            g_vec_push(uniq, cur);
            prev = cur;
        }
        i = i + 1;
    }
    g_vec_free(all);
    return uniq;
}

fn gm_flat_eq(a, b) {
    if !a && !b { return 1; }
    if !a || !b { return 0; }
    return load64(a) == load64(b) && g_oid_eq(load64(a + 16), load64(b + 16));
}

fn git_merge(repo, target_spec, no_commit, custom_msg) {
    let ours_oid = g_alloc(24);
    let theirs_oid = g_alloc(24);
    if !git_head_resolve(repo, ours_oid) {
        return g_set_err("cannot merge into unborn HEAD");
    }
    if git_rev_parse(repo, target_spec, theirs_oid) < 0 { return -1; }
    if git_peel_to_type(repo, theirs_oid, 1, theirs_oid) < 0 {
        return g_set_err("merge target is not a commit");
    }

    // Already up to date?
    if git_is_ancestor(repo, theirs_oid, ours_oid) {
        g_println("Already up to date.");
        return 0;
    }

    // Fast-forward?
    if git_is_ancestor(repo, ours_oid, theirs_oid) {
        let tcm = git_commit_read(repo, theirs_oid);
        if !tcm { return g_set_err("cannot read target commit"); }
        if git_wt_checkout_tree(repo, load64(tcm), 0) < 0 { return -1; }
        let sym = git_head_symref(repo);
        let ref_to_move = "HEAD";
        if sym { ref_to_move = sym; }
        if git_ref_update(repo, ref_to_move, theirs_oid, g_strjoin2("merge ", g_strjoin2(target_spec, ": Fast-forward"))) < 0 {
            return -1;
        }
        g_println("Fast-forward");
        return 0;
    }

    // 3-way merge
    let base_oid = g_alloc(24);
    let has_base = git_merge_base(repo, ours_oid, theirs_oid, base_oid);
    let ocm = git_commit_read(repo, ours_oid);
    let tcm = git_commit_read(repo, theirs_oid);
    let fbase = g_vec_new(4);
    if has_base {
        let bcm = git_commit_read(repo, base_oid);
        if bcm { fbase = git_tree_flatten_sorted(repo, load64(bcm)); }
    }
    let fours = git_tree_flatten_sorted(repo, load64(ocm));
    let ftheirs = git_tree_flatten_sorted(repo, load64(tcm));
    let paths = gm_collect_union_paths(fbase, fours, ftheirs);

    let new_idx = g_vec_new(g_vec_len(paths) + 8);
    let wt = git_repo_work_tree(repo);
    let bbuf = g_buf_new(4096);
    let obuf = g_buf_new(4096);
    let tbuf = g_buf_new(4096);
    let mbuf = g_buf_new(4096);
    let st = g_alloc(144);
    let conf_p = g_alloc(8);
    let total_conflicts = 0;

    let i = 0;
    while i < g_vec_len(paths) {
        let path = g_vec_get(paths, i);
        let eb = gw_find_flat(fbase, path);
        let eo = gw_find_flat(fours, path);
        let et = gw_find_flat(ftheirs, path);

        if gm_flat_eq(eo, et) {
            // Identical in ours and theirs (including both deleted)
            if eo {
                let ne = git_idx_entry_new(path, load64(eo), load64(eo + 16), 0);
                if g_lstat(g_path_join(wt, path), st) == 0 { git_idx_entry_set_stat(ne, st); }
                g_vec_push(new_idx, ne);
            }
        } else if gm_flat_eq(eb, eo) {
            // Unchanged in ours -> take theirs
            if et {
                git_wt_materialize_entry(repo, path, load64(et), load64(et + 16), st);
                let ne = git_idx_entry_new(path, load64(et), load64(et + 16), 0);
                git_idx_entry_set_stat(ne, st);
                g_vec_push(new_idx, ne);
            } else {
                g_unlink(g_path_join(wt, path));
                gw_cleanup_empty_dirs(wt, path);
            }
        } else if gm_flat_eq(eb, et) {
            // Unchanged in theirs -> keep ours
            if eo {
                let ne = git_idx_entry_new(path, load64(eo), load64(eo + 16), 0);
                if g_lstat(g_path_join(wt, path), st) == 0 { git_idx_entry_set_stat(ne, st); }
                g_vec_push(new_idx, ne);
            }
        } else if eo && et {
            // Both modified (or both added differently) -> 3-way content merge
            g_buf_clear(bbuf);
            if eb { gd_read_blob_buf(repo, load64(eb + 16), bbuf); }
            gd_read_blob_buf(repo, load64(eo + 16), obuf);
            gd_read_blob_buf(repo, load64(et + 16), tbuf);

            let is_bin = gd_is_binary(g_buf_data(obuf), g_buf_len(obuf)) || gd_is_binary(g_buf_data(tbuf), g_buf_len(tbuf));
            let ccount = 0;
            if is_bin {
                ccount = 1;
            } else {
                ccount = git_merge_3way_content(g_buf_data(bbuf), g_buf_len(bbuf),
                    g_buf_data(obuf), g_buf_len(obuf),
                    g_buf_data(tbuf), g_buf_len(tbuf),
                    "HEAD", target_spec, mbuf, conf_p);
            }

            if ccount == 0 {
                // Cleanly merged! Write new blob to ODB, materialize, stage 0
                let moid = g_alloc(24);
                git_odb_write(repo, 3, g_buf_data(mbuf), g_buf_len(mbuf), moid);
                let mode = load64(eo);
                git_wt_materialize_entry(repo, path, mode, moid, st);
                let ne = git_idx_entry_new(path, mode, moid, 0);
                git_idx_entry_set_stat(ne, st);
                g_vec_push(new_idx, ne);
            } else {
                // Conflict! Write conflicted file to worktree and stages 1/2/3 to index
                total_conflicts = total_conflicts + 1;
                if !is_bin {
                    let abs = g_path_join(wt, path);
                    g_mkdir_p(g_path_dirname(abs), 493);
                    g_write_file(abs, g_buf_data(mbuf), g_buf_len(mbuf), 420);
                }
                if eb { g_vec_push(new_idx, git_idx_entry_new(path, load64(eb), load64(eb + 16), 1)); }
                g_vec_push(new_idx, git_idx_entry_new(path, load64(eo), load64(eo + 16), 2));
                g_vec_push(new_idx, git_idx_entry_new(path, load64(et), load64(et + 16), 3));
                g_print("CONFLICT (content): Merge conflict in ");
                g_println(path);
            }
        } else {
            // Modify/delete conflict
            total_conflicts = total_conflicts + 1;
            if eb { g_vec_push(new_idx, git_idx_entry_new(path, load64(eb), load64(eb + 16), 1)); }
            if eo { g_vec_push(new_idx, git_idx_entry_new(path, load64(eo), load64(eo + 16), 2)); }
            if et {
                g_vec_push(new_idx, git_idx_entry_new(path, load64(et), load64(et + 16), 3));
                git_wt_materialize_entry(repo, path, load64(et), load64(et + 16), st);
            }
            g_print("CONFLICT (modify/delete): ");
            g_println(path);
        }
        i = i + 1;
    }

    git_index_write(repo, new_idx);
    g_buf_free(bbuf); g_buf_free(obuf); g_buf_free(tbuf); g_buf_free(mbuf);
    g_vec_free(new_idx); g_vec_free(paths);
    g_vec_free(fbase); g_vec_free(fours); g_vec_free(ftheirs);

    let msg = custom_msg;
    if !msg || g_strlen(msg) == 0 {
        msg = g_strjoin3("Merge branch '", target_spec, "'\n");
    }

    // Write MERGE_HEAD and MERGE_MSG
    let mh_txt = g_strjoin2(g_oid_hex_alloc(theirs_oid), "\n");
    g_write_file(g_path_join(git_repo_git_dir(repo), "MERGE_HEAD"), mh_txt, g_strlen(mh_txt), 420);
    g_write_file(g_path_join(git_repo_git_dir(repo), "MERGE_MSG"), msg, g_strlen(msg), 420);

    if total_conflicts > 0 {
        g_println("Automatic merge failed; fix conflicts and then commit the result.");
        return 1;
    }

    if no_commit {
        g_println("Automatic merge went well; stopped before committing as requested");
        return 0;
    }

    let merge_oid = g_alloc(24);
    if git_commit_staged(repo, msg, 1, 0, merge_oid) < 0 { return -1; }
    g_print("Merge made by the 'ort' strategy: ");
    g_println(g_strndup(g_oid_hex_alloc(merge_oid), 7));
    return 0;
}
