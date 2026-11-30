// Fast Git ignore (.gitignore & .git/info/exclude) rule parser and matcher.

import "index.flex";

// Ignore rule record (48 bytes):
// [0]=pattern (str), [8]=base_dir (str), [16]=negated (0/1),
// [24]=flags (bit0=dir_only, bit1=anchored),
// [32]=kind (0=glob, 1=exact literal, 2=suffix *.lit, 3=prefix lit*),
// [40]=pat_len (or lit_len for suffix/prefix)

fn g_glob_match(pat, text, match_slash) {
    let pi = 0;
    let ti = 0;
    let plen = g_strlen(pat);
    let tlen = g_strlen(text);

    while pi < plen {
        let pc = load8(pat + pi);
        if pc == 42 {
            if pi + 1 < plen && load8(pat + pi + 1) == 42 {
                while pi < plen && load8(pat + pi) == 42 { pi = pi + 1; }
                if pi < plen && load8(pat + pi) == 47 {
                    let rest = pat + pi + 1;
                    if g_glob_match(rest, text + ti, match_slash) { return 1; }
                    let k = ti;
                    while k < tlen {
                        if load8(text + k) == 47 {
                            if g_glob_match(rest, text + k + 1, match_slash) { return 1; }
                        }
                        k = k + 1;
                    }
                    return 0;
                }
                if pi == plen { return 1; }
                let k = ti;
                while k <= tlen {
                    if g_glob_match(pat + pi, text + k, match_slash) { return 1; }
                    k = k + 1;
                }
                return 0;
            }
            pi = pi + 1;
            let k = ti;
            while k <= tlen {
                if g_glob_match(pat + pi, text + k, match_slash) { return 1; }
                if k < tlen && !match_slash && load8(text + k) == 47 { return 0; }
                k = k + 1;
            }
            return 0;
        } else if pc == 63 {
            if ti >= tlen { return 0; }
            if !match_slash && load8(text + ti) == 47 { return 0; }
            pi = pi + 1; ti = ti + 1;
        } else if pc == 91 {
            if ti >= tlen { return 0; }
            let tc = load8(text + ti);
            if !match_slash && tc == 47 { return 0; }
            pi = pi + 1;
            let neg = 0;
            if pi < plen && (load8(pat + pi) == 33 || load8(pat + pi) == 94) { neg = 1; pi = pi + 1; }
            let matched = 0;
            let closed = 0;
            while pi < plen && !closed {
                let c1 = load8(pat + pi);
                if c1 == 93 { closed = 1; pi = pi + 1; }
                else if pi + 2 < plen && load8(pat + pi + 1) == 45 && load8(pat + pi + 2) != 93 {
                    let c2 = load8(pat + pi + 2);
                    if tc >= c1 && tc <= c2 { matched = 1; }
                    pi = pi + 3;
                } else {
                    if tc == c1 { matched = 1; }
                    pi = pi + 1;
                }
            }
            if !closed { return 0; }
            if neg { matched = !matched; }
            if !matched { return 0; }
            ti = ti + 1;
        } else if pc == 92 && pi + 1 < plen {
            pi = pi + 1;
            if ti >= tlen || load8(text + ti) != load8(pat + pi) { return 0; }
            pi = pi + 1; ti = ti + 1;
        } else {
            if ti >= tlen || load8(text + ti) != pc { return 0; }
            pi = pi + 1; ti = ti + 1;
        }
    }
    return ti == tlen;
}

fn gig_classify(pat, plen) {
    let stars = 0;
    let first_star = -1;
    let special = 0;
    let i = 0;
    while i < plen {
        let c = load8(pat + i);
        if c == 42 {
            if first_star < 0 { first_star = i; }
            stars = stars + 1;
        } else if c == 63 || c == 91 || c == 92 {
            special = 1;
        }
        i = i + 1;
    }
    if special { return 0; }
    if stars == 0 { return 1; } // exact literal
    if stars == 1 && first_star == 0 { return 2; } // *.suffix
    if stars == 1 && first_star == plen - 1 { return 3; } // prefix*
    return 0;
}

fn git_ignore_add_file(rules, file_path, base_dir) {
    let fd = syscall(2, file_path, 0, 0, 0, 0, 0);
    if fd < 0 { return 0; }
    syscall(3, fd, 0, 0, 0, 0, 0);
    let buf = g_buf_new(2048);
    if g_read_file(file_path, buf) < 0 {
        g_buf_free(buf);
        return 0;
    }
    let data = g_buf_data(buf);
    let len = g_buf_len(buf);
    let base_dup = g_strdup(base_dir);
    let pos = 0;
    while pos < len {
        let s0 = pos;
        while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
        let e0 = pos;
        if pos < len { pos = pos + 1; }
        if e0 > s0 && load8(data + e0 - 1) == 13 { e0 = e0 - 1; }
        while e0 > s0 && load8(data + e0 - 1) == 32 && !(e0 - 2 >= s0 && load8(data + e0 - 2) == 92) {
            e0 = e0 - 1;
        }
        let plen = e0 - s0;
        if plen > 0 && load8(data + s0) != 35 {
            let neg = 0;
            if load8(data + s0) == 33 { neg = 1; s0 = s0 + 1; plen = plen - 1; }
            let dir_only = 0;
            if plen > 0 && load8(data + s0 + plen - 1) == 47 { dir_only = 1; plen = plen - 1; }
            let anchored = 0;
            let k = 0;
            while k < plen {
                if load8(data + s0 + k) == 47 { anchored = 1; }
                k = k + 1;
            }
            if plen > 0 && load8(data + s0) == 47 {
                anchored = 1;
                s0 = s0 + 1;
                plen = plen - 1;
            }
            if plen > 0 {
                let pat = g_strndup(data + s0, plen);
                let kind = gig_classify(pat, plen);
                let rec = g_alloc(48);
                store64(rec, pat);
                store64(rec + 8, base_dup);
                store64(rec + 16, neg);
                store64(rec + 24, dir_only | (anchored << 1));
                store64(rec + 32, kind);
                store64(rec + 40, plen);
                g_vec_push(rules, rec);
            }
        }
    }
    g_buf_free(buf);
    return 0;
}

fn git_ignore_load(repo) {
    let rules = g_vec_new(32);
    let excl = g_path_join(git_repo_git_dir(repo), "info/exclude");
    git_ignore_add_file(rules, excl, "");
    let wt = git_repo_work_tree(repo);
    if wt {
        let root_gi = g_path_join(wt, ".gitignore");
        git_ignore_add_file(rules, root_gi, "");
    }
    return rules;
}

fn gig_match_fast(r, text, tlen) {
    let kind = load64(r + 32);
    let pat = load64(r);
    let plen = load64(r + 40);
    if kind == 1 {
        return tlen == plen && g_memcmp(text, pat, plen) == 0;
    }
    if kind == 2 {
        // *.suffix (pat+1 of len plen-1)
        let slen = plen - 1;
        return tlen >= slen && g_memcmp(text + tlen - slen, pat + 1, slen) == 0;
    }
    if kind == 3 {
        // prefix* (pat of len plen-1)
        let prlen = plen - 1;
        return tlen >= prlen && g_memcmp(text, pat, prlen) == 0;
    }
    return g_glob_match(pat, text, 0);
}

fn git_ignore_is_ignored(rules, rel_path, is_dir) {
    if load8(rel_path) == 46 && load8(rel_path + 1) == 103 && load8(rel_path + 2) == 105 && load8(rel_path + 3) == 116 {
        let c4 = load8(rel_path + 4);
        if c4 == 0 || c4 == 47 { return 1; }
    }
    let n = g_vec_len(rules);
    if n == 0 { return 0; }

    let rlen = g_strlen(rel_path);
    // Compute basename pointer & length once without allocating!
    let bpos = rlen;
    while bpos > 0 && load8(rel_path + bpos - 1) != 47 { bpos = bpos - 1; }
    let bname = rel_path + bpos;
    let blen = rlen - bpos;

    let ignored = 0;
    let i = 0;
    while i < n {
        let r = g_vec_get(rules, i);
        let flags = load64(r + 24);
        let dir_only = flags & 1;
        if !dir_only || is_dir {
            let base = load64(r + 8);
            let sub = rel_path;
            let sub_len = rlen;
            let in_scope = 1;
            if load8(base) != 0 {
                let dlen = g_strlen(base);
                if rlen > dlen && g_memcmp(rel_path, base, dlen) == 0 && load8(rel_path + dlen) == 47 {
                    sub = rel_path + dlen + 1;
                    sub_len = rlen - dlen - 1;
                } else {
                    in_scope = 0;
                }
            }
            if in_scope {
                let anchored = (flags >> 1) & 1;
                let hit = 0;
                if anchored {
                    hit = gig_match_fast(r, sub, sub_len);
                } else {
                    if gig_match_fast(r, bname, blen) { hit = 1; }
                    else if bname != sub && load64(r + 32) == 0 && g_glob_match(load64(r), sub, 0) { hit = 1; }
                }
                if hit {
                    if load64(r + 16) { ignored = 0; } else { ignored = 1; }
                }
            }
        }
        i = i + 1;
    }
    return ignored;
}
