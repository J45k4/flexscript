// Repository discovery, initialization, refs (loose + packed-refs), HEAD,
// reflog, and user identity resolution.

import "config.flex";

// Repository struct (64 bytes):
// [0]  = git_dir
// [8]  = work_tree (0 if bare)
// [16] = is_bare (0 or 1)
// [24] = packs (g_vec of open pack descriptors, lazily populated)
// [32] = packs_loaded (0 or 1)
// [40] = odb_dir (<git_dir>/objects)
// [48] = reserved
// [56] = reserved

fn git_repo_git_dir(repo) { return load64(repo); }
fn git_repo_work_tree(repo) { return load64(repo + 8); }
fn git_repo_is_bare(repo) { return load64(repo + 16); }
fn git_repo_odb_dir(repo) { return load64(repo + 40); }

fn gr_is_git_dir(dir) {
    let head = g_path_join(dir, "HEAD");
    let objs = g_path_join(dir, "objects");
    let refs = g_path_join(dir, "refs");
    return g_exists(head) && g_is_dir(objs) && g_is_dir(refs);
}

fn gr_make_repo(git_dir, work_tree, is_bare) {
    let r = g_alloc(64);
    store64(r, g_strip_trailing_slash(git_dir));
    if work_tree { store64(r + 8, g_strip_trailing_slash(work_tree)); }
    else { store64(r + 8, 0); }
    store64(r + 16, is_bare);
    store64(r + 24, 0);
    store64(r + 32, 0);
    store64(r + 40, g_path_join(load64(r), "objects"));
    store64(r + 48, 0);
    store64(r + 56, 0);
    return r;
}

fn git_repo_open(start_dir) {
    let env_gd = g_getenv("GIT_DIR");
    if env_gd && g_strlen(env_gd) > 0 {
        let env_wt = g_getenv("GIT_WORK_TREE");
        if !env_wt && !gr_is_git_dir(env_gd) {
            return 0;
        }
        let bare = 0;
        if !env_wt {
            let bcfg = git_config_get_file(g_path_join(env_gd, "config"), "core", 0, "bare");
            if bcfg && g_strcaseeq(bcfg, "true") { bare = 1; }
            else { env_wt = g_getcwd(); }
        }
        return gr_make_repo(env_gd, env_wt, bare);
    }

    let dir = start_dir;
    if !dir { dir = g_getcwd(); }
    if !dir { return 0; }
    dir = g_strip_trailing_slash(dir);

    while 1 {
        let dotgit = g_path_join(dir, ".git");
        if g_is_dir(dotgit) && gr_is_git_dir(dotgit) {
            return gr_make_repo(dotgit, dir, 0);
        }
        if g_is_file(dotgit) {
            // Worktree or submodule .git file: "gitdir: <path>"
            let buf = g_buf_new(256);
            if g_read_file(dotgit, buf) == 0 {
                let s = g_trim_space(g_buf_to_str(buf));
                g_buf_free(buf);
                if g_starts_with(s, "gitdir:") {
                    let gd = g_trim_space(s + 7);
                    if load8(gd) != 47 { gd = g_path_join(dir, gd); }
                    if gr_is_git_dir(gd) {
                        return gr_make_repo(gd, dir, 0);
                    }
                }
            } else {
                g_buf_free(buf);
            }
        }
        if gr_is_git_dir(dir) {
            return gr_make_repo(dir, 0, 1);
        }
        if g_streq(dir, "/") || g_streq(dir, ".") { return 0; }
        let parent = g_path_dirname(dir);
        if g_streq(parent, dir) { return 0; }
        dir = parent;
    }
    return 0;
}

fn git_repo_init(target_dir, is_bare, default_branch) {
    if !target_dir || g_strlen(target_dir) == 0 { target_dir = "."; }
    if !default_branch || g_strlen(default_branch) == 0 {
        let cfg_b = git_config_get(0, "init", 0, "defaultbranch");
        if cfg_b && g_strlen(cfg_b) > 0 { default_branch = cfg_b; }
        else { default_branch = "master"; }
    }
    if g_mkdir_p(target_dir, 493) < 0 {
        return g_set_err("cannot create repository directory");
    }
    let gd = target_dir;
    let wt = 0;
    if !is_bare {
        gd = g_path_join(target_dir, ".git");
        wt = target_dir;
    }
    if g_mkdir_p(gd, 493) < 0 { return g_set_err("cannot create .git directory"); }
    g_mkdir_p(g_path_join(gd, "objects/info"), 493);
    g_mkdir_p(g_path_join(gd, "objects/pack"), 493);
    g_mkdir_p(g_path_join(gd, "refs/heads"), 493);
    g_mkdir_p(g_path_join(gd, "refs/tags"), 493);
    g_mkdir_p(g_path_join(gd, "info"), 493);
    g_mkdir_p(g_path_join(gd, "hooks"), 493);

    let head_path = g_path_join(gd, "HEAD");
    if !g_exists(head_path) {
        let htxt = g_strjoin3("ref: refs/heads/", default_branch, "\n");
        if g_write_file(head_path, htxt, g_strlen(htxt), 420) < 0 {
            return g_set_err("cannot write HEAD");
        }
    }

    let cfg_path = g_path_join(gd, "config");
    if !g_exists(cfg_path) {
        let cfg = "[core]\n\trepositoryformatversion = 0\n\tfilemode = true\n\tbare = false\n\tlogallrefupdates = true\n";
        if is_bare {
            cfg = "[core]\n\trepositoryformatversion = 0\n\tfilemode = true\n\tbare = true\n";
        }
        if g_write_file(cfg_path, cfg, g_strlen(cfg), 420) < 0 {
            return g_set_err("cannot write config");
        }
    }

    let excl_path = g_path_join(gd, "info/exclude");
    if !g_exists(excl_path) {
        let ex = "# git ls-files --others --exclude-from=.git/info/exclude\n";
        g_write_file(excl_path, ex, g_strlen(ex), 420);
    }

    let desc_path = g_path_join(gd, "description");
    if !g_exists(desc_path) {
        let desc = "Unnamed repository; edit this file 'description' to name the repository.\n";
        g_write_file(desc_path, desc, g_strlen(desc), 420);
    }

    return gr_make_repo(gd, wt, is_bare);
}

// ---- Ref Reading (Loose + Packed-Refs) ----

fn gr_read_packed_ref(repo, refname) {
    let pr_path = g_path_join(git_repo_git_dir(repo), "packed-refs");
    let buf = g_buf_new(4096);
    if g_read_file(pr_path, buf) < 0 {
        g_buf_free(buf);
        return 0;
    }
    let data = g_buf_data(buf);
    let len = g_buf_len(buf);
    let pos = 0;
    let found = 0;
    while pos < len && !found {
        let start = pos;
        while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
        let end = pos;
        if pos < len { pos = pos + 1; }
        if end > start && load8(data + end - 1) == 13 { end = end - 1; }
        if end - start > 41 && load8(data + start) != 35 && load8(data + start) != 94 && load8(data + start + 40) == 32 {
            let rlen = end - (start + 41);
            if rlen == g_strlen(refname) && g_memcmp(data + start + 41, refname, rlen) == 0 {
                found = g_strndup(data + start, 40);
            }
        }
    }
    g_buf_free(buf);
    return found;
}

fn git_ref_read_raw(repo, refname) {
    let p = g_path_join(git_repo_git_dir(repo), refname);
    let buf = g_buf_new(128);
    if g_read_file(p, buf) == 0 {
        let s = g_trim_space(g_buf_to_str(buf));
        g_buf_free(buf);
        if g_strlen(s) > 0 { return s; }
        return 0;
    }
    g_buf_free(buf);
    return gr_read_packed_ref(repo, refname);
}

fn git_ref_resolve(repo, refname, out20) {
    let cur = refname;
    let depth = 0;
    while depth < 16 {
        let raw = git_ref_read_raw(repo, cur);
        if !raw { return 0; }
        if g_starts_with(raw, "ref:") {
            cur = g_trim_space(raw + 4);
            depth = depth + 1;
        } else {
            if g_strlen(raw) >= 40 && g_hex_to_oid(raw, out20) {
                return 1;
            }
            return 0;
        }
    }
    return 0;
}

fn git_head_symref(repo) {
    let raw = git_ref_read_raw(repo, "HEAD");
    if !raw { return 0; }
    if g_starts_with(raw, "ref:") {
        return g_trim_space(raw + 4);
    }
    return 0;
}

fn git_head_resolve(repo, out20) {
    return git_ref_resolve(repo, "HEAD", out20);
}

// ---- User Identity & Reflog ----

fn git_user_name(repo) {
    let v = g_getenv("GIT_AUTHOR_NAME");
    if v && g_strlen(v) > 0 { return v; }
    v = git_config_get(git_repo_git_dir(repo), "user", 0, "name");
    if v && g_strlen(v) > 0 { return v; }
    v = g_getenv("USER");
    if v && g_strlen(v) > 0 { return v; }
    return "FlexGit User";
}

fn git_user_email(repo) {
    let v = g_getenv("GIT_AUTHOR_EMAIL");
    if v && g_strlen(v) > 0 { return v; }
    v = git_config_get(git_repo_git_dir(repo), "user", 0, "email");
    if v && g_strlen(v) > 0 { return v; }
    v = g_getenv("EMAIL");
    if v && g_strlen(v) > 0 { return v; }
    return "flexgit@localhost";
}

fn git_committer_name(repo) {
    let v = g_getenv("GIT_COMMITTER_NAME");
    if v && g_strlen(v) > 0 { return v; }
    return git_user_name(repo);
}

fn git_committer_email(repo) {
    let v = g_getenv("GIT_COMMITTER_EMAIL");
    if v && g_strlen(v) > 0 { return v; }
    return git_user_email(repo);
}

// Formats "<name> <<email>> <timestamp> <tz>"
fn git_format_ident(name, email, ts, tz) {
    if !tz || g_strlen(tz) == 0 { tz = "+0000"; }
    let b = g_buf_new(128);
    g_buf_puts(b, name);
    g_buf_puts(b, " <");
    g_buf_puts(b, email);
    g_buf_puts(b, "> ");
    g_buf_put_i64(b, ts);
    g_buf_puts(b, " ");
    g_buf_puts(b, tz);
    let s = g_buf_to_str(b);
    g_buf_free(b);
    return s;
}

fn git_reflog_append(repo, refname, old20, new20, msg) {
    let log_path = g_path_join(g_path_join(git_repo_git_dir(repo), "logs"), refname);
    g_mkdir_p(g_path_dirname(log_path), 493);
    let old_h = g_alloc(48);
    let new_h = g_alloc(48);
    if old20 { g_oid_to_hex(old20, old_h); }
    else { g_memset(old_h, 48, 40); store8(old_h + 40, 0); }
    g_oid_to_hex(new20, new_h);
    let ident = git_format_ident(git_committer_name(repo), git_committer_email(repo), g_now_sec(), "+0000");
    let b = g_buf_new(256);
    g_buf_puts(b, old_h);
    g_buf_puts(b, " ");
    g_buf_puts(b, new_h);
    g_buf_puts(b, " ");
    g_buf_puts(b, ident);
    if msg && g_strlen(msg) > 0 {
        g_buf_puts(b, "\t");
        g_buf_puts(b, msg);
    }
    g_buf_puts(b, "\n");
    g_append_file(log_path, g_buf_data(b), g_buf_len(b), 420);
    g_buf_free(b);
    return 0;
}

fn git_ref_update(repo, refname, new20, msg) {
    let old20 = g_alloc(24);
    let has_old = git_ref_resolve(repo, refname, old20);
    let p = g_path_join(git_repo_git_dir(repo), refname);
    g_mkdir_p(g_path_dirname(p), 493);
    let hex = g_alloc(48);
    g_oid_to_hex(new20, hex);
    store8(hex + 40, 10);
    store8(hex + 41, 0);
    if g_write_file_atomic(p, hex, 41, 420) < 0 {
        return g_set_err("cannot update ref");
    }
    if !git_repo_is_bare(repo) {
        if has_old { git_reflog_append(repo, refname, old20, new20, msg); }
        else { git_reflog_append(repo, refname, 0, new20, msg); }
    }
    return 0;
}

fn git_ref_update_sym(repo, refname, target_ref) {
    let p = g_path_join(git_repo_git_dir(repo), refname);
    g_mkdir_p(g_path_dirname(p), 493);
    let content = g_strjoin3("ref: ", target_ref, "\n");
    if g_write_file_atomic(p, content, g_strlen(content), 420) < 0 {
        return g_set_err("cannot update symbolic ref");
    }
    return 0;
}

fn git_ref_delete(repo, refname) {
    let p = g_path_join(git_repo_git_dir(repo), refname);
    let removed = 0;
    if g_exists(p) {
        if g_unlink(p) == 0 { removed = 1; }
    }
    // Also remove from packed-refs if present
    let pr_path = g_path_join(git_repo_git_dir(repo), "packed-refs");
    let buf = g_buf_new(4096);
    if g_read_file(pr_path, buf) == 0 {
        let data = g_buf_data(buf);
        let len = g_buf_len(buf);
        let out = g_buf_new(len + 64);
        let pos = 0;
        let changed = 0;
        let skip_peel = 0;
        while pos < len {
            let start = pos;
            while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
            let end = pos;
            if pos < len { pos = pos + 1; }
            let lend = end;
            if lend > start && load8(data + lend - 1) == 13 { lend = lend - 1; }
            if skip_peel && lend > start && load8(data + start) == 94 {
                skip_peel = 0;
            } else {
                skip_peel = 0;
                if lend - start > 41 && load8(data + start) != 35 && load8(data + start) != 94 && load8(data + start + 40) == 32
                    && (lend - (start + 41)) == g_strlen(refname)
                    && g_memcmp(data + start + 41, refname, lend - (start + 41)) == 0 {
                    changed = 1;
                    removed = 1;
                    skip_peel = 1;
                } else {
                    g_buf_append(out, data + start, pos - start);
                }
            }
        }
        if changed {
            g_write_file_atomic(pr_path, g_buf_data(out), g_buf_len(out), 420);
        }
        g_buf_free(out);
    }
    g_buf_free(buf);
    if !removed { return g_set_err("ref not found"); }
    return 0;
}

// ---- Ref Listing ----
// Each ref item (16 bytes): [0]=refname (str), [8]=oid20 (20-byte raw ptr)

fn gr_walk_loose_refs(repo, abs_dir, rel_prefix, out_vec) {
    let entries = g_listdir(abs_dir);
    if !entries { return 0; }
    let i = 0;
    let n = g_vec_len(entries);
    while i < n {
        let ent = g_vec_get(entries, i);
        let name = load64(ent);
        let full = g_path_join(abs_dir, name);
        let rname = g_path_join(rel_prefix, name);
        if g_is_lstat_dir(full) {
            gr_walk_loose_refs(repo, full, rname, out_vec);
        } else {
            let oid = g_alloc(24);
            if git_ref_resolve(repo, rname, oid) {
                let rec = g_alloc(16);
                store64(rec, rname);
                store64(rec + 8, oid);
                g_vec_push(out_vec, rec);
            }
        }
        i = i + 1;
    }
    g_vec_free(entries);
    return 0;
}

fn gr_sort_refs_range(items, lo, hi, tmp) {
    if hi - lo <= 1 { return 0; }
    let mid = lo + (hi - lo) / 2;
    gr_sort_refs_range(items, lo, mid, tmp);
    gr_sort_refs_range(items, mid, hi, tmp);
    let i = lo;
    let j = mid;
    let k = lo;
    while i < mid && j < hi {
        let a = load64(items + i * 8);
        let b = load64(items + j * 8);
        if g_strcmp(load64(a), load64(b)) <= 0 {
            store64(tmp + k * 8, a);
            i = i + 1;
        } else {
            store64(tmp + k * 8, b);
            j = j + 1;
        }
        k = k + 1;
    }
    while i < mid { store64(tmp + k * 8, load64(items + i * 8)); i = i + 1; k = k + 1; }
    while j < hi { store64(tmp + k * 8, load64(items + j * 8)); j = j + 1; k = k + 1; }
    g_memcpy(items + lo * 8, tmp + lo * 8, (hi - lo) * 8);
    return 0;
}

fn git_refs_list(repo, prefix) {
    if !prefix { prefix = ""; }
    let all = g_vec_new(32);
    let refs_dir = g_path_join(git_repo_git_dir(repo), "refs");
    gr_walk_loose_refs(repo, refs_dir, "refs", all);

    // Merge packed-refs (loose refs take precedence)
    let pr_path = g_path_join(git_repo_git_dir(repo), "packed-refs");
    let buf = g_buf_new(4096);
    if g_read_file(pr_path, buf) == 0 {
        let data = g_buf_data(buf);
        let len = g_buf_len(buf);
        let pos = 0;
        while pos < len {
            let start = pos;
            while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
            let end = pos;
            if pos < len { pos = pos + 1; }
            if end > start && load8(data + end - 1) == 13 { end = end - 1; }
            if end - start > 41 && load8(data + start) != 35 && load8(data + start) != 94 && load8(data + start + 40) == 32 {
                let rname = g_strndup(data + start + 41, end - (start + 41));
                let dup = 0;
                let k = 0;
                while k < g_vec_len(all) {
                    if g_streq(load64(g_vec_get(all, k)), rname) { dup = 1; }
                    k = k + 1;
                }
                if !dup {
                    let oid = g_alloc(24);
                    if g_hex_to_oid(data + start, oid) {
                        let rec = g_alloc(16);
                        store64(rec, rname);
                        store64(rec + 8, oid);
                        g_vec_push(all, rec);
                    }
                }
            }
        }
    }
    g_buf_free(buf);

    let filtered = g_vec_new(32);
    let i = 0;
    while i < g_vec_len(all) {
        let rec = g_vec_get(all, i);
        if g_starts_with(load64(rec), prefix) {
            g_vec_push(filtered, rec);
        }
        i = i + 1;
    }
    g_vec_free(all);

    let n = g_vec_len(filtered);
    if n > 1 {
        let tmp = g_raw_alloc(n * 8);
        if tmp {
            gr_sort_refs_range(load64(filtered), 0, n, tmp);
            g_raw_free(tmp, n * 8);
        }
    }
    return filtered;
}
