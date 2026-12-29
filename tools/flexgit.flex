// flexgit: Native Flexscript Git CLI client.
// Supports porcelain and plumbing commands, packfiles, 3-way merge,
// local repositories, SSH and Smart HTTP(S) remotes.

import "../libs/git.flex";
import "../libs/git/security-key.flex";

fn cli_die(msg) {
    g_eprint("fatal: ");
    g_eprintln(msg);
    return 128;
}

fn cli_open_repo() {
    let repo = git_repo_open(0);
    if !repo {
        g_eprintln("fatal: not a git repository (or any of the parent directories): .git");
        return 0;
    }
    return repo;
}

fn cli_usage() {
    g_println("usage: flexgit [-C <path>] [--version] [--help] <command> [<args>]");
    g_println("");
    g_println("Porcelain commands:");
    g_println("  init, clone, status, add, rm, restore, commit, log, diff, show,");
    g_println("  branch, checkout, switch, reset, merge, tag, config, remote,");
    g_println("  ls-remote, fetch, pull, push, verify-commit");
    g_println("");
    g_println("SSH remotes use ssh://[user@]host[:port]/path or [user@]host:path");
    g_println("  Preconfigure known_hosts and an identity in ~/.ssh/config.");
    g_println("  Set FLEXGIT_SSH_AUTH=agent to select a local agent explicitly.");
    g_println("");
    g_println("Security keys:");
    g_println("  commit or commit-tree -S <ssh:git identity> (also --sign-key)");
    g_println("  verify-commit --key <trusted public key> [--require-uv] <revision>");
    g_println("");
    g_println("Plumbing commands:");
    g_println("  hash-object, cat-file, ls-tree, ls-files, write-tree, commit-tree,");
    g_println("  rev-parse, rev-list, merge-base, index-pack, update-ref, symbolic-ref");
    return 0;
}

// ---- Porcelain Commands ----

fn cmd_init(argc, argv, i) {
    let bare = 0;
    let branch = 0;
    let target = ".";
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--bare") { bare = 1; }
        else if (g_streq(a, "-b") || g_streq(a, "--initial-branch")) && i + 1 < argc {
            i = i + 1; branch = load64(argv + i * 8);
        } else if g_starts_with(a, "--initial-branch=") {
            branch = a + 17;
        } else {
            target = a;
        }
        i = i + 1;
    }
    let repo = git_repo_init(target, bare, branch);
    if !repo { return cli_die(g_get_err()); }
    if bare { g_print("Initialized empty Git repository in "); }
    else { g_print("Initialized empty Git repository in "); }
    g_println(git_repo_git_dir(repo));
    return 0;
}

fn cmd_status(argc, argv, i) {
    let short_fmt = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "-s") || g_streq(a, "--short") || g_streq(a, "--porcelain") { short_fmt = 1; }
        i = i + 1;
    }
    let repo = cli_open_repo();
    if !repo { return 128; }
    let items = git_wt_status(repo);
    if !items { return cli_die(g_get_err()); }

    if short_fmt {
        let out = g_buf_new(g_vec_len(items) * 48 + 64);
        let k = 0;
        while k < g_vec_len(items) {
            let it = g_vec_get(items, k);
            g_buf_push(out, load64(it + 8));
            g_buf_push(out, load64(it + 16));
            g_buf_push(out, 32);
            g_buf_puts(out, load64(it));
            g_buf_push(out, 10);
            k = k + 1;
        }
        if g_buf_len(out) > 0 { g_write_all(1, g_buf_data(out), g_buf_len(out)); }
        g_buf_free(out);
        g_vec_free(items);
        return 0;
    }

    let sym = git_head_symref(repo);
    if sym && g_starts_with(sym, "refs/heads/") {
        g_print("On branch ");
        g_println(sym + 11);
    } else {
        let hoid = g_alloc(24);
        if git_head_resolve(repo, hoid) {
            g_print("HEAD detached at ");
            g_println(g_strndup(g_oid_hex_alloc(hoid), 7));
        } else {
            g_println("On branch (unborn)");
        }
    }

    let head_oid = g_alloc(24);
    if !git_head_resolve(repo, head_oid) {
        g_println("\nNo commits yet");
    }

    let has_staged = 0;
    let has_unmerged = 0;
    let has_unstaged = 0;
    let has_untracked = 0;
    let k = 0;
    while k < g_vec_len(items) {
        let it = g_vec_get(items, k);
        let sc = load64(it + 8);
        let wc = load64(it + 16);
        if sc == 85 { has_unmerged = 1; }
        else if sc == 63 { has_untracked = 1; }
        else {
            if sc != 32 { has_staged = 1; }
            if wc != 32 { has_unstaged = 1; }
        }
        k = k + 1;
    }

    if has_staged {
        g_println("\nChanges to be committed:");
        k = 0;
        while k < g_vec_len(items) {
            let it = g_vec_get(items, k);
            let sc = load64(it + 8);
            if sc == 65 { g_print("\tnew file:   "); g_println(load64(it)); }
            else if sc == 77 { g_print("\tmodified:   "); g_println(load64(it)); }
            else if sc == 68 { g_print("\tdeleted:    "); g_println(load64(it)); }
            k = k + 1;
        }
    }
    if has_unmerged {
        g_println("\nUnmerged paths:");
        k = 0;
        while k < g_vec_len(items) {
            let it = g_vec_get(items, k);
            if load64(it + 8) == 85 { g_print("\tboth modified: "); g_println(load64(it)); }
            k = k + 1;
        }
    }
    if has_unstaged {
        g_println("\nChanges not staged for commit:");
        k = 0;
        while k < g_vec_len(items) {
            let it = g_vec_get(items, k);
            let sc = load64(it + 8);
            let wc = load64(it + 16);
            if sc != 85 && sc != 63 {
                if wc == 77 { g_print("\tmodified:   "); g_println(load64(it)); }
                else if wc == 68 { g_print("\tdeleted:    "); g_println(load64(it)); }
            }
            k = k + 1;
        }
    }
    if has_untracked {
        g_println("\nUntracked files:");
        k = 0;
        while k < g_vec_len(items) {
            let it = g_vec_get(items, k);
            if load64(it + 8) == 63 { g_print("\t"); g_println(load64(it)); }
            k = k + 1;
        }
    }
    if !has_staged && !has_unmerged && !has_unstaged && !has_untracked {
        g_println("nothing to commit, working tree clean");
    }
    g_vec_free(items);
    return 0;
}

fn cmd_add(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let entries = git_index_read(repo);
    if !entries { return cli_die(g_get_err()); }

    let add_all = 0;
    let paths = g_vec_new(16);
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "-A") || g_streq(a, "--all") { add_all = 1; }
        else if !g_streq(a, "--") { g_vec_push(paths, a); }
        i = i + 1;
    }
    if add_all && g_vec_len(paths) == 0 {
        g_vec_push(paths, git_repo_work_tree(repo));
    }
    if g_vec_len(paths) == 0 {
        g_vec_free(paths);
        g_vec_free(entries);
        return cli_die("nothing specified, nothing added");
    }
    let k = 0;
    while k < g_vec_len(paths) {
        if git_wt_add_path(repo, entries, g_vec_get(paths, k), 1) < 0 {
            g_vec_free(paths);
            g_vec_free(entries);
            return cli_die(g_get_err());
        }
        k = k + 1;
    }
    let rc = git_index_write(repo, entries);
    g_vec_free(paths);
    g_vec_free(entries);
    if rc < 0 { return cli_die(g_get_err()); }
    return 0;
}

fn cmd_rm(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let cached = 0;
    let paths = g_vec_new(16);
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--cached") { cached = 1; }
        else if g_streq(a, "-r") || g_streq(a, "-f") || g_streq(a, "--") { }
        else { g_vec_push(paths, a); }
        i = i + 1;
    }
    if g_vec_len(paths) == 0 { g_vec_free(paths); return cli_die("rm requires a path"); }
    let entries = git_index_read(repo);
    if !entries { g_vec_free(paths); return cli_die(g_get_err()); }
    let k = 0;
    while k < g_vec_len(paths) {
        if git_wt_rm(repo, entries, g_vec_get(paths, k), cached) < 0 {
            g_vec_free(paths); g_vec_free(entries);
            return cli_die(g_get_err());
        }
        k = k + 1;
    }
    let rc = git_index_write(repo, entries);
    g_vec_free(paths); g_vec_free(entries);
    if rc < 0 { return cli_die(g_get_err()); }
    return 0;
}

// Use only an explicitly selected credential. In particular, do not let
// repository config choose a device, identity, or helper program.
fn cli_sign_separate(a) { return g_streq(a, "-S") || g_streq(a, "--sign-key"); }
fn cli_sign_path(a, argc, argv, i) {
    let path = 0;
    if cli_sign_separate(a) {
        if i + 1 >= argc { return 0; }
        path = load64(argv + (i + 1) * 8);
    } else if g_starts_with(a, "-S") { path = a + 2; }
    else if g_starts_with(a, "--sign-key=") { path = a + 11; }
    if !path || !load8(path) || load8(path) == 45 { return 0; }
    return path;
}

fn cli_sign_open(path, ctx) {
    let key = ssh_sk_load(path, 0, 0);
    if !fsg_key(key) {
        ssh_sk_free(key);
        return g_set_err("expected a readable, unencrypted ssh:git identity");
    }
    let dev = fgit_device();
    if !dev {
        ssh_sk_free(key);
        return g_set_err("connect exactly one accessible USB FIDO2 authenticator");
    }
    store64(ctx, dev); store64(ctx + 8, key);
    return 0;
}

fn cli_sign_close(ctx) {
    fido_close(load64(ctx));
    return ssh_sk_free(load64(ctx + 8));
}

fn cmd_verify_commit(argc, argv, i) {
    let path = 0;
    let rev = 0;
    let uv = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--key") && !path && i + 1 < argc {
            i = i + 1; path = load64(argv + i * 8);
        } else if g_streq(a, "--require-uv") { uv = 1; }
        else if !rev && load8(a) != 45 { rev = a; }
        else { return cli_die("verify-commit expects --key FILE [--require-uv] REV"); }
        i = i + 1;
    }
    if !path || !rev { return cli_die("verify-commit expects --key FILE [--require-uv] REV"); }
    let pub = g_alloc(384);
    let n = gsk_public_file(path, pub);
    if n < 1 { return cli_die("expected one trusted OpenSSH security-key public line"); }
    let repo = cli_open_repo();
    if !repo { return 128; }
    let oid = g_alloc(24);
    if git_rev_parse(repo, rev, oid) < 0 { return cli_die(g_get_err()); }
    if !git_verify_commit_sk(repo, oid, pub, n, uv) {
        return cli_die("commit signature missing, invalid, or rejected by policy");
    }
    g_println(g_oid_hex_alloc(oid));
    return 0;
}

fn cmd_commit(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let msg = 0;
    let allow_empty = 0;
    let amend = 0;
    let stage_all = 0;
    let identity = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if (g_streq(a, "-m") || g_streq(a, "--message")) && i + 1 < argc {
            i = i + 1;
            let part = load64(argv + i * 8);
            if !msg { msg = part; } else { msg = g_strjoin3(msg, "\n\n", part); }
        } else if g_streq(a, "--allow-empty") { allow_empty = 1; }
        else if g_streq(a, "--amend") { amend = 1; }
        else if g_streq(a, "-a") || g_streq(a, "--all") { stage_all = 1; }
        else if g_streq(a, "-am") && i + 1 < argc {
            stage_all = 1; i = i + 1; msg = load64(argv + i * 8);
        } else {
            if identity { return cli_die("duplicate signing key or unsupported commit argument"); }
            identity = cli_sign_path(a, argc, argv, i);
            if !identity { return cli_die("unsupported commit argument or missing signing key"); }
            if cli_sign_separate(a) { i = i + 1; }
        }
        i = i + 1;
    }

    if !msg {
        // Check .git/MERGE_MSG
        let mp = g_path_join(git_repo_git_dir(repo), "MERGE_MSG");
        let mb = g_buf_new(256);
        if g_read_file(mp, mb) == 0 && g_buf_len(mb) > 0 {
            msg = g_buf_to_str(mb);
        }
        g_buf_free(mb);
    }
    if !msg { return cli_die("commit requires -m <message>"); }

    if stage_all {
        // Stage modified/deleted tracked files
        let entries = git_index_read(repo);
        if !entries { return cli_die(g_get_err()); }
        let wt = git_repo_work_tree(repo);
        let to_del = g_vec_new(8);
        let k = 0;
        while k < g_vec_len(entries) {
            let e = g_vec_get(entries, k);
            let rel = git_idx_entry_path(e);
            let d = git_wt_entry_dirty(repo, e);
            if d == 2 { g_vec_push(to_del, rel); }
            else if d == 1 { gw_stage_one_file(repo, entries, rel); }
            k = k + 1;
        }
        k = 0;
        while k < g_vec_len(to_del) { git_index_remove_path(entries, g_vec_get(to_del, k)); k = k + 1; }
        git_index_write(repo, entries);
        g_vec_free(to_del);
        g_vec_free(entries);
    }

    let coid = g_alloc(24);
    let rc = -1;
    if identity {
        let ctx = g_alloc(16);
        if cli_sign_open(identity, ctx) < 0 { return cli_die(g_get_err()); }
        rc = git_commit_staged_sk(repo, msg, allow_empty, amend, coid, load64(ctx), load64(ctx + 8));
        cli_sign_close(ctx);
    } else { rc = git_commit_staged(repo, msg, allow_empty, amend, coid); }
    if rc < 0 { return cli_die(g_get_err()); }
    let sym = git_head_symref(repo);
    let bname = "detached HEAD";
    if sym && g_starts_with(sym, "refs/heads/") { bname = sym + 11; }
    let first = msg;
    let nl = g_strchr(msg, 10);
    if nl { first = g_strndup(msg, nl - msg); }
    g_print("["); g_print(bname); g_print(" ");
    g_print(g_strndup(g_oid_hex_alloc(coid), 7));
    g_print("] "); g_println(first);
    return 0;
}

fn cmd_log(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let oneline = 0;
    let max_n = 0;
    let rev = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--oneline") { oneline = 1; }
        else if g_streq(a, "-n") && i + 1 < argc {
            i = i + 1; max_n = g_str_to_i64(load64(argv + i * 8));
        } else if load8(a) == 45 && load8(a + 1) >= 48 && load8(a + 1) <= 57 {
            max_n = g_str_to_i64(a + 1);
        } else if load8(a) != 45 {
            rev = a;
        }
        i = i + 1;
    }
    let start_oid = g_alloc(24);
    if !rev { rev = "HEAD"; }
    if git_rev_parse(repo, rev, start_oid) < 0 { return cli_die(g_get_err()); }

    let starts = g_vec_new(2);
    g_vec_push(starts, start_oid);
    let commits = git_rev_walk(repo, starts, 0, max_n);
    g_vec_free(starts);

    let out = g_buf_new(8192);
    let hex48 = g_alloc(48);
    let k = 0;
    while k < g_vec_len(commits) {
        let oid = g_vec_get(commits, k);
        let cm = git_commit_read(repo, oid);
        if cm {
            g_oid_to_hex(oid, hex48);
            let msg = load64(cm + 32);
            if oneline {
                g_buf_append(out, hex48, 7);
                g_buf_push(out, 32);
                let nl = g_strchr(msg, 10);
                if nl { g_buf_append(out, msg, nl - msg); } else { g_buf_puts(out, msg); }
                g_buf_push(out, 10);
            } else {
                g_buf_puts(out, "commit "); g_buf_append(out, hex48, 40); g_buf_push(out, 10);
                let parents = load64(cm + 8);
                if g_vec_len(parents) > 1 {
                    g_buf_puts(out, "Merge:");
                    let p = 0;
                    let ph = g_alloc(48);
                    while p < g_vec_len(parents) {
                        g_oid_to_hex(g_vec_get(parents, p), ph);
                        g_buf_push(out, 32);
                        g_buf_append(out, ph, 7);
                        p = p + 1;
                    }
                    g_buf_push(out, 10);
                }
                g_buf_puts(out, "Author: "); g_buf_puts(out, load64(cm + 16)); g_buf_puts(out, "\n\n");
                let pos = 0;
                let mlen = g_strlen(msg);
                while pos < mlen {
                    let s0 = pos;
                    while pos < mlen && load8(msg + pos) != 10 { pos = pos + 1; }
                    g_buf_puts(out, "    ");
                    g_buf_append(out, msg + s0, pos - s0);
                    g_buf_push(out, 10);
                    if pos < mlen { pos = pos + 1; }
                }
                g_buf_push(out, 10);
            }
        }
        k = k + 1;
    }
    if g_buf_len(out) > 0 { g_write_all(1, g_buf_data(out), g_buf_len(out)); }
    g_buf_free(out);
    g_vec_free(commits);
    return 0;
}

fn cmd_diff(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let cached = 0;
    let opts = 0;
    let rev_a = 0;
    let rev_b = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--cached") || g_streq(a, "--staged") { cached = 1; }
        else if g_streq(a, "--name-only") { opts = 1; }
        else if g_streq(a, "--stat") { opts = 2; }
        else if load8(a) != 45 {
            if !rev_a { rev_a = a; } else if !rev_b { rev_b = a; }
        }
        i = i + 1;
    }

    let out = g_buf_new(8192);
    let rc = 0;
    if rev_a && rev_b {
        let oa = g_alloc(24); let ob = g_alloc(24);
        if git_rev_parse(repo, rev_a, oa) < 0 || git_peel_to_type(repo, oa, 2, oa) < 0 { g_buf_free(out); return cli_die(g_get_err()); }
        if git_rev_parse(repo, rev_b, ob) < 0 || git_peel_to_type(repo, ob, 2, ob) < 0 { g_buf_free(out); return cli_die(g_get_err()); }
        rc = git_diff_trees(repo, oa, ob, opts, out);
    } else if cached {
        let base_tree = 0;
        let oa = g_alloc(24);
        if rev_a {
            if git_rev_parse(repo, rev_a, oa) < 0 || git_peel_to_type(repo, oa, 2, oa) < 0 { g_buf_free(out); return cli_die(g_get_err()); }
            base_tree = oa;
        } else if git_head_resolve(repo, oa) {
            if git_peel_to_type(repo, oa, 2, oa) == 0 { base_tree = oa; }
        }
        rc = git_diff_cached(repo, base_tree, opts, out);
    } else if rev_a {
        // Diff rev_a tree vs working tree (via index-like comparison against HEAD/rev_a -> worktree: compare rev_a vs index or rev_a vs HEAD)
        let oa = g_alloc(24);
        if git_rev_parse(repo, rev_a, oa) < 0 || git_peel_to_type(repo, oa, 2, oa) < 0 { g_buf_free(out); return cli_die(g_get_err()); }
        rc = git_diff_cached(repo, oa, opts, out);
    } else {
        rc = git_diff_worktree(repo, opts, out);
    }

    if rc == 0 && g_buf_len(out) > 0 {
        g_write_all(1, g_buf_data(out), g_buf_len(out));
    }
    g_buf_free(out);
    if rc < 0 { return cli_die(g_get_err()); }
    return 0;
}

fn cmd_show(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let opts = 0;
    let rev = "HEAD";
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--name-only") { opts = 1; }
        else if g_streq(a, "--stat") { opts = 2; }
        else if load8(a) != 45 { rev = a; }
        i = i + 1;
    }
    let oid = g_alloc(24);
    if git_rev_parse(repo, rev, oid) < 0 { return cli_die(g_get_err()); }
    let buf = g_buf_new(4096);
    let t_p = g_alloc(8);
    if git_odb_read(repo, oid, t_p, buf) < 0 { g_buf_free(buf); return cli_die(g_get_err()); }
    let ot = load64(t_p);
    if ot == 3 {
        g_write_all(1, g_buf_data(buf), g_buf_len(buf));
        g_buf_free(buf);
        return 0;
    }
    if ot == 1 {
        let cm = git_commit_parse(g_buf_data(buf), g_buf_len(buf));
        g_buf_free(buf);
        g_print("commit "); g_println(g_oid_hex_alloc(oid));
        g_print("Author: "); g_println(load64(cm + 16));
        g_println("");
        g_println(load64(cm + 32));
        let ptree = 0;
        let parents = load64(cm + 8);
        if g_vec_len(parents) > 0 {
            let pcm = git_commit_read(repo, g_vec_get(parents, 0));
            if pcm { ptree = load64(pcm); }
        }
        let diff_out = g_buf_new(8192);
        git_diff_trees(repo, ptree, load64(cm), opts, diff_out);
        if g_buf_len(diff_out) > 0 { g_write_all(1, g_buf_data(diff_out), g_buf_len(diff_out)); }
        g_buf_free(diff_out);
        return 0;
    }
    g_write_all(1, g_buf_data(buf), g_buf_len(buf));
    g_buf_free(buf);
    return 0;
}

fn cmd_branch(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let del = 0;
    let show_all = 0;
    let show_rem = 0;
    let arg1 = 0;
    let arg2 = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "-d") || g_streq(a, "-D") || g_streq(a, "--delete") { del = 1; }
        else if g_streq(a, "-a") || g_streq(a, "--all") { show_all = 1; }
        else if g_streq(a, "-r") || g_streq(a, "--remotes") { show_rem = 1; }
        else if load8(a) != 45 {
            if !arg1 { arg1 = a; } else if !arg2 { arg2 = a; }
        }
        i = i + 1;
    }

    if del {
        if !arg1 { return cli_die("branch name required for delete"); }
        let full = g_strjoin2("refs/heads/", arg1);
        let sym = git_head_symref(repo);
        if sym && g_streq(sym, full) {
            return cli_die("cannot delete the branch you are currently on");
        }
        if git_ref_delete(repo, full) < 0 { return cli_die(g_get_err()); }
        g_print("Deleted branch "); g_println(arg1);
        return 0;
    }

    if arg1 {
        let target = arg2;
        if !target { target = "HEAD"; }
        let oid = g_alloc(24);
        if git_rev_parse(repo, target, oid) < 0 { return cli_die(g_get_err()); }
        let full = g_strjoin2("refs/heads/", arg1);
        let dummy = g_alloc(24);
        if git_ref_resolve(repo, full, dummy) {
            return cli_die(g_strjoin2("a branch already exists: ", arg1));
        }
        if git_ref_update(repo, full, oid, "branch: Created") < 0 { return cli_die(g_get_err()); }
        return 0;
    }

    // List branches
    let sym = git_head_symref(repo);
    if !show_rem {
        let heads = git_refs_list(repo, "refs/heads/");
        let k = 0;
        while k < g_vec_len(heads) {
            let r = g_vec_get(heads, k);
            let rname = load64(r);
            if sym && g_streq(sym, rname) { g_print("* "); } else { g_print("  "); }
            g_println(rname + 11);
            k = k + 1;
        }
        g_vec_free(heads);
    }
    if show_all || show_rem {
        let rems = git_refs_list(repo, "refs/remotes/");
        let k = 0;
        while k < g_vec_len(rems) {
            let rname = load64(g_vec_get(rems, k));
            if !g_ends_with(rname, "/HEAD") {
                if show_all { g_print("  remotes/"); } else { g_print("  "); }
                g_println(rname + 13);
            }
            k = k + 1;
        }
        g_vec_free(rems);
    }
    return 0;
}

fn cmd_checkout(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let create = 0;
    let force = 0;
    let target = 0;
    let start_pt = 0;
    let dashdash = 0;
    let paths = g_vec_new(8);
    while i < argc {
        let a = load64(argv + i * 8);
        if dashdash {
            g_vec_push(paths, a);
        } else if g_streq(a, "--") {
            dashdash = 1;
        } else if g_streq(a, "-b") || g_streq(a, "-c") {
            create = 1;
        } else if g_streq(a, "-f") || g_streq(a, "--force") {
            force = 1;
        } else if load8(a) != 45 {
            if !target { target = a; } else if !start_pt { start_pt = a; }
        }
        i = i + 1;
    }

    if g_vec_len(paths) > 0 {
        let tree_oid = 0;
        if target {
            tree_oid = g_alloc(24);
            if git_rev_parse(repo, target, tree_oid) < 0 || git_peel_to_type(repo, tree_oid, 2, tree_oid) < 0 {
                g_vec_free(paths); return cli_die(g_get_err());
            }
        }
        let rc = git_wt_checkout_paths(repo, tree_oid, paths);
        g_vec_free(paths);
        if rc < 0 { return cli_die(g_get_err()); }
        return 0;
    }
    g_vec_free(paths);

    if !target { return cli_die("checkout requires a branch, commit, or -- <path>"); }
    if git_wt_checkout(repo, target, create, start_pt, force) < 0 {
        return cli_die(g_get_err());
    }
    if create { g_print("Switched to a new branch '"); g_print(target); g_println("'"); }
    else { g_print("Switched to '"); g_print(target); g_println("'"); }
    return 0;
}

fn cmd_restore(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let staged = 0;
    let source = 0;
    let paths = g_vec_new(8);
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--staged") || g_streq(a, "-S") { staged = 1; }
        else if g_starts_with(a, "--source=") { source = a + 9; }
        else if g_streq(a, "-s") && i + 1 < argc { i = i + 1; source = load64(argv + i * 8); }
        else if !g_streq(a, "--") { g_vec_push(paths, a); }
        i = i + 1;
    }
    if g_vec_len(paths) == 0 { g_vec_free(paths); return cli_die("restore requires at least one path"); }

    if staged {
        let src_rev = source;
        if !src_rev { src_rev = "HEAD"; }
        let tree_oid = g_alloc(24);
        let flat = g_vec_new(4);
        if git_rev_parse(repo, src_rev, tree_oid) == 0 && git_peel_to_type(repo, tree_oid, 2, tree_oid) == 0 {
            flat = git_tree_flatten_sorted(repo, tree_oid);
        }
        let entries = git_index_read(repo);
        let k = 0;
        while k < g_vec_len(paths) {
            let rel = git_wt_rel_path(repo, g_vec_get(paths, k));
            if rel {
                let tf = gw_find_flat(flat, rel);
                if tf {
                    git_index_upsert(entries, git_idx_entry_new(rel, load64(tf), load64(tf + 16), 0));
                } else {
                    git_index_remove_path(entries, rel);
                }
            }
            k = k + 1;
        }
        git_index_write(repo, entries);
        g_vec_free(entries); g_vec_free(flat); g_vec_free(paths);
        return 0;
    }

    let tree_oid = 0;
    if source {
        tree_oid = g_alloc(24);
        if git_rev_parse(repo, source, tree_oid) < 0 || git_peel_to_type(repo, tree_oid, 2, tree_oid) < 0 {
            g_vec_free(paths); return cli_die(g_get_err());
        }
    }
    let k = 0;
    while k < g_vec_len(paths) {
        if git_wt_restore_file(repo, g_vec_get(paths, k), tree_oid) < 0 {
            g_vec_free(paths); return cli_die(g_get_err());
        }
        k = k + 1;
    }
    g_vec_free(paths);
    return 0;
}

fn cmd_reset(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let mode = 1; // --mixed default
    let target = "HEAD";
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--soft") { mode = 0; }
        else if g_streq(a, "--mixed") { mode = 1; }
        else if g_streq(a, "--hard") { mode = 2; }
        else if load8(a) != 45 { target = a; }
        i = i + 1;
    }
    if git_wt_reset(repo, target, mode) < 0 { return cli_die(g_get_err()); }
    return 0;
}

fn cmd_merge(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let no_commit = 0;
    let msg = 0;
    let target = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--no-commit") { no_commit = 1; }
        else if g_streq(a, "-m") && i + 1 < argc { i = i + 1; msg = load64(argv + i * 8); }
        else if load8(a) != 45 { target = a; }
        i = i + 1;
    }
    if !target { return cli_die("merge requires a branch or commit"); }
    let rc = git_merge(repo, target, no_commit, msg);
    if rc < 0 { return cli_die(g_get_err()); }
    return rc;
}

fn cmd_tag(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let annot = 0;
    let del = 0;
    let msg = 0;
    let tname = 0;
    let target = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "-a") { annot = 1; }
        else if g_streq(a, "-d") { del = 1; }
        else if g_streq(a, "-m") && i + 1 < argc { i = i + 1; msg = load64(argv + i * 8); annot = 1; }
        else if load8(a) != 45 {
            if !tname { tname = a; } else if !target { target = a; }
        }
        i = i + 1;
    }

    if del {
        if !tname { return cli_die("tag name required"); }
        if git_ref_delete(repo, g_strjoin2("refs/tags/", tname)) < 0 { return cli_die(g_get_err()); }
        g_print("Deleted tag '"); g_print(tname); g_println("'");
        return 0;
    }

    if !tname {
        let tags = git_refs_list(repo, "refs/tags/");
        let k = 0;
        while k < g_vec_len(tags) {
            g_println(load64(g_vec_get(tags, k)) + 10);
            k = k + 1;
        }
        g_vec_free(tags);
        return 0;
    }

    if !target { target = "HEAD"; }
    let oid = g_alloc(24);
    if git_rev_parse(repo, target, oid) < 0 { return cli_die(g_get_err()); }

    let ref_oid = oid;
    if annot {
        if !msg { msg = ""; }
        let buf = g_buf_new(1024);
        let t_p = g_alloc(8);
        if git_odb_read(repo, oid, t_p, buf) < 0 { g_buf_free(buf); return cli_die(g_get_err()); }
        let otname = git_type_name(load64(t_p));
        g_buf_clear(buf);
        g_buf_puts(buf, "object "); g_buf_puts(buf, g_oid_hex_alloc(oid));
        g_buf_puts(buf, "\ntype "); g_buf_puts(buf, otname);
        g_buf_puts(buf, "\ntag "); g_buf_puts(buf, tname);
        g_buf_puts(buf, "\ntagger ");
        g_buf_puts(buf, git_format_ident(git_committer_name(repo), git_committer_email(repo), g_now_sec(), "+0000"));
        g_buf_puts(buf, "\n\n");
        g_buf_puts(buf, msg);
        if g_strlen(msg) == 0 || load8(msg + g_strlen(msg) - 1) != 10 { g_buf_push(buf, 10); }
        let tag_oid = g_alloc(24);
        let rc = git_odb_write(repo, 4, g_buf_data(buf), g_buf_len(buf), tag_oid);
        g_buf_free(buf);
        if rc < 0 { return cli_die(g_get_err()); }
        ref_oid = tag_oid;
    }
    if git_ref_update(repo, g_strjoin2("refs/tags/", tname), ref_oid, "tag") < 0 {
        return cli_die(g_get_err());
    }
    return 0;
}

fn cmd_config(argc, argv, i) {
    let global_flag = 0;
    let list_flag = 0;
    let key = 0;
    let val = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--global") { global_flag = 1; }
        else if g_streq(a, "--local") { global_flag = 0; }
        else if g_streq(a, "--list") || g_streq(a, "-l") { list_flag = 1; }
        else if load8(a) != 45 {
            if !key { key = a; } else if !val { val = a; }
        }
        i = i + 1;
    }
    let cfg_path = 0;
    let repo = git_repo_open(0);
    if global_flag { cfg_path = git_config_global_path(); }
    else if repo { cfg_path = g_path_join(git_repo_git_dir(repo), "config"); }
    if !cfg_path { return cli_die("cannot locate config file"); }

    if list_flag {
        let ents = git_config_list_file(cfg_path);
        let k = 0;
        while k < g_vec_len(ents) {
            let r = g_vec_get(ents, k);
            g_print(load64(r)); g_print(".");
            if load64(r + 8) { g_print(load64(r + 8)); g_print("."); }
            g_print(load64(r + 16)); g_print("="); g_println(load64(r + 24));
            k = k + 1;
        }
        g_vec_free(ents);
        return 0;
    }
    if !key { return cli_die("config requires a key"); }
    let parts = g_alloc(24);
    if !git_config_split_key(key, parts) { return cli_die("key does not contain a section"); }
    if val {
        if git_config_set_file(cfg_path, load64(parts), load64(parts + 8), load64(parts + 16), val) < 0 {
            return cli_die("cannot write config");
        }
        return 0;
    }
    let found = 0;
    if global_flag {
        found = git_config_get_file(cfg_path, load64(parts), load64(parts + 8), load64(parts + 16));
    } else if repo {
        found = git_config_get(git_repo_git_dir(repo), load64(parts), load64(parts + 8), load64(parts + 16));
    }
    if !found { return 1; }
    g_println(found);
    return 0;
}

fn cmd_remote(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    if i >= argc || g_streq(load64(argv + i * 8), "-v") {
        let verbose = i < argc && g_streq(load64(argv + i * 8), "-v");
        let names = git_remote_list(repo);
        let k = 0;
        while k < g_vec_len(names) {
            let nm = g_vec_get(names, k);
            if verbose {
                let u = git_remote_get_url(repo, nm);
                if !u { u = ""; }
                g_print(nm); g_print("\t"); g_print(u); g_println(" (fetch)");
                g_print(nm); g_print("\t"); g_print(u); g_println(" (push)");
            } else {
                g_println(nm);
            }
            k = k + 1;
        }
        g_vec_free(names);
        return 0;
    }
    let sub = load64(argv + i * 8);
    if g_streq(sub, "add") && i + 2 < argc {
        if git_remote_add(repo, load64(argv + (i + 1) * 8), load64(argv + (i + 2) * 8)) < 0 {
            return cli_die(g_get_err());
        }
        return 0;
    }
    if (g_streq(sub, "remove") || g_streq(sub, "rm")) && i + 1 < argc {
        if git_remote_remove(repo, load64(argv + (i + 1) * 8)) < 0 { return cli_die(g_get_err()); }
        return 0;
    }
    if g_streq(sub, "get-url") && i + 1 < argc {
        let u = git_remote_get_url(repo, load64(argv + (i + 1) * 8));
        if !u { return cli_die("no such remote"); }
        g_println(u);
        return 0;
    }
    if g_streq(sub, "set-url") && i + 2 < argc {
        if git_remote_set_url(repo, load64(argv + (i + 1) * 8), load64(argv + (i + 2) * 8)) < 0 {
            return cli_die(g_get_err());
        }
        return 0;
    }
    return cli_die("unknown remote subcommand");
}

fn cmd_ls_remote(argc, argv, i) {
    if i >= argc { return cli_die("ls-remote requires a URL or remote name"); }
    let target = load64(argv + i * 8);
    let url = target;
    let repo = git_repo_open(0);
    if repo {
        let ru = git_remote_get_url(repo, target);
        if ru { url = ru; }
    }
    let refs = g_vec_new(32);
    if git_ls_remote(url, refs, 0) < 0 {
        g_vec_free(refs);
        return cli_die(g_get_err());
    }
    let k = 0;
    while k < g_vec_len(refs) {
        let r = g_vec_get(refs, k);
        g_print(g_oid_hex_alloc(load64(r + 8)));
        g_print("\t");
        g_println(load64(r));
        k = k + 1;
    }
    g_vec_free(refs);
    return 0;
}

fn cmd_clone(argc, argv, i) {
    let bare = 0;
    let branch = 0;
    let depth = 0;
    let single_branch = 0;
    let no_single_branch = 0;
    let filter_spec = 0;
    let no_checkout = 0;
    let url = 0;
    let dir = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--bare") { bare = 1; }
        else if g_streq(a, "-n") || g_streq(a, "--no-checkout") { no_checkout = 1; }
        else if g_streq(a, "--single-branch") { single_branch = 1; no_single_branch = 0; }
        else if g_streq(a, "--no-single-branch") { no_single_branch = 1; single_branch = 0; }
        else if g_streq(a, "--depth") && i + 1 < argc {
            i = i + 1; depth = g_str_to_i64(load64(argv + i * 8));
        } else if g_starts_with(a, "--depth=") {
            depth = g_str_to_i64(a + 8);
        } else if g_streq(a, "--filter") && i + 1 < argc {
            i = i + 1; filter_spec = load64(argv + i * 8);
        } else if g_starts_with(a, "--filter=") {
            filter_spec = a + 9;
        } else if (g_streq(a, "-b") || g_streq(a, "--branch")) && i + 1 < argc {
            i = i + 1; branch = load64(argv + i * 8);
        } else if g_starts_with(a, "--branch=") {
            branch = a + 9;
        } else if load8(a) != 45 {
            if !url { url = a; } else if !dir { dir = a; }
        }
        i = i + 1;
    }
    if !url { return cli_die("clone requires a repository URL"); }
    if depth > 0 && !no_single_branch { single_branch = 1; }
    let repo = git_clone_opts(url, dir, bare, branch, depth, single_branch, filter_spec, no_checkout);
    if !repo { return cli_die(g_get_err()); }
    return 0;
}

fn cmd_fetch(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let rem = 0;
    let depth = 0;
    let deepen = 0;
    let unshallow = 0;
    let filter_spec = 0;
    let refspecs = g_vec_new(8);
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--depth") && i + 1 < argc {
            i = i + 1; depth = g_str_to_i64(load64(argv + i * 8));
        } else if g_starts_with(a, "--depth=") {
            depth = g_str_to_i64(a + 8);
        } else if g_streq(a, "--deepen") && i + 1 < argc {
            i = i + 1; deepen = g_str_to_i64(load64(argv + i * 8));
        } else if g_starts_with(a, "--deepen=") {
            deepen = g_str_to_i64(a + 9);
        } else if g_streq(a, "--unshallow") {
            unshallow = 1;
        } else if g_streq(a, "--filter") && i + 1 < argc {
            i = i + 1; filter_spec = load64(argv + i * 8);
        } else if g_starts_with(a, "--filter=") {
            filter_spec = a + 9;
        } else if load8(a) != 45 {
            if !rem { rem = a; } else { g_vec_push(refspecs, a); }
        }
        i = i + 1;
    }
    if !rem { rem = "origin"; }

    let fopts = g_alloc(64);
    g_memset(fopts, 0, 64);
    store64(fopts + 0, depth);
    store64(fopts + 8, deepen);
    store64(fopts + 16, unshallow);
    if depth > 0 || deepen > 0 || unshallow { store64(fopts + 24, 1); }
    store64(fopts + 40, filter_spec);
    if g_vec_len(refspecs) > 0 { store64(fopts + 48, refspecs); }
    let rc = git_fetch_opts(repo, rem, fopts, 0, 0);
    g_vec_free(refspecs);
    if rc < 0 { return cli_die(g_get_err()); }
    return 0;
}

fn cmd_pull(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let rem = 0;
    let br = 0;
    if i < argc { rem = load64(argv + i * 8); i = i + 1; }
    if i < argc { br = load64(argv + i * 8); }
    let rc = git_pull(repo, rem, br);
    if rc < 0 { return cli_die(g_get_err()); }
    return rc;
}

fn cmd_push(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let force = 0;
    let del = 0;
    let rem = 0;
    let refspec = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "-f") || g_streq(a, "--force") { force = 1; }
        else if g_streq(a, "-d") || g_streq(a, "--delete") { del = 1; }
        else if g_streq(a, "-u") || g_streq(a, "--set-upstream") { }
        else if load8(a) != 45 {
            if !rem { rem = a; } else if !refspec { refspec = a; }
            else { return cli_die("push accepts one refspec at a time"); }
        } else { return cli_die("unsupported push option"); }
        i = i + 1;
    }
    if git_push(repo, rem, refspec, force, del) < 0 { return cli_die(g_get_err()); }
    return 0;
}

// ---- Plumbing Commands ----

fn cmd_hash_object(argc, argv, i) {
    let write_obj = 0;
    let use_stdin = 0;
    let tname = "blob";
    let fpath = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "-w") { write_obj = 1; }
        else if g_streq(a, "--stdin") { use_stdin = 1; }
        else if g_streq(a, "-t") && i + 1 < argc { i = i + 1; tname = load64(argv + i * 8); }
        else if load8(a) != 45 { fpath = a; }
        i = i + 1;
    }
    let otype = git_type_from_name(tname);
    if otype <= 0 { return cli_die("invalid object type"); }

    let oid = g_alloc(24);
    if !use_stdin && fpath && write_obj {
        let st = g_alloc(144);
        if g_lstat(fpath, st) == 0 && (g_stat_mode(st) & 61440) == 32768 && g_stat_size(st) >= 1048576 {
            let repo = cli_open_repo();
            if !repo { return 128; }
            if git_odb_write_file(repo, otype, fpath, oid, 0) < 0 { return cli_die(g_get_err()); }
            g_println(g_oid_hex_alloc(oid));
            return 0;
        }
    }
    if !use_stdin && fpath && !write_obj {
        // Streaming bounded-RAM hash-object for files of ANY size (<3 MiB RSS even on multi-GiB files!)
        let fd = syscall(2, fpath, 0, 0, 0, 0, 0);
        if fd < 0 { return cli_die("cannot read file"); }
        let st = g_alloc(144);
        if syscall(5, fd, st, 0, 0, 0, 0) == 0 && (g_stat_mode(st) & 61440) == 32768 {
            let fsz = g_stat_size(st);
            let ctx = g_alloc(128);
            g_sha1_init(ctx);
            let hdr = g_strjoin3(tname, " ", g_i64_to_str(fsz));
            g_sha1_update(ctx, hdr, g_strlen(hdr) + 1);
            let cbuf = g_raw_alloc(262144);
            let ok = 1;
            let done = 0;
            while !done && ok {
                let n = syscall(0, fd, cbuf, 262144, 0, 0, 0);
                if n == -4 { n = 0; }
                else if n < 0 { ok = 0; }
                else if n == 0 { done = 1; }
                else { g_sha1_update(ctx, cbuf, n); }
            }
            g_raw_free(cbuf, 262144);
            syscall(3, fd, 0, 0, 0, 0, 0);
            if !ok { return cli_die("cannot read file"); }
            g_sha1_final(ctx, oid);
            g_println(g_oid_hex_alloc(oid));
            return 0;
        }
        syscall(3, fd, 0, 0, 0, 0, 0);
    }

    let data = 0;
    let dlen = 0;
    let mm_ptr = 0;
    let buf = 0;
    if use_stdin {
        buf = g_buf_new(4096);
        if g_read_fd_all(0, buf) < 0 { g_buf_free(buf); return cli_die("cannot read stdin"); }
        data = g_buf_data(buf);
        dlen = g_buf_len(buf);
    } else if fpath {
        let sz_p = g_alloc(8);
        mm_ptr = gp_mmap_ro(fpath, sz_p);
        if mm_ptr {
            data = mm_ptr;
            dlen = load64(sz_p);
        } else {
            buf = g_buf_new(4096);
            if g_read_file(fpath, buf) < 0 { g_buf_free(buf); return cli_die("cannot read file"); }
            data = g_buf_data(buf);
            dlen = g_buf_len(buf);
        }
    } else {
        return cli_die("hash-object requires --stdin or a file");
    }

    if write_obj {
        let repo = cli_open_repo();
        if !repo {
            if mm_ptr { syscall(11, mm_ptr, dlen, 0, 0, 0, 0); }
            if buf { g_buf_free(buf); }
            return 128;
        }
        if git_odb_write(repo, otype, data, dlen, oid) < 0 {
            if mm_ptr { syscall(11, mm_ptr, dlen, 0, 0, 0, 0); }
            if buf { g_buf_free(buf); }
            return cli_die(g_get_err());
        }
    } else {
        g_oid_hash_object(tname, data, dlen, oid);
    }
    if mm_ptr { syscall(11, mm_ptr, dlen, 0, 0, 0, 0); }
    if buf { g_buf_free(buf); }
    g_println(g_oid_hex_alloc(oid));
    return 0;
}

fn cmd_cat_file(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    if i + 1 >= argc { return cli_die("cat-file requires flag/type and object"); }
    let mode = load64(argv + i * 8);
    let rev = load64(argv + (i + 1) * 8);
    let oid = g_alloc(24);
    if git_rev_parse(repo, rev, oid) < 0 {
        if g_streq(mode, "-e") { return 1; }
        return cli_die(g_get_err());
    }
    if g_streq(mode, "-e") {
        if git_odb_exists(repo, oid) { return 0; }
        return 1;
    }
    let t_p = g_alloc(8);
    let sz_p = g_alloc(8);
    if git_odb_object_info(repo, oid, t_p, sz_p) < 0 {
        return cli_die(g_get_err());
    }
    let ot = load64(t_p);
    let osz = load64(sz_p);
    if g_streq(mode, "-t") {
        g_println(git_type_name(ot));
        return 0;
    }
    if g_streq(mode, "-s") {
        g_println(g_i64_to_str(osz));
        return 0;
    }
    if g_streq(mode, "-p") {
        if ot == 2 {
            let buf = g_buf_new(4096);
            if git_odb_read(repo, oid, t_p, buf) < 0 { g_buf_free(buf); return cli_die(g_get_err()); }
            let ents = git_tree_parse(g_buf_data(buf), g_buf_len(buf));
            let k = 0;
            while k < g_vec_len(ents) {
                let e = g_vec_get(ents, k);
                let em = load64(e);
                let etype = "blob";
                if (em & 61440) == 16384 { etype = "tree"; }
                else if (em & 61440) == 57344 { etype = "commit"; }
                g_print(g_i64_to_oct(em, 6)); g_print(" ");
                g_print(etype); g_print(" ");
                g_print(g_oid_hex_alloc(load64(e + 16))); g_print("\t");
                g_println(load64(e + 8));
                k = k + 1;
            }
            g_vec_free(ents);
            g_buf_free(buf);
            return 0;
        }
        // Stream blob/commit/tag directly to stdout (constant ~2 MiB RAM for multi-GiB blobs!)
        if git_odb_stream_to_fd(repo, oid, 1, 0, t_p, 0, 0) < 0 { return cli_die(g_get_err()); }
        return 0;
    }
    if !g_streq(mode, git_type_name(ot)) {
        return cli_die("object type mismatch");
    }
    if git_odb_stream_to_fd(repo, oid, 1, 0, t_p, 0, 0) < 0 { return cli_die(g_get_err()); }
    return 0;
}

fn cmd_ls_tree(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let rec_flag = 0;
    let name_only = 0;
    let rev = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "-r") { rec_flag = 1; }
        else if g_streq(a, "--name-only") { name_only = 1; }
        else if load8(a) != 45 { rev = a; }
        i = i + 1;
    }
    if !rev { return cli_die("ls-tree requires a tree-ish"); }
    let oid = g_alloc(24);
    if git_rev_parse(repo, rev, oid) < 0 || git_peel_to_type(repo, oid, 2, oid) < 0 {
        return cli_die(g_get_err());
    }
    let out = g_buf_new(262144);
    let rc = git_ls_tree_stream(repo, oid, "", 0, rec_flag, name_only, out, 0);
    if rc == 0 && g_buf_len(out) > 0 { g_write_all(1, g_buf_data(out), g_buf_len(out)); }
    g_buf_free(out);
    if rc < 0 { return cli_die(g_get_err()); }
    return 0;
}

fn cmd_ls_files(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let stage = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "-s") || g_streq(a, "--stage") { stage = 1; }
        i = i + 1;
    }
    let entries = git_index_read(repo);
    if !entries { return cli_die(g_get_err()); }
    let n = g_vec_len(entries);
    let out = g_buf_new(262144);
    let k = 0;
    while k < n {
        let e = g_vec_get(entries, k);
        if stage {
            g_buf_put_oct6(out, git_idx_entry_mode(e));
            g_buf_push(out, 32);
            g_buf_put_hex20(out, git_idx_entry_oid(e));
            g_buf_push(out, 32);
            g_buf_push(out, 48 + git_idx_entry_stage(e));
            g_buf_push(out, 9);
        }
        g_buf_puts(out, git_idx_entry_path(e));
        g_buf_push(out, 10);
        if g_buf_len(out) >= 245760 {
            g_write_all(1, g_buf_data(out), g_buf_len(out));
            g_buf_clear(out);
        }
        k = k + 1;
    }
    if g_buf_len(out) > 0 { g_write_all(1, g_buf_data(out), g_buf_len(out)); }
    g_buf_free(out);
    g_vec_free(entries);
    return 0;
}

fn cmd_write_tree() {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let entries = git_index_read(repo);
    if !entries { return cli_die(g_get_err()); }
    let tree = g_alloc(24);
    let rc = git_index_write_tree(repo, entries, tree);
    g_vec_free(entries);
    if rc < 0 { return cli_die(g_get_err()); }
    g_println(g_oid_hex_alloc(tree));
    return 0;
}

fn cmd_commit_tree(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let tree_spec = 0;
    let parents = g_vec_new(4);
    let msg = 0;
    let identity = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "-p") && i + 1 < argc {
            i = i + 1;
            let poid = g_alloc(24);
            if git_rev_parse(repo, load64(argv + i * 8), poid) < 0 { g_vec_free(parents); return cli_die(g_get_err()); }
            g_vec_push(parents, poid);
        } else if g_streq(a, "-m") && i + 1 < argc {
            i = i + 1; msg = load64(argv + i * 8);
        } else if load8(a) == 45 {
            if identity { g_vec_free(parents); return cli_die("duplicate signing key or unsupported commit-tree option"); }
            identity = cli_sign_path(a, argc, argv, i);
            if !identity { g_vec_free(parents); return cli_die("unsupported commit-tree option or missing signing key"); }
            if cli_sign_separate(a) { i = i + 1; }
        } else if !tree_spec {
            tree_spec = a;
        } else { g_vec_free(parents); return cli_die("commit-tree expects one tree OID"); }
        i = i + 1;
    }
    if !tree_spec { g_vec_free(parents); return cli_die("commit-tree requires tree OID"); }
    if !msg {
        let mb = g_buf_new(256);
        g_read_fd_all(0, mb);
        msg = g_buf_to_str(mb);
        g_buf_free(mb);
    }
    let toid = g_alloc(24);
    if git_rev_parse(repo, tree_spec, toid) < 0 { g_vec_free(parents); return cli_die(g_get_err()); }
    let ts = g_now_sec();
    let author = git_format_ident(git_user_name(repo), git_user_email(repo), ts, "+0000");
    let committer = git_format_ident(git_committer_name(repo), git_committer_email(repo), ts, "+0000");
    let coid = g_alloc(24);
    let rc = -1;
    if identity {
        let ctx = g_alloc(16);
        if cli_sign_open(identity, ctx) == 0 {
            rc = git_commit_create_sk(repo, toid, parents, author, committer, msg, coid, load64(ctx), load64(ctx + 8));
            cli_sign_close(ctx);
        }
    } else { rc = git_commit_create(repo, toid, parents, author, committer, msg, coid); }
    g_vec_free(parents);
    if rc < 0 { return cli_die(g_get_err()); }
    g_println(g_oid_hex_alloc(coid));
    return 0;
}

fn cmd_rev_parse(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let abbrev = 0;
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--show-toplevel") {
            let wt = git_repo_work_tree(repo);
            if !wt { return cli_die("bare repository has no work tree"); }
            g_println(wt);
        } else if g_streq(a, "--git-dir") {
            g_println(git_repo_git_dir(repo));
        } else if g_streq(a, "--is-bare-repository") {
            if git_repo_is_bare(repo) { g_println("true"); } else { g_println("false"); }
        } else if g_streq(a, "--abbrev-ref") {
            abbrev = 1;
        } else {
            if abbrev && g_streq(a, "HEAD") {
                let sym = git_head_symref(repo);
                if sym && g_starts_with(sym, "refs/heads/") { g_println(sym + 11); }
                else { g_println("HEAD"); }
            } else {
                let oid = g_alloc(24);
                if git_rev_parse(repo, a, oid) < 0 { return cli_die(g_get_err()); }
                g_println(g_oid_hex_alloc(oid));
            }
        }
        i = i + 1;
    }
    return 0;
}

fn cmd_rev_list(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let max_n = 0;
    let count_only = 0;
    let starts = g_vec_new(4);
    let stops = g_vec_new(4);
    while i < argc {
        let a = load64(argv + i * 8);
        if g_streq(a, "--count") { count_only = 1; }
        else if g_streq(a, "-n") && i + 1 < argc { i = i + 1; max_n = g_str_to_i64(load64(argv + i * 8)); }
        else if load8(a) == 94 { // ^stop
            let o = g_alloc(24);
            if git_rev_parse(repo, a + 1, o) < 0 { g_vec_free(starts); g_vec_free(stops); return cli_die(g_get_err()); }
            g_vec_push(stops, o);
        } else if g_strstr(a, "..") {
            let dd = g_strstr(a, "..");
            let left = g_strndup(a, dd - a);
            let right = dd + 2;
            if g_strlen(left) == 0 { left = "HEAD"; }
            if g_strlen(right) == 0 { right = "HEAD"; }
            let ol = g_alloc(24); let or_ = g_alloc(24);
            if git_rev_parse(repo, left, ol) < 0 || git_rev_parse(repo, right, or_) < 0 {
                g_vec_free(starts); g_vec_free(stops); return cli_die(g_get_err());
            }
            g_vec_push(stops, ol);
            g_vec_push(starts, or_);
        } else if load8(a) != 45 {
            let o = g_alloc(24);
            if git_rev_parse(repo, a, o) < 0 { g_vec_free(starts); g_vec_free(stops); return cli_die(g_get_err()); }
            g_vec_push(starts, o);
        }
        i = i + 1;
    }
    let commits = git_rev_walk(repo, starts, stops, max_n);
    if count_only {
        g_println(g_i64_to_str(g_vec_len(commits)));
    } else {
        let k = 0;
        while k < g_vec_len(commits) {
            g_println(g_oid_hex_alloc(g_vec_get(commits, k)));
            k = k + 1;
        }
    }
    g_vec_free(commits); g_vec_free(starts); g_vec_free(stops);
    return 0;
}

fn cmd_merge_base(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    if i + 1 >= argc { return cli_die("merge-base requires two revisions"); }
    let oa = g_alloc(24); let ob = g_alloc(24); let base = g_alloc(24);
    if git_rev_parse(repo, load64(argv + i * 8), oa) < 0 { return cli_die(g_get_err()); }
    if git_rev_parse(repo, load64(argv + (i + 1) * 8), ob) < 0 { return cli_die(g_get_err()); }
    if !git_merge_base(repo, oa, ob, base) { return 1; }
    g_println(g_oid_hex_alloc(base));
    return 0;
}

fn cmd_index_pack(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    if i >= argc { return cli_die("index-pack requires a packfile path"); }
    let path = load64(argv + i * 8);
    let psha = g_alloc(24);
    let rc = git_pack_index_file(repo, path, 0, psha);
    if rc < 0 {
        let pbuf = g_buf_new(65536);
        if g_read_file(path, pbuf) < 0 { g_buf_free(pbuf); return cli_die(g_get_err()); }
        rc = git_pack_index_and_install(repo, g_buf_data(pbuf), g_buf_len(pbuf), psha);
        g_buf_free(pbuf);
    }
    if rc < 0 { return cli_die(g_get_err()); }
    g_println(g_oid_hex_alloc(psha));
    return 0;
}

fn cmd_update_ref(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    let del = 0;
    if i < argc && g_streq(load64(argv + i * 8), "-d") { del = 1; i = i + 1; }
    if i >= argc { return cli_die("update-ref requires ref name"); }
    let rname = load64(argv + i * 8);
    if del {
        if git_ref_delete(repo, rname) < 0 { return cli_die(g_get_err()); }
        return 0;
    }
    if i + 1 >= argc { return cli_die("update-ref requires target OID"); }
    let oid = g_alloc(24);
    if git_rev_parse(repo, load64(argv + (i + 1) * 8), oid) < 0 { return cli_die(g_get_err()); }
    if git_ref_update(repo, rname, oid, "update-ref") < 0 { return cli_die(g_get_err()); }
    return 0;
}

fn cmd_symbolic_ref(argc, argv, i) {
    let repo = cli_open_repo();
    if !repo { return 128; }
    if i >= argc { return cli_die("symbolic-ref requires ref name"); }
    let rname = load64(argv + i * 8);
    if i + 1 < argc {
        if git_ref_update_sym(repo, rname, load64(argv + (i + 1) * 8)) < 0 { return cli_die(g_get_err()); }
        return 0;
    }
    let raw = git_ref_read_raw(repo, rname);
    if !raw || !g_starts_with(raw, "ref:") { return cli_die("not a symbolic ref"); }
    g_println(g_trim_space(raw + 4));
    return 0;
}

// ---- Command Dispatch ----

fn dispatch_porcelain(cmd, argc, argv, i) {
    if g_streq(cmd, "init") { return cmd_init(argc, argv, i); }
    if g_streq(cmd, "status") { return cmd_status(argc, argv, i); }
    if g_streq(cmd, "add") { return cmd_add(argc, argv, i); }
    if g_streq(cmd, "rm") { return cmd_rm(argc, argv, i); }
    if g_streq(cmd, "commit") { return cmd_commit(argc, argv, i); }
    if g_streq(cmd, "verify-commit") { return cmd_verify_commit(argc, argv, i); }
    if g_streq(cmd, "log") { return cmd_log(argc, argv, i); }
    if g_streq(cmd, "diff") { return cmd_diff(argc, argv, i); }
    if g_streq(cmd, "show") { return cmd_show(argc, argv, i); }
    if g_streq(cmd, "branch") { return cmd_branch(argc, argv, i); }
    if g_streq(cmd, "checkout") || g_streq(cmd, "switch") { return cmd_checkout(argc, argv, i); }
    if g_streq(cmd, "restore") { return cmd_restore(argc, argv, i); }
    if g_streq(cmd, "reset") { return cmd_reset(argc, argv, i); }
    if g_streq(cmd, "merge") { return cmd_merge(argc, argv, i); }
    if g_streq(cmd, "tag") { return cmd_tag(argc, argv, i); }
    if g_streq(cmd, "config") { return cmd_config(argc, argv, i); }
    if g_streq(cmd, "remote") { return cmd_remote(argc, argv, i); }
    if g_streq(cmd, "ls-remote") { return cmd_ls_remote(argc, argv, i); }
    if g_streq(cmd, "clone") { return cmd_clone(argc, argv, i); }
    if g_streq(cmd, "fetch") { return cmd_fetch(argc, argv, i); }
    if g_streq(cmd, "pull") { return cmd_pull(argc, argv, i); }
    if g_streq(cmd, "push") { return cmd_push(argc, argv, i); }
    return -999;
}

fn dispatch_plumbing(cmd, argc, argv, i) {
    if g_streq(cmd, "hash-object") { return cmd_hash_object(argc, argv, i); }
    if g_streq(cmd, "cat-file") { return cmd_cat_file(argc, argv, i); }
    if g_streq(cmd, "ls-tree") { return cmd_ls_tree(argc, argv, i); }
    if g_streq(cmd, "ls-files") { return cmd_ls_files(argc, argv, i); }
    if g_streq(cmd, "write-tree") { return cmd_write_tree(); }
    if g_streq(cmd, "commit-tree") { return cmd_commit_tree(argc, argv, i); }
    if g_streq(cmd, "rev-parse") { return cmd_rev_parse(argc, argv, i); }
    if g_streq(cmd, "rev-list") { return cmd_rev_list(argc, argv, i); }
    if g_streq(cmd, "merge-base") { return cmd_merge_base(argc, argv, i); }
    if g_streq(cmd, "index-pack") { return cmd_index_pack(argc, argv, i); }
    if g_streq(cmd, "update-ref") { return cmd_update_ref(argc, argv, i); }
    if g_streq(cmd, "symbolic-ref") { return cmd_symbolic_ref(argc, argv, i); }
    return -999;
}

fn main(argc, argv) {
    g_env_init(argc, argv);
    let i = 1;
    let scanning_global = 1;
    while i < argc && scanning_global {
        let a = load64(argv + i * 8);
        if g_streq(a, "-C") && i + 1 < argc {
            let dir = load64(argv + (i + 1) * 8);
            if g_chdir(dir) < 0 { return cli_die(g_strjoin2("cannot change to ", dir)); }
            i = i + 2;
        } else if g_streq(a, "--version") || g_streq(a, "-v") {
            g_println("flexgit version 0.1.0 (native Flexscript)");
            return 0;
        } else if g_streq(a, "--help") || g_streq(a, "-h") {
            return cli_usage();
        } else {
            scanning_global = 0;
        }
    }

    if i >= argc {
        return cli_usage();
    }
    let cmd = load64(argv + i * 8);
    i = i + 1;

    let r = dispatch_porcelain(cmd, argc, argv, i);
    if r != -999 { return r; }
    r = dispatch_plumbing(cmd, argc, argv, i);
    if r != -999 { return r; }

    g_eprint("flexgit: '");
    g_eprint(cmd);
    g_eprintln("' is not a flexgit command. See 'flexgit --help'.");
    return 1;
}
