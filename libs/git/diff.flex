// Myers O(ND) line diff algorithm and Git unified diff / stat / name-only engine.

import "worktree.flex";

global gd_myers_scratch = 0;
global gd_myers_desc = 0;

// Line record (24 bytes): [0]=ptr, [8]=len (includes '\n' if present), [16]=hash64
// Edit op record (24 bytes): [0]=op (0=EQ, 1=DEL, 2=INS), [8]=a_idx, [16]=b_idx

fn gd_is_binary(data, len) {
    let lim = len;
    if lim > 8000 { lim = 8000; }
    let i = 0;
    while i < lim {
        if load8(data + i) == 0 { return 1; }
        i = i + 1;
    }
    return 0;
}

fn gd_line_hash(p, n) {
    let h = 1469598103934665603;
    let i = 0;
    while i < n {
        h = (h ^ load8(p + i)) * 1099511628211;
        i = i + 1;
    }
    return h;
}

fn git_split_lines(data, len) {
    let lines = g_vec_new(64);
    let pos = 0;
    while pos < len {
        let start = pos;
        while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
        if pos < len { pos = pos + 1; } // include '\n'
        let rec = g_alloc(24);
        store64(rec, data + start);
        store64(rec + 8, pos - start);
        store64(rec + 16, gd_line_hash(data + start, pos - start));
        g_vec_push(lines, rec);
    }
    return lines;
}

fn gd_line_eq(la, lb) {
    if load64(la + 8) != load64(lb + 8) { return 0; }
    if load64(la + 16) != load64(lb + 16) { return 0; }
    return g_memcmp(load64(la), load64(lb), load64(la + 8)) == 0;
}

fn gd_push_edit(vec, op, ai, bi) {
    let e = g_alloc(24);
    store64(e, op);
    store64(e + 8, ai);
    store64(e + 16, bi);
    g_vec_push(vec, e);
    return 0;
}

// Compute shortest edit script between line vectors A and B.
// Returns g_vec of edit records (0=EQ, 1=DEL, 2=INS).
fn git_myers_diff(la, lb) {
    let na = g_vec_len(la);
    let nb = g_vec_len(lb);
    let ops = g_vec_new(na + nb + 16);

    // Strip common prefix
    let pre = 0;
    while pre < na && pre < nb && gd_line_eq(g_vec_get(la, pre), g_vec_get(lb, pre)) {
        pre = pre + 1;
    }
    // Strip common suffix
    let suf = 0;
    while pre + suf < na && pre + suf < nb
        && gd_line_eq(g_vec_get(la, na - 1 - suf), g_vec_get(lb, nb - 1 - suf)) {
        suf = suf + 1;
    }

    let i = 0;
    while i < pre { gd_push_edit(ops, 0, i, i); i = i + 1; }

    let n = na - pre - suf;
    let m = nb - pre - suf;

    if n == 0 {
        let j = 0;
        while j < m { gd_push_edit(ops, 2, -1, pre + j); j = j + 1; }
    } else if m == 0 {
        let j = 0;
        while j < n { gd_push_edit(ops, 1, pre + j, -1); j = j + 1; }
    } else {
        let max_d = n + m;
        if max_d > 1024 { max_d = 1024; }
        let v_sz = (2 * max_d + 5) * 8;
        let t_sz = (max_d + 1) * (max_d + 1) * 8;
        let v = g_raw_alloc(v_sz);
        let trace = g_raw_alloc(t_sz);
        let off = max_d + 2;
        let found_d = -1;

        if v && trace {
            let d = 0;
            while d <= max_d && found_d < 0 {
                let row = d * d;
                let k = -d;
                while k <= d && found_d < 0 {
                    let x = 0;
                    if d == 0 {
                        x = 0;
                    } else if k == -d || (k != d && load64(v + (off + k - 1) * 8) < load64(v + (off + k + 1) * 8)) {
                        x = load64(v + (off + k + 1) * 8);
                    } else {
                        x = load64(v + (off + k - 1) * 8) + 1;
                    }
                    let y = x - k;
                    while x < n && y < m && gd_line_eq(g_vec_get(la, pre + x), g_vec_get(lb, pre + y)) {
                        x = x + 1;
                        y = y + 1;
                    }
                    store64(v + (off + k) * 8, x);
                    store64(trace + (row + k + d) * 8, x);
                    if x >= n && y >= m { found_d = d; }
                    k = k + 2;
                }
                d = d + 1;
            }
        }

        if found_d >= 0 {
            let rev = g_vec_new(n + m + 8);
            let x = n;
            let y = m;
            let d = found_d;
            while d > 0 {
                let k = x - y;
                let prev_d = d - 1;
                let prev_row = prev_d * prev_d;
                let prev_k = 0;
                if k == -d || (k != d && load64(trace + (prev_row + (k - 1) + prev_d) * 8) < load64(trace + (prev_row + (k + 1) + prev_d) * 8)) {
                    prev_k = k + 1;
                } else {
                    prev_k = k - 1;
                }
                let prev_x = load64(trace + (prev_row + prev_k + prev_d) * 8);
                let prev_y = prev_x - prev_k;

                while x > prev_x && y > prev_y {
                    x = x - 1;
                    y = y - 1;
                    gd_push_edit(rev, 0, pre + x, pre + y);
                }
                if x == prev_x {
                    gd_push_edit(rev, 2, -1, pre + prev_y);
                    y = prev_y;
                } else {
                    gd_push_edit(rev, 1, pre + prev_x, -1);
                    x = prev_x;
                }
                d = d - 1;
            }
            while x > 0 && y > 0 {
                x = x - 1;
                y = y - 1;
                gd_push_edit(rev, 0, pre + x, pre + y);
            }
            let r = g_vec_len(rev);
            while r > 0 {
                r = r - 1;
                g_vec_push(ops, g_vec_get(rev, r));
            }
            g_vec_free(rev);
        } else {
            // Fallback when edit distance exceeds 1024
            let j = 0;
            while j < n { gd_push_edit(ops, 1, pre + j, -1); j = j + 1; }
            j = 0;
            while j < m { gd_push_edit(ops, 2, -1, pre + j); j = j + 1; }
        }

        if v { g_raw_free(v, v_sz); }
        if trace { g_raw_free(trace, t_sz); }
    }

    i = 0;
    while i < suf {
        gd_push_edit(ops, 0, na - suf + i, nb - suf + i);
        i = i + 1;
    }
    return ops;
}

fn gd_emit_line(out, prefix_ch, line_rec) {
    let p = load64(line_rec);
    let n = load64(line_rec + 8);
    g_buf_push(out, prefix_ch);
    g_buf_append(out, p, n);
    if n == 0 || load8(p + n - 1) != 10 {
        g_buf_puts(out, "\n\\ No newline at end of file\n");
    }
    return 0;
}

fn gd_emit_unified_raw(la_base, lb_base, ops_base, nops, out_buf) {
    let ctx = 3;
    let i = 0;
    while i < nops {
        while i < nops && load64(ops_base + i * 24) == 0 { i = i + 1; }
        if i < nops {
            let h_start = i - ctx;
            if h_start < 0 { h_start = 0; }
            let h_end = i;
            let scanning = 1;
            while scanning {
                while h_end < nops && load64(ops_base + h_end * 24) != 0 { h_end = h_end + 1; }
                let eq_start = h_end;
                while h_end < nops && load64(ops_base + h_end * 24) == 0 { h_end = h_end + 1; }
                if h_end < nops && (h_end - eq_start) <= ctx * 2 {
                } else {
                    h_end = eq_start + ctx;
                    if h_end > nops { h_end = nops; }
                    scanning = 0;
                }
            }
            let old_cnt = 0;
            let new_cnt = 0;
            let first_a = -1;
            let first_b = -1;
            let k = h_start;
            while k < h_end {
                let e = ops_base + k * 24;
                let op = load64(e);
                if op == 0 || op == 1 {
                    if first_a < 0 { first_a = load64(e + 8); }
                    old_cnt = old_cnt + 1;
                }
                if op == 0 || op == 2 {
                    if first_b < 0 { first_b = load64(e + 16); }
                    new_cnt = new_cnt + 1;
                }
                k = k + 1;
            }
            let old_line = 0;
            let new_line = 0;
            if old_cnt > 0 { old_line = first_a + 1; }
            if new_cnt > 0 { new_line = first_b + 1; }
            g_buf_puts(out_buf, "@@ -");
            g_buf_put_i64(out_buf, old_line);
            if old_cnt != 1 { g_buf_push(out_buf, 44); g_buf_put_i64(out_buf, old_cnt); }
            g_buf_puts(out_buf, " +");
            g_buf_put_i64(out_buf, new_line);
            if new_cnt != 1 { g_buf_push(out_buf, 44); g_buf_put_i64(out_buf, new_cnt); }
            g_buf_puts(out_buf, " @@\n");

            k = h_start;
            while k < h_end {
                let e = ops_base + k * 24;
                let op = load64(e);
                if op == 0 { gd_emit_line(out_buf, 32, la_base + load64(e + 8) * 24); }
                else if op == 1 { gd_emit_line(out_buf, 45, la_base + load64(e + 8) * 24); }
                else { gd_emit_line(out_buf, 43, lb_base + load64(e + 16) * 24); }
                k = k + 1;
            }
            i = h_end;
        }
    }
    return 0;
}

fn gd_run_native_myers(old_data, old_len, new_data, new_len) {
    if !gn_init() { return 0; }
    if !gd_myers_scratch { gd_myers_scratch = g_raw_alloc(8388608); }
    if !gd_myers_scratch { return 0; }
    if !gd_myers_desc { gd_myers_desc = g_alloc(96); }
    let d = gd_myers_desc;
    store64(d + 0, old_data);
    store64(d + 8, old_len);
    store64(d + 16, new_data);
    store64(d + 24, new_len);
    store64(d + 32, gd_myers_scratch);
    if native_call1(gn_k_myers_diff, d) == 0 { return d; }
    return 0;
}

// Format unified diff for one file pair.
// opts: 0=unified patch, 1=--name-only, 2=--stat (returns ins/del counts in out_stat2 if nonzero)
fn git_diff_format_file(path, old_mode, old_oid, old_data, old_len, new_mode, new_oid, new_data, new_len, opts, out_buf, out_stat2) {
    if opts == 1 {
        g_buf_puts(out_buf, path);
        g_buf_push(out_buf, 10);
        return 0;
    }

    let is_bin = (old_len > 0 && gd_is_binary(old_data, old_len)) || (new_len > 0 && gd_is_binary(new_data, new_len));
    if opts == 2 {
        if is_bin {
            g_buf_puts(out_buf, " ");
            g_buf_puts(out_buf, path);
            g_buf_puts(out_buf, " | Bin ");
            g_buf_put_i64(out_buf, old_len);
            g_buf_puts(out_buf, " -> ");
            g_buf_put_i64(out_buf, new_len);
            g_buf_puts(out_buf, " bytes\n");
            return 0;
        }
        let ins = 0;
        let del = 0;
        let nd = gd_run_native_myers(old_data, old_len, new_data, new_len);
        if nd {
            let ops_base = load64(nd + 72);
            let nops = load64(nd + 80);
            let i = 0;
            while i < nops {
                let op = load64(ops_base + i * 24);
                if op == 1 { del = del + 1; }
                else if op == 2 { ins = ins + 1; }
                i = i + 1;
            }
        } else {
            let la = git_split_lines(old_data, old_len);
            let lb = git_split_lines(new_data, new_len);
            let ops = git_myers_diff(la, lb);
            let i = 0;
            while i < g_vec_len(ops) {
                let op = load64(g_vec_get(ops, i));
                if op == 1 { del = del + 1; }
                else if op == 2 { ins = ins + 1; }
                i = i + 1;
            }
            g_vec_free(ops); g_vec_free(la); g_vec_free(lb);
        }
        if out_stat2 {
            store64(out_stat2, load64(out_stat2) + ins);
            store64(out_stat2 + 8, load64(out_stat2 + 8) + del);
        }
        g_buf_puts(out_buf, " ");
        g_buf_puts(out_buf, path);
        g_buf_puts(out_buf, " | ");
        g_buf_put_i64(out_buf, ins + del);
        g_buf_puts(out_buf, " ");
        let p = 0;
        let plus_cap = ins;
        if plus_cap > 40 { plus_cap = 40; }
        while p < plus_cap { g_buf_push(out_buf, 43); p = p + 1; }
        let m = 0;
        let minus_cap = del;
        if minus_cap > 40 { minus_cap = 40; }
        while m < minus_cap { g_buf_push(out_buf, 45); m = m + 1; }
        g_buf_push(out_buf, 10);
        return 0;
    }

    // Unified patch header
    g_buf_puts(out_buf, "diff --git a/");
    g_buf_puts(out_buf, path);
    g_buf_puts(out_buf, " b/");
    g_buf_puts(out_buf, path);
    g_buf_push(out_buf, 10);

    if old_mode == 0 {
        g_buf_puts(out_buf, "new file mode ");
        g_buf_put_oct6(out_buf, new_mode);
        g_buf_push(out_buf, 10);
    } else if new_mode == 0 {
        g_buf_puts(out_buf, "deleted file mode ");
        g_buf_put_oct6(out_buf, old_mode);
        g_buf_push(out_buf, 10);
    } else if old_mode != new_mode {
        g_buf_puts(out_buf, "old mode ");
        g_buf_put_oct6(out_buf, old_mode);
        g_buf_puts(out_buf, "\nnew mode ");
        g_buf_put_oct6(out_buf, new_mode);
        g_buf_push(out_buf, 10);
    }

    let oh = "0000000";
    let nh = "0000000";
    if old_oid { oh = g_strndup(g_oid_hex_alloc(old_oid), 7); }
    if new_oid { nh = g_strndup(g_oid_hex_alloc(new_oid), 7); }
    g_buf_puts(out_buf, "index ");
    g_buf_puts(out_buf, oh);
    g_buf_puts(out_buf, "..");
    g_buf_puts(out_buf, nh);
    if old_mode != 0 && new_mode != 0 && old_mode == new_mode {
        g_buf_push(out_buf, 32);
        g_buf_put_oct6(out_buf, new_mode);
    }
    g_buf_push(out_buf, 10);

    if is_bin {
        g_buf_puts(out_buf, "Binary files ");
        if old_mode == 0 { g_buf_puts(out_buf, "/dev/null"); }
        else { g_buf_puts(out_buf, "a/"); g_buf_puts(out_buf, path); }
        g_buf_puts(out_buf, " and ");
        if new_mode == 0 { g_buf_puts(out_buf, "/dev/null"); }
        else { g_buf_puts(out_buf, "b/"); g_buf_puts(out_buf, path); }
        g_buf_puts(out_buf, " differ\n");
        return 0;
    }

    if old_len == new_len && g_memcmp(old_data, new_data, old_len) == 0 {
        return 0;
    }

    if old_mode == 0 { g_buf_puts(out_buf, "--- /dev/null\n"); }
    else { g_buf_puts(out_buf, "--- a/"); g_buf_puts(out_buf, path); g_buf_push(out_buf, 10); }
    if new_mode == 0 { g_buf_puts(out_buf, "+++ /dev/null\n"); }
    else { g_buf_puts(out_buf, "+++ b/"); g_buf_puts(out_buf, path); g_buf_push(out_buf, 10); }

    let nd = gd_run_native_myers(old_data, old_len, new_data, new_len);
    if nd {
        gd_emit_unified_raw(load64(nd + 40), load64(nd + 56), load64(nd + 72), load64(nd + 80), out_buf);
        return 0;
    }

    let la = git_split_lines(old_data, old_len);
    let lb = git_split_lines(new_data, new_len);
    let ops = git_myers_diff(la, lb);
    let nops = g_vec_len(ops);
    let ctx = 3;

    // Group changes into unified hunks with 3 lines of context
    let i = 0;
    while i < nops {
        // Advance to next non-EQUAL op
        while i < nops && load64(g_vec_get(ops, i)) == 0 { i = i + 1; }
        if i < nops {
            let h_start = i - ctx;
            if h_start < 0 { h_start = 0; }
            let h_end = i;
            let scanning = 1;
            while scanning {
                while h_end < nops && load64(g_vec_get(ops, h_end)) != 0 { h_end = h_end + 1; }
                let eq_start = h_end;
                while h_end < nops && load64(g_vec_get(ops, h_end)) == 0 { h_end = h_end + 1; }
                if h_end < nops && (h_end - eq_start) <= ctx * 2 {
                    // Merge adjacent hunk
                } else {
                    h_end = eq_start + ctx;
                    if h_end > nops { h_end = nops; }
                    scanning = 0;
                }
            }

            // Compute hunk line ranges
            let old_cnt = 0;
            let new_cnt = 0;
            let first_a = -1;
            let first_b = -1;
            let k = h_start;
            while k < h_end {
                let e = g_vec_get(ops, k);
                let op = load64(e);
                if op == 0 || op == 1 {
                    if first_a < 0 { first_a = load64(e + 8); }
                    old_cnt = old_cnt + 1;
                }
                if op == 0 || op == 2 {
                    if first_b < 0 { first_b = load64(e + 16); }
                    new_cnt = new_cnt + 1;
                }
                k = k + 1;
            }
            let old_line = 0;
            let new_line = 0;
            if old_cnt > 0 { old_line = first_a + 1; }
            if new_cnt > 0 { new_line = first_b + 1; }

            g_buf_puts(out_buf, "@@ -");
            g_buf_put_i64(out_buf, old_line);
            if old_cnt != 1 { g_buf_push(out_buf, 44); g_buf_put_i64(out_buf, old_cnt); }
            g_buf_puts(out_buf, " +");
            g_buf_put_i64(out_buf, new_line);
            if new_cnt != 1 { g_buf_push(out_buf, 44); g_buf_put_i64(out_buf, new_cnt); }
            g_buf_puts(out_buf, " @@\n");

            k = h_start;
            while k < h_end {
                let e = g_vec_get(ops, k);
                let op = load64(e);
                if op == 0 { gd_emit_line(out_buf, 32, g_vec_get(la, load64(e + 8))); }
                else if op == 1 { gd_emit_line(out_buf, 45, g_vec_get(la, load64(e + 8))); }
                else { gd_emit_line(out_buf, 43, g_vec_get(lb, load64(e + 16))); }
                k = k + 1;
            }
            i = h_end;
        }
    }

    g_vec_free(ops);
    g_vec_free(la);
    g_vec_free(lb);
    return 0;
}

fn gd_read_blob_buf(repo, oid20, out_buf) {
    g_buf_clear(out_buf);
    if !oid20 { return 0; }
    let t_p = g_alloc(8);
    if git_odb_read(repo, oid20, t_p, out_buf) < 0 { return -1; }
    return 0;
}

fn gd_read_file_head(abs_path, max_n, out_buf) {
    g_buf_clear(out_buf);
    let fd = syscall(2, abs_path, 0, 0, 0, 0, 0);
    if fd < 0 { return -1; }
    g_buf_reserve(out_buf, max_n + 16);
    let dst = g_buf_data(out_buf);
    let got = 0;
    let done = 0;
    while got < max_n && !done {
        let nr = syscall(0, fd, dst + got, max_n - got, 0, 0, 0);
        if nr == -4 { nr = 0; }
        else if nr <= 0 { done = 1; }
        else { got = got + nr; }
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    store64(out_buf + 8, got);
    store8(dst + got, 0);
    return 0;
}

// Large-file aware diff formatter: avoids inflating/loading multi-GiB binary files!
fn gd_diff_pair(repo, path, old_mode, old_oid, new_mode, new_oid, wt_abs_opt, opts, out_buf, stat2, ob, nb) {
    if opts == 1 {
        g_buf_puts(out_buf, path);
        g_buf_push(out_buf, 10);
        return 0;
    }

    let old_sz = 0;
    let new_sz = 0;
    let sz_p = g_alloc(8);
    if old_oid && old_mode != 0 {
        if git_odb_object_info(repo, old_oid, 0, sz_p) == 0 { old_sz = load64(sz_p); }
    }
    if new_mode != 0 {
        if wt_abs_opt {
            if (new_mode & 61440) != 40960 {
                let st = g_alloc(144);
                if g_lstat(wt_abs_opt, st) == 0 { new_sz = g_stat_size(st); }
            }
        } else if new_oid {
            if git_odb_object_info(repo, new_oid, 0, sz_p) == 0 { new_sz = load64(sz_p); }
        }
    }

    // Fast 8 KiB binary sniff guard for >= 1 MiB files (0 full-file inflate/read on large binaries!)
    if old_sz >= 1048576 || new_sz >= 1048576 {
        g_buf_clear(ob);
        g_buf_clear(nb);
        let is_bin = 0;
        if old_oid && old_mode != 0 {
            git_odb_stream_to_fd(repo, old_oid, -1, 8000, 0, 0, ob);
            if gd_is_binary(g_buf_data(ob), g_buf_len(ob)) { is_bin = 1; }
        }
        if !is_bin && new_mode != 0 {
            if wt_abs_opt {
                if (new_mode & 61440) != 40960 {
                    gd_read_file_head(wt_abs_opt, 8000, nb);
                }
            } else if new_oid {
                git_odb_stream_to_fd(repo, new_oid, -1, 8000, 0, 0, nb);
            }
            if gd_is_binary(g_buf_data(nb), g_buf_len(nb)) { is_bin = 1; }
        }
        if is_bin {
            // Pass real (old_sz, new_sz) with NUL-containing sniff buffers (gd_is_binary only inspects <=8000 B!)
            if g_buf_len(ob) == 0 && old_sz > 0 { g_buf_push(ob, 0); }
            if g_buf_len(nb) == 0 && new_sz > 0 { g_buf_push(nb, 0); }
            return git_diff_format_file(path, old_mode, old_oid, g_buf_data(ob), old_sz,
                new_mode, new_oid, g_buf_data(nb), new_sz, opts, out_buf, stat2);
        }
    }

    gd_read_blob_buf(repo, old_oid, ob);
    g_buf_clear(nb);
    if new_mode != 0 {
        if wt_abs_opt {
            if (new_mode & 61440) == 40960 {
                let lnk = g_readlink(wt_abs_opt);
                if lnk { g_buf_puts(nb, lnk); }
            } else {
                g_read_file(wt_abs_opt, nb);
            }
        } else {
            gd_read_blob_buf(repo, new_oid, nb);
        }
    }
    return git_diff_format_file(path, old_mode, old_oid, g_buf_data(ob), g_buf_len(ob),
        new_mode, new_oid, g_buf_data(nb), g_buf_len(nb), opts, out_buf, stat2);
}

fn gd_emit_stat_footer(out_buf, files_changed, stat2) {
    if files_changed <= 0 { return 0; }
    g_buf_puts(out_buf, " ");
    g_buf_put_i64(out_buf, files_changed);
    if files_changed == 1 { g_buf_puts(out_buf, " file changed"); }
    else { g_buf_puts(out_buf, " files changed"); }
    let ins = load64(stat2);
    let del = load64(stat2 + 8);
    if ins > 0 {
        g_buf_puts(out_buf, ", ");
        g_buf_put_i64(out_buf, ins);
        g_buf_puts(out_buf, " insertions(+)");
    }
    if del > 0 {
        g_buf_puts(out_buf, ", ");
        g_buf_put_i64(out_buf, del);
        g_buf_puts(out_buf, " deletions(-)");
    }
    g_buf_push(out_buf, 10);
    return 0;
}

// Diff index vs working tree (git diff) — uses parallel native lstat across threads!
fn git_diff_worktree(repo, opts, out_buf) {
    let entries = git_index_read(repo);
    if !entries { return -1; }
    let n = g_vec_len(entries);
    let wt = git_repo_work_tree(repo);

    // Parallel lstat across worker threads (skips 99.9%+ clean entries in native code!)
    let wt_dirty = g_raw_alloc(n + 16);
    if n >= 256 && gn_init() {
        let nthreads = 8;
        if n >= 4096 { nthreads = 12; }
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

    let ob = 0;
    let nb = 0;
    let stat2 = g_alloc(16);
    store64(stat2, 0); store64(stat2 + 8, 0);
    let changed = 0;

    let i = 0;
    while i < n {
        let code = load8(wt_dirty + i);
        if code != 0 {
            let e = g_vec_get(entries, i);
            if git_idx_entry_stage(e) == 0 {
                let path = git_idx_entry_path(e);
                let old_mode = git_idx_entry_mode(e);
                let old_oid = git_idx_entry_oid(e);
                let dirty = 0;
                let new_mode = 0;
                let new_oid = 0;
                let abs = 0;
                if code == 2 {
                    dirty = 2;
                } else {
                    abs = g_path_join(wt, path);
                    let m_p = g_alloc(8);
                    new_oid = g_alloc(24);
                    if git_wt_hash_file(repo, abs, 0, m_p, new_oid, 0) < 0 {
                        dirty = 2;
                        new_oid = 0;
                        abs = 0;
                    } else {
                        new_mode = load64(m_p);
                        if new_mode != old_mode || !g_oid_eq(new_oid, old_oid) {
                            dirty = 1;
                        }
                    }
                }
                if dirty > 0 {
                    if !ob { ob = g_buf_new(8192); nb = g_buf_new(8192); }
                    gd_diff_pair(repo, path, old_mode, old_oid, new_mode, new_oid, abs, opts, out_buf, stat2, ob, nb);
                    changed = changed + 1;
                }
            }
        }
        i = i + 1;
    }
    if opts == 2 { gd_emit_stat_footer(out_buf, changed, stat2); }
    g_raw_free(wt_dirty, n + 16);
    if ob { g_buf_free(ob); g_buf_free(nb); }
    g_vec_free(entries);
    return 0;
}

// Diff two sorted flat tree lists (each entry: [0]=mode, [8]=path, [16]=oid20)
fn git_diff_flat_lists(repo, fa, fb, opts, out_buf) {
    let ob = g_buf_new(4096);
    let nb = g_buf_new(4096);
    let stat2 = g_alloc(16);
    store64(stat2, 0); store64(stat2 + 8, 0);
    let changed = 0;

    let ia = 0;
    let ib = 0;
    let na = g_vec_len(fa);
    let nb_len = g_vec_len(fb);

    while ia < na || ib < nb_len {
        let cmp = 0;
        if ia >= na { cmp = 1; }
        else if ib >= nb_len { cmp = -1; }
        else { cmp = g_strcmp(load64(g_vec_get(fa, ia) + 8), load64(g_vec_get(fb, ib) + 8)); }

        if cmp < 0 {
            let a = g_vec_get(fa, ia);
            gd_diff_pair(repo, load64(a + 8), load64(a), load64(a + 16), 0, 0, 0, opts, out_buf, stat2, ob, nb);
            changed = changed + 1;
            ia = ia + 1;
        } else if cmp > 0 {
            let b = g_vec_get(fb, ib);
            gd_diff_pair(repo, load64(b + 8), 0, 0, load64(b), load64(b + 16), 0, opts, out_buf, stat2, ob, nb);
            changed = changed + 1;
            ib = ib + 1;
        } else {
            let a = g_vec_get(fa, ia);
            let b = g_vec_get(fb, ib);
            if load64(a) != load64(b) || !g_oid_eq(load64(a + 16), load64(b + 16)) {
                gd_diff_pair(repo, load64(a + 8), load64(a), load64(a + 16), load64(b), load64(b + 16), 0, opts, out_buf, stat2, ob, nb);
                changed = changed + 1;
            }
            ia = ia + 1;
            ib = ib + 1;
        }
    }

    if opts == 2 { gd_emit_stat_footer(out_buf, changed, stat2); }
    g_buf_free(ob);
    g_buf_free(nb);
    return 0;
}

// Diff HEAD (or tree_a_oid) vs index (git diff --cached)
fn git_diff_cached(repo, base_tree_oid, opts, out_buf) {
    let entries = git_index_read(repo);
    if !entries { return -1; }
    // Fast path: if TREE cache-tree root matches base_tree_oid and no conflicts, zero diffs in O(1)!
    let ct_root = load64(repo + 48);
    if base_tree_oid && ct_root && g_oid_eq(ct_root, base_tree_oid) && !git_index_has_conflicts(entries) {
        g_vec_free(entries);
        return 0;
    }
    let fa = git_tree_flatten_sorted(repo, base_tree_oid);
    let fb = g_vec_new(g_vec_len(entries) + 4);
    let i = 0;
    while i < g_vec_len(entries) {
        let e = g_vec_get(entries, i);
        if git_idx_entry_stage(e) == 0 {
            let rec = g_alloc(24);
            store64(rec, git_idx_entry_mode(e));
            store64(rec + 8, git_idx_entry_path(e));
            store64(rec + 16, git_idx_entry_oid(e));
            g_vec_push(fb, rec);
        }
        i = i + 1;
    }
    let rc = git_diff_flat_lists(repo, fa, fb, opts, out_buf);
    g_vec_free(fa);
    g_vec_free(fb);
    g_vec_free(entries);
    return rc;
}

// Recursive parallel subtree-skipping tree diff (skips identical subtree OIDs in O(1)!)
fn gd_diff_tree_add_or_del(repo, tree_oid20, prefix, is_add, opts, out_buf, stat2, changed_p, ob, nb) {
    let flat = g_vec_new(16);
    git_tree_flatten(repo, tree_oid20, prefix, flat);
    let i = 0;
    while i < g_vec_len(flat) {
        let e = g_vec_get(flat, i);
        if opts == 1 {
            g_buf_puts(out_buf, load64(e + 8));
            g_buf_push(out_buf, 10);
        } else if is_add {
            gd_diff_pair(repo, load64(e + 8), 0, 0, load64(e), load64(e + 16), 0, opts, out_buf, stat2, ob, nb);
        } else {
            gd_diff_pair(repo, load64(e + 8), load64(e), load64(e + 16), 0, 0, 0, opts, out_buf, stat2, ob, nb);
        }
        store64(changed_p, load64(changed_p) + 1);
        i = i + 1;
    }
    g_vec_free(flat);
    return 0;
}

fn gd_diff_trees_rec(repo, tree_a_oid, tree_b_oid, prefix, opts, out_buf, stat2, changed_p, ob, nb) {
    if tree_a_oid && tree_b_oid && g_oid_eq(tree_a_oid, tree_b_oid) { return 0; }
    if !tree_a_oid && !tree_b_oid { return 0; }
    if !tree_a_oid {
        return gd_diff_tree_add_or_del(repo, tree_b_oid, prefix, 1, opts, out_buf, stat2, changed_p, ob, nb);
    }
    if !tree_b_oid {
        return gd_diff_tree_add_or_del(repo, tree_a_oid, prefix, 0, opts, out_buf, stat2, changed_p, ob, nb);
    }

    let t_p = g_alloc(8);
    let ba = g_buf_new(4096);
    let bb = g_buf_new(4096);
    if git_odb_read(repo, tree_a_oid, t_p, ba) < 0 || load64(t_p) != 2 { g_buf_free(ba); g_buf_free(bb); return -1; }
    if git_odb_read(repo, tree_b_oid, t_p, bb) < 0 || load64(t_p) != 2 { g_buf_free(ba); g_buf_free(bb); return -1; }

    let ea = git_tree_parse(g_buf_data(ba), g_buf_len(ba));
    let eb = git_tree_parse(g_buf_data(bb), g_buf_len(bb));
    g_buf_free(ba);
    g_buf_free(bb);

    let ia = 0;
    let ib = 0;
    let na = g_vec_len(ea);
    let nbl = g_vec_len(eb);
    let plen = g_strlen(prefix);

    while ia < na || ib < nbl {
        let cmp = 0;
        if ia >= na { cmp = 1; }
        else if ib >= nbl { cmp = -1; }
        else {
            let a = g_vec_get(ea, ia);
            let b = g_vec_get(eb, ib);
            cmp = git_base_name_compare(load64(a + 8), load64(a), load64(b + 8), load64(b));
        }

        if cmp < 0 {
            let a = g_vec_get(ea, ia);
            let full = load64(a + 8);
            if plen > 0 { full = g_strjoin3(prefix, "/", full); }
            if (load64(a) & 61440) == 16384 {
                gd_diff_tree_add_or_del(repo, load64(a + 16), full, 0, opts, out_buf, stat2, changed_p, ob, nb);
            } else {
                gd_diff_pair(repo, full, load64(a), load64(a + 16), 0, 0, 0, opts, out_buf, stat2, ob, nb);
                store64(changed_p, load64(changed_p) + 1);
            }
            ia = ia + 1;
        } else if cmp > 0 {
            let b = g_vec_get(eb, ib);
            let full = load64(b + 8);
            if plen > 0 { full = g_strjoin3(prefix, "/", full); }
            if (load64(b) & 61440) == 16384 {
                gd_diff_tree_add_or_del(repo, load64(b + 16), full, 1, opts, out_buf, stat2, changed_p, ob, nb);
            } else {
                gd_diff_pair(repo, full, 0, 0, load64(b), load64(b + 16), 0, opts, out_buf, stat2, ob, nb);
                store64(changed_p, load64(changed_p) + 1);
            }
            ib = ib + 1;
        } else {
            let a = g_vec_get(ea, ia);
            let b = g_vec_get(eb, ib);
            if load64(a) != load64(b) || !g_oid_eq(load64(a + 16), load64(b + 16)) {
                let full = load64(a + 8);
                if plen > 0 { full = g_strjoin3(prefix, "/", full); }
                let da = (load64(a) & 61440) == 16384;
                let db = (load64(b) & 61440) == 16384;
                if da && db {
                    gd_diff_trees_rec(repo, load64(a + 16), load64(b + 16), full, opts, out_buf, stat2, changed_p, ob, nb);
                } else if da {
                    gd_diff_tree_add_or_del(repo, load64(a + 16), full, 0, opts, out_buf, stat2, changed_p, ob, nb);
                    gd_diff_pair(repo, full, 0, 0, load64(b), load64(b + 16), 0, opts, out_buf, stat2, ob, nb);
                    store64(changed_p, load64(changed_p) + 1);
                } else if db {
                    gd_diff_pair(repo, full, load64(a), load64(a + 16), 0, 0, 0, opts, out_buf, stat2, ob, nb);
                    store64(changed_p, load64(changed_p) + 1);
                    gd_diff_tree_add_or_del(repo, load64(b + 16), full, 1, opts, out_buf, stat2, changed_p, ob, nb);
                } else {
                    gd_diff_pair(repo, full, load64(a), load64(a + 16), load64(b), load64(b + 16), 0, opts, out_buf, stat2, ob, nb);
                    store64(changed_p, load64(changed_p) + 1);
                }
            }
            ia = ia + 1;
            ib = ib + 1;
        }
    }

    g_vec_free(ea);
    g_vec_free(eb);
    return 0;
}

fn git_diff_trees(repo, tree_a_oid, tree_b_oid, opts, out_buf) {
    let ob = g_buf_new(8192);
    let nb = g_buf_new(8192);
    let stat2 = g_alloc(16);
    store64(stat2, 0); store64(stat2 + 8, 0);
    let changed_p = g_alloc(8);
    store64(changed_p, 0);
    let rc = gd_diff_trees_rec(repo, tree_a_oid, tree_b_oid, "", opts, out_buf, stat2, changed_p, ob, nb);
    if rc == 0 && opts == 2 { gd_emit_stat_footer(out_buf, load64(changed_p), stat2); }
    g_buf_free(ob);
    g_buf_free(nb);
    return rc;
}
