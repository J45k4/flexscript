// Git Remote Transport: Smart HTTP(S) via libs/http (OpenSSL TLS) and Local
// (file:// / path) transport for ls-remote, clone, fetch, pull, push, and remote config.

import "pktline.flex";
import "../http.flex";

// ---- Remote Configuration Helpers ----

fn git_remote_get_url(repo, name) {
    return git_config_get_file(g_path_join(git_repo_git_dir(repo), "config"), "remote", name, "url");
}

fn git_remote_add(repo, name, url) {
    let cfg = g_path_join(git_repo_git_dir(repo), "config");
    if git_remote_get_url(repo, name) {
        return g_set_err(g_strjoin2("remote already exists: ", name));
    }
    if git_config_set_file(cfg, "remote", name, "url", url) < 0 { return -1; }
    let fetch_spec = g_strjoin3("+refs/heads/*:refs/remotes/", name, "/*");
    return git_config_set_file(cfg, "remote", name, "fetch", fetch_spec);
}

fn git_remote_set_url(repo, name, url) {
    let cfg = g_path_join(git_repo_git_dir(repo), "config");
    return git_config_set_file(cfg, "remote", name, "url", url);
}

fn git_remote_remove(repo, name) {
    let cfg = g_path_join(git_repo_git_dir(repo), "config");
    if !git_remote_get_url(repo, name) {
        return g_set_err(g_strjoin2("no such remote: ", name));
    }
    return git_config_unset_section(cfg, "remote", name);
}

fn git_remote_list(repo) {
    let cfg = g_path_join(git_repo_git_dir(repo), "config");
    return git_config_list_subsections(cfg, "remote");
}

// ---- URL Classification & HTTP Basic Auth Extraction ----

fn gr_is_http_url(url) {
    return g_starts_with(url, "http://") || g_starts_with(url, "https://");
}

fn gr_local_path_from_url(url) {
    if g_starts_with(url, "file://") { return g_strdup(url + 7); }
    return g_strdup(url);
}

// Strips trailing '/' and extracts optional "user:pass@" userinfo into Basic Auth header.
// out2 (16 bytes): [0]=clean_url, [8]=auth_header_or_empty
fn gr_http_prepare_url(raw_url, out2) {
    let u = g_strip_trailing_slash(raw_url);
    let scheme_len = 7;
    if g_starts_with(u, "https://") { scheme_len = 8; }
    let rest = u + scheme_len;
    // Find '/' or end of authority
    let slash = g_strchr(rest, 47);
    let auth_end = rest + g_strlen(rest);
    if slash { auth_end = slash; }
    // Look for '@' within authority
    let at = 0;
    let p = rest;
    while p < auth_end {
        if load8(p) == 64 { at = p; }
        p = p + 1;
    }
    if at {
        let userinfo = g_strndup(rest, at - rest);
        let b64 = g_base64_encode(userinfo, g_strlen(userinfo));
        let clean = g_strjoin2(g_strndup(u, scheme_len), at + 1);
        store64(out2, clean);
        store64(out2 + 8, g_strjoin3("Authorization: Basic ", b64, "\r\n"));
        return 0;
    }
    store64(out2, u);
    store64(out2 + 8, "");
    return 0;
}

// Execute synchronous HTTP/HTTPS request via libs/http.
// Returns HTTP status code (>= 100) on completion, or -1 on transport error.
// Appends body to out_body, writes final redirected URL to out_final_url_p if nonzero.
fn gr_http_exec(method, url, extra_headers, body_ptr, body_len, allow_redirects, out_body, out_final_url_p) {
    let opts = http_client_options();
    if !opts { return g_set_err("http options allocation failed"); }
    store64(opts, 120000);      // 120s timeout
    store64(opts + 8, 67108864); // 64 MiB response limit
    store64(opts + 16, allow_redirects);

    let req = http_client_start(method, url, extra_headers, body_ptr, body_len, opts);
    http_client_options_free(opts);
    if !req {
        return g_set_err(http_client_message);
    }
    let wr = http_client_wait(req);
    let status = http_client_status(req);
    if wr < 0 {
        let emsg = http_client_error(req);
        if emsg { g_set_err(g_strdup(emsg)); } else { g_set_err("HTTP transport error"); }
        http_client_free(req);
        return -1;
    }
    g_buf_clear(out_body);
    let rsz = http_client_size(req);
    if rsz > 0 {
        g_buf_append(out_body, http_client_data(req), rsz);
    }
    if out_final_url_p {
        let fu = http_client_url(req);
        if fu { store64(out_final_url_p, g_strdup(fu)); }
        else { store64(out_final_url_p, g_strdup(url)); }
    }
    http_client_free(req);
    return status;
}

// Derive effective base repo URL from final redirected /info/refs?service=... URL
fn gr_base_from_info_refs(final_url, fallback_base) {
    let idx = g_strstr(final_url, "/info/refs");
    if idx {
        return g_strndup(final_url, idx - final_url);
    }
    return fallback_base;
}

// ---- Discovery (Smart HTTP & Local) ----

fn gr_discover_http(raw_url, service, out_refs, out_symref_p, out_caps_p, out_eff_base_p, out_auth_p) {
    let prep = g_alloc(16);
    gr_http_prepare_url(raw_url, prep);
    let base_url = load64(prep);
    let auth_hdr = load64(prep + 8);
    if out_auth_p { store64(out_auth_p, auth_hdr); }

    let disc_url = g_strjoin3(base_url, "/info/refs?service=", service);
    let hdrs = g_strjoin2("User-Agent: git/2.45.0 (flexgit)\r\nAccept: */*\r\n", auth_hdr);
    let redirs = 5;
    if g_strlen(auth_hdr) > 0 { redirs = 0; } // libs/http forbids auto-redirect with Authorization

    let resp = g_buf_new(8192);
    let final_url_p = g_alloc(8);
    let status = gr_http_exec("GET", disc_url, hdrs, 0, 0, redirs, resp, final_url_p);
    if status < 0 {
        g_buf_free(resp);
        return -1;
    }
    if status != 200 && status != 304 {
        g_buf_free(resp);
        return g_set_err(g_strjoin2("HTTP ref discovery failed with status ", g_i64_to_str(status)));
    }
    if out_eff_base_p {
        store64(out_eff_base_p, gr_base_from_info_refs(load64(final_url_p), base_url));
    }
    let rc = git_pkt_parse_refs(g_buf_data(resp), g_buf_len(resp), service, out_refs, out_symref_p, out_caps_p);
    g_buf_free(resp);
    return rc;
}

fn gr_discover_local(raw_url, out_refs, out_symref_p) {
    let path = gr_local_path_from_url(raw_url);
    let rrepo = git_repo_open(path);
    if !rrepo { return g_set_err(g_strjoin2("cannot open local repository: ", path)); }

    if out_symref_p { store64(out_symref_p, git_head_symref(rrepo)); }
    let head_oid = g_alloc(24);
    if git_head_resolve(rrepo, head_oid) {
        let rec = g_alloc(24);
        store64(rec, "HEAD");
        store64(rec + 8, head_oid);
        store64(rec + 16, 0);
        g_vec_push(out_refs, rec);
    }
    let refs = git_refs_list(rrepo, "refs/");
    let i = 0;
    while i < g_vec_len(refs) {
        let r = g_vec_get(refs, i);
        let rec = g_alloc(24);
        store64(rec, load64(r));
        store64(rec + 8, load64(r + 8));
        store64(rec + 16, 0);
        g_vec_push(out_refs, rec);
        i = i + 1;
    }
    g_vec_free(refs);
    return 0;
}

fn git_ls_remote(url, out_refs, out_symref_p) {
    if gr_is_http_url(url) {
        return gr_discover_http(url, "git-upload-pack", out_refs, out_symref_p, 0, 0, 0);
    }
    return gr_discover_local(url, out_refs, out_symref_p);
}

// ---- Fetch (Smart HTTP & Local) ----

fn gr_fetch_http(repo, raw_url, out_refs, out_symref_p) {
    let caps_p = g_alloc(8);
    let eff_base_p = g_alloc(8);
    let auth_p = g_alloc(8);
    if gr_discover_http(raw_url, "git-upload-pack", out_refs, out_symref_p, caps_p, eff_base_p, auth_p) < 0 {
        return -1;
    }
    let caps = load64(caps_p);
    let eff_base = load64(eff_base_p);
    let auth_hdr = load64(auth_p);

    // Collect unique want OIDs for HEAD, refs/heads/*, and refs/tags/* that we do NOT already have
    let wants = g_vec_new(32);
    let seen_w = g_oidset_new(64);
    let i = 0;
    while i < g_vec_len(out_refs) {
        let r = g_vec_get(out_refs, i);
        let rname = load64(r);
        let oid = load64(r + 8);
        let match_ref = g_streq(rname, "HEAD") || g_starts_with(rname, "refs/heads/") || g_starts_with(rname, "refs/tags/");
        if match_ref && !g_ends_with(rname, "^{}") && !g_oid_is_zero(oid) {
            if !git_odb_exists(repo, oid) && g_oidset_add(seen_w, oid) {
                g_vec_push(wants, oid);
            }
        }
        i = i + 1;
    }
    g_oidset_free(seen_w);

    if g_vec_len(wants) == 0 {
        g_vec_free(wants);
        return 0; // Already have all objects!
    }

    // Build upload-pack request body
    let req_body = g_buf_new(4096);
    let cap_str = g_buf_new(256);
    if git_caps_has(caps, "side-band-64k") { g_buf_puts(cap_str, " side-band-64k"); }
    else if git_caps_has(caps, "side-band") { g_buf_puts(cap_str, " side-band"); }
    if git_caps_has(caps, "ofs-delta") { g_buf_puts(cap_str, " ofs-delta"); }
    if git_caps_has(caps, "agent") { g_buf_puts(cap_str, " agent=flexgit/0.1"); }
    let req_caps = g_buf_to_str(cap_str);
    g_buf_free(cap_str);

    i = 0;
    while i < g_vec_len(wants) {
        let hex = g_oid_hex_alloc(g_vec_get(wants, i));
        if i == 0 && g_strlen(req_caps) > 0 {
            let line = g_strjoin3("want ", hex, g_strjoin2(req_caps, "\n"));
            git_pkt_write_str(req_body, line);
        } else {
            let line = g_strjoin3("want ", hex, "\n");
            git_pkt_write_str(req_body, line);
        }
        i = i + 1;
    }
    git_pkt_flush(req_body);

    // Send up to 64 local "have" commit tips so server sends minimal incremental pack
    let local_refs = git_refs_list(repo, "refs/");
    let seen_h = g_oidset_new(64);
    let hcount = 0;
    i = 0;
    while i < g_vec_len(local_refs) && hcount < 64 {
        let o = load64(g_vec_get(local_refs, i) + 8);
        if g_oidset_add(seen_h, o) {
            git_pkt_write_str(req_body, g_strjoin3("have ", g_oid_hex_alloc(o), "\n"));
            hcount = hcount + 1;
        }
        i = i + 1;
    }
    g_oidset_free(seen_h);
    g_vec_free(local_refs);
    git_pkt_write_str(req_body, "done\n");
    g_vec_free(wants);

    let post_url = g_strjoin2(eff_base, "/git-upload-pack");
    let hdrs = g_strjoin3(
        "User-Agent: git/2.45.0 (flexgit)\r\nContent-Type: application/x-git-upload-pack-request\r\nAccept: application/x-git-upload-pack-result\r\n",
        auth_hdr, ""
    );

    let resp = g_buf_new(65536);
    let status = gr_http_exec("POST", post_url, hdrs, g_buf_data(req_body), g_buf_len(req_body), 0, resp, 0);
    g_buf_free(req_body);
    if status < 0 {
        g_buf_free(resp);
        return -1;
    }
    if status != 200 {
        g_buf_free(resp);
        return g_set_err(g_strjoin2("git-upload-pack failed with HTTP ", g_i64_to_str(status)));
    }

    let pack_buf = g_buf_new(65536);
    let err_buf = g_buf_new(256);
    let rc = git_pkt_extract_pack(g_buf_data(resp), g_buf_len(resp), pack_buf, err_buf);
    g_buf_free(resp);
    g_buf_free(err_buf);
    if rc < 0 {
        g_buf_free(pack_buf);
        return -1;
    }

    if g_buf_len(pack_buf) >= 32 {
        rc = git_pack_index_and_install(repo, g_buf_data(pack_buf), g_buf_len(pack_buf), 0);
    }
    g_buf_free(pack_buf);
    return rc;
}

fn gr_fetch_local(repo, raw_url, out_refs, out_symref_p) {
    let path = gr_local_path_from_url(raw_url);
    let rrepo = git_repo_open(path);
    if !rrepo { return g_set_err(g_strjoin2("cannot open local repository: ", path)); }

    if gr_discover_local(raw_url, out_refs, out_symref_p) < 0 { return -1; }

    let wants = g_vec_new(32);
    let i = 0;
    while i < g_vec_len(out_refs) {
        let r = g_vec_get(out_refs, i);
        let rname = load64(r);
        let oid = load64(r + 8);
        let match_ref = g_streq(rname, "HEAD") || g_starts_with(rname, "refs/heads/") || g_starts_with(rname, "refs/tags/");
        if match_ref && !g_oid_is_zero(oid) && !git_odb_exists(repo, oid) {
            g_vec_push(wants, oid);
        }
        i = i + 1;
    }
    if g_vec_len(wants) == 0 {
        g_vec_free(wants);
        return 0;
    }

    // Have commits: local refs that also exist in remote repo
    let haves = g_vec_new(32);
    let lrefs = git_refs_list(repo, "refs/");
    i = 0;
    while i < g_vec_len(lrefs) {
        let o = load64(g_vec_get(lrefs, i) + 8);
        if git_odb_exists(rrepo, o) { g_vec_push(haves, o); }
        i = i + 1;
    }
    g_vec_free(lrefs);

    let objs = git_collect_objects(rrepo, wants, haves);
    g_vec_free(wants);
    g_vec_free(haves);

    if g_vec_len(objs) == 0 {
        g_vec_free(objs);
        return 0;
    }

    let pack_buf = g_buf_new(65536);
    let rc = git_pack_build(rrepo, objs, pack_buf);
    g_vec_free(objs);
    if rc < 0 {
        g_buf_free(pack_buf);
        return -1;
    }
    rc = git_pack_index_and_install(repo, g_buf_data(pack_buf), g_buf_len(pack_buf), 0);
    g_buf_free(pack_buf);
    return rc;
}

// Fetch from remote name (e.g. "origin") or direct URL.
// Updates refs/remotes/<remote>/<branch>, refs/tags/*, and FETCH_HEAD.
fn git_fetch(repo, remote_or_url, out_refs_opt, out_symref_opt) {
    if !remote_or_url || g_strlen(remote_or_url) == 0 { remote_or_url = "origin"; }
    let url = git_remote_get_url(repo, remote_or_url);
    let remote_name = 0;
    if url {
        remote_name = remote_or_url;
    } else {
        url = remote_or_url;
    }

    let rrefs = out_refs_opt;
    if !rrefs { rrefs = g_vec_new(32); }
    let sym_p = g_alloc(8);
    store64(sym_p, 0);

    let rc = 0;
    if gr_is_http_url(url) {
        rc = gr_fetch_http(repo, url, rrefs, sym_p);
    } else {
        rc = gr_fetch_local(repo, url, rrefs, sym_p);
    }
    if rc < 0 {
        if !out_refs_opt { g_vec_free(rrefs); }
        return -1;
    }
    if out_symref_opt { store64(out_symref_opt, load64(sym_p)); }

    // Update remote-tracking refs, tags, and FETCH_HEAD
    let fh_buf = g_buf_new(1024);
    let i = 0;
    while i < g_vec_len(rrefs) {
        let r = g_vec_get(rrefs, i);
        let rname = load64(r);
        let oid = load64(r + 8);
        if !g_ends_with(rname, "^{}") && !g_oid_is_zero(oid) {
            if g_starts_with(rname, "refs/heads/") {
                let bname = rname + 11;
                if remote_name {
                    let track = g_strjoin3("refs/remotes/", remote_name, g_strjoin2("/", bname));
                    git_ref_update(repo, track, oid, g_strjoin2("fetch ", remote_name));
                }
                g_buf_puts(fh_buf, g_oid_hex_alloc(oid));
                g_buf_puts(fh_buf, "\t\tbranch '");
                g_buf_puts(fh_buf, bname);
                g_buf_puts(fh_buf, "' of ");
                g_buf_puts(fh_buf, url);
                g_buf_push(fh_buf, 10);
            } else if g_starts_with(rname, "refs/tags/") {
                git_ref_update(repo, rname, oid, "fetch tag");
            }
        }
        i = i + 1;
    }
    if g_buf_len(fh_buf) > 0 {
        g_write_file(g_path_join(git_repo_git_dir(repo), "FETCH_HEAD"), g_buf_data(fh_buf), g_buf_len(fh_buf), 420);
    }
    g_buf_free(fh_buf);

    if remote_name && load64(sym_p) && g_starts_with(load64(sym_p), "refs/heads/") {
        let sym_target = g_strjoin3("refs/remotes/", remote_name, g_strjoin2("/", load64(sym_p) + 11));
        git_ref_update_sym(repo, g_strjoin3("refs/remotes/", remote_name, "/HEAD"), sym_target);
    }

    if !out_refs_opt { g_vec_free(rrefs); }
    return 0;
}

// ---- Clone ----

fn gr_default_clone_dir(url) {
    let u = g_strip_trailing_slash(url);
    let base = g_path_basename(u);
    if g_ends_with(base, ".git") && g_strlen(base) > 4 {
        base = g_strndup(base, g_strlen(base) - 4);
    }
    if g_strlen(base) == 0 { return "repo"; }
    return base;
}

fn git_clone(url, dest_dir, is_bare, branch_override) {
    if !dest_dir || g_strlen(dest_dir) == 0 {
        dest_dir = gr_default_clone_dir(url);
        if is_bare && !g_ends_with(dest_dir, ".git") {
            dest_dir = g_strjoin2(dest_dir, ".git");
        }
    }

    let repo = git_repo_init(dest_dir, is_bare, "master");
    if !repo { return 0; }
    if git_remote_add(repo, "origin", url) < 0 { return 0; }

    let rrefs = g_vec_new(32);
    let sym_p = g_alloc(8);
    if git_fetch(repo, "origin", rrefs, sym_p) < 0 {
        g_vec_free(rrefs);
        return 0;
    }

    // Determine default branch and target commit OID
    let target_ref = 0;
    let target_oid = 0;

    if branch_override && g_strlen(branch_override) > 0 {
        let want_ref = g_strjoin2("refs/heads/", branch_override);
        let i = 0;
        while i < g_vec_len(rrefs) && !target_oid {
            let r = g_vec_get(rrefs, i);
            if g_streq(load64(r), want_ref) {
                target_ref = want_ref;
                target_oid = load64(r + 8);
            }
            i = i + 1;
        }
    }

    if !target_oid && load64(sym_p) && g_starts_with(load64(sym_p), "refs/heads/") {
        let sym = load64(sym_p);
        let i = 0;
        while i < g_vec_len(rrefs) && !target_oid {
            let r = g_vec_get(rrefs, i);
            if g_streq(load64(r), sym) {
                target_ref = sym;
                target_oid = load64(r + 8);
            }
            i = i + 1;
        }
    }

    // Fallback: match HEAD OID against refs/heads/*
    if !target_oid {
        let head_oid = 0;
        let i = 0;
        while i < g_vec_len(rrefs) {
            let r = g_vec_get(rrefs, i);
            if g_streq(load64(r), "HEAD") { head_oid = load64(r + 8); }
            i = i + 1;
        }
        if head_oid {
            i = 0;
            while i < g_vec_len(rrefs) && !target_oid {
                let r = g_vec_get(rrefs, i);
                if g_starts_with(load64(r), "refs/heads/") && g_oid_eq(load64(r + 8), head_oid) {
                    target_ref = load64(r);
                    target_oid = load64(r + 8);
                }
                i = i + 1;
            }
        }
        // Still none? Pick first refs/heads/*
        if !target_oid {
            i = 0;
            while i < g_vec_len(rrefs) && !target_oid {
                let r = g_vec_get(rrefs, i);
                if g_starts_with(load64(r), "refs/heads/") {
                    target_ref = load64(r);
                    target_oid = load64(r + 8);
                }
                i = i + 1;
            }
        }
    }

    if is_bare {
        // Mirror all fetched branches into refs/heads/* for bare clone
        let i = 0;
        while i < g_vec_len(rrefs) {
            let r = g_vec_get(rrefs, i);
            let rname = load64(r);
            if g_starts_with(rname, "refs/heads/") {
                git_ref_update(repo, rname, load64(r + 8), "clone");
            }
            i = i + 1;
        }
        if target_ref { git_ref_update_sym(repo, "HEAD", target_ref); }
    } else if target_ref && target_oid {
        let bname = target_ref + 11;
        git_ref_update(repo, target_ref, target_oid, g_strjoin2("clone: from ", url));
        git_ref_update_sym(repo, "HEAD", target_ref);
        let cfg = g_path_join(git_repo_git_dir(repo), "config");
        git_config_set_file(cfg, "branch", bname, "remote", "origin");
        git_config_set_file(cfg, "branch", bname, "merge", target_ref);

        let cm = git_commit_read(repo, target_oid);
        if cm {
            if git_wt_checkout_tree(repo, load64(cm), 1) < 0 {
                g_vec_free(rrefs);
                return 0;
            }
        }
    }

    g_vec_free(rrefs);
    return repo;
}

// ---- Pull (fetch + merge) ----

fn git_pull(repo, remote_name, branch_name) {
    let sym = git_head_symref(repo);
    let cur_branch = 0;
    if sym && g_starts_with(sym, "refs/heads/") { cur_branch = sym + 11; }

    if !remote_name || g_strlen(remote_name) == 0 {
        if cur_branch {
            remote_name = git_config_get_file(g_path_join(git_repo_git_dir(repo), "config"), "branch", cur_branch, "remote");
        }
        if !remote_name { remote_name = "origin"; }
    }
    if !branch_name || g_strlen(branch_name) == 0 {
        if cur_branch {
            let mref = git_config_get_file(g_path_join(git_repo_git_dir(repo), "config"), "branch", cur_branch, "merge");
            if mref && g_starts_with(mref, "refs/heads/") { branch_name = mref + 11; }
            else { branch_name = cur_branch; }
        }
    }

    if git_fetch(repo, remote_name, 0, 0) < 0 { return -1; }
    if !branch_name { return g_set_err("no branch specified for pull"); }

    let track_ref = g_strjoin3("refs/remotes/", remote_name, g_strjoin2("/", branch_name));
    let target_oid = g_alloc(24);
    if !git_ref_resolve(repo, track_ref, target_oid) {
        return g_set_err(g_strjoin2("remote branch not found: ", branch_name));
    }

    // If HEAD is unborn, simply materialize and point current branch at fetched tip
    let head_oid = g_alloc(24);
    if !git_head_resolve(repo, head_oid) {
        let cm = git_commit_read(repo, target_oid);
        if !cm { return g_set_err("cannot read fetched commit"); }
        if git_wt_checkout_tree(repo, load64(cm), 0) < 0 { return -1; }
        let dst = "HEAD";
        if sym { dst = sym; }
        return git_ref_update(repo, dst, target_oid, "pull");
    }

    return git_merge(repo, track_ref, 0, 0);
}

// ---- Push (Smart HTTP git-receive-pack & Local) ----

fn gr_parse_push_refspec(repo, refspec, delete_mode, out_src_ref_p, out_dst_ref_p) {
    if !refspec || g_strlen(refspec) == 0 {
        let sym = git_head_symref(repo);
        if !sym { return g_set_err("cannot push detached HEAD without refspec"); }
        store64(out_src_ref_p, sym);
        store64(out_dst_ref_p, sym);
        return 0;
    }
    let colon = g_strchr(refspec, 58);
    if colon {
        let src = g_strndup(refspec, colon - refspec);
        let dst = g_strdup(colon + 1);
        if g_strlen(dst) > 0 && !g_starts_with(dst, "refs/") {
            dst = g_strjoin2("refs/heads/", dst);
        }
        store64(out_src_ref_p, src);
        store64(out_dst_ref_p, dst);
        return 0;
    }
    if delete_mode {
        let dst = refspec;
        if !g_starts_with(dst, "refs/") { dst = g_strjoin2("refs/heads/", dst); }
        store64(out_src_ref_p, "");
        store64(out_dst_ref_p, dst);
        return 0;
    }
    let full = refspec;
    if !g_starts_with(full, "refs/") {
        let dummy = g_alloc(24);
        if git_ref_resolve(repo, g_strjoin2("refs/tags/", refspec), dummy) {
            full = g_strjoin2("refs/tags/", refspec);
        } else {
            full = g_strjoin2("refs/heads/", refspec);
        }
    }
    store64(out_src_ref_p, full);
    store64(out_dst_ref_p, full);
    return 0;
}

fn gr_find_remote_ref_oid(rrefs, dst_ref, out20) {
    g_oid_zero(out20);
    let i = 0;
    while i < g_vec_len(rrefs) {
        let r = g_vec_get(rrefs, i);
        if g_streq(load64(r), dst_ref) {
            g_oid_copy(out20, load64(r + 8));
            return 1;
        }
        i = i + 1;
    }
    return 0;
}

fn gr_parse_receive_status(data, len) {
    let pos_p = g_alloc(8);
    let ptr_p = g_alloc(8);
    let plen_p = g_alloc(8);
    store64(pos_p, 0);
    while load64(pos_p) < len {
        let st = git_pkt_read(data, len, pos_p, ptr_p, plen_p);
        if st <= 0 { return 0; }
        let p = load64(ptr_p);
        let n = load64(plen_p);
        // Handle optional sideband wrapper if server used band 1
        if n > 1 && load8(p) == 1 {
            return gr_parse_receive_status(p + 1, n - 1);
        }
        if n > 1 && load8(p) == 3 {
            return g_set_err(g_strndup(p + 1, n - 1));
        }
        while n > 0 && (load8(p + n - 1) == 10 || load8(p + n - 1) == 13) { n = n - 1; }
        let line = g_strndup(p, n);
        if g_starts_with(line, "unpack ") && !g_streq(line, "unpack ok") {
            return g_set_err(line);
        }
        if g_starts_with(line, "ng ") {
            return g_set_err(g_strjoin2("remote rejected push: ", line + 3));
        }
    }
    return 0;
}

fn git_push(repo, remote_or_url, refspec, force, delete_mode) {
    if !remote_or_url || g_strlen(remote_or_url) == 0 { remote_or_url = "origin"; }
    let url = git_remote_get_url(repo, remote_or_url);
    let remote_name = 0;
    if url { remote_name = remote_or_url; } else { url = remote_or_url; }

    let src_p = g_alloc(8);
    let dst_p = g_alloc(8);
    if gr_parse_push_refspec(repo, refspec, delete_mode, src_p, dst_p) < 0 { return -1; }
    let src_ref = load64(src_p);
    let dst_ref = load64(dst_p);
    let is_delete = delete_mode || g_strlen(src_ref) == 0;

    let new_oid = g_alloc(24);
    g_oid_zero(new_oid);
    if !is_delete {
        if git_rev_parse(repo, src_ref, new_oid) < 0 {
            return g_set_err(g_strjoin2("src refspec does not match any ref: ", src_ref));
        }
    }

    if !gr_is_http_url(url) {
        // Local repository push
        let rpath = gr_local_path_from_url(url);
        let rrepo = git_repo_open(rpath);
        if !rrepo { return g_set_err(g_strjoin2("cannot open remote repository: ", rpath)); }
        let old_oid = g_alloc(24);
        let has_old = git_ref_resolve(rrepo, dst_ref, old_oid);
        if is_delete {
            if !has_old { return g_set_err("remote ref does not exist"); }
            if git_ref_delete(rrepo, dst_ref) < 0 { return -1; }
            return 0;
        }
        if has_old && g_oid_eq(old_oid, new_oid) {
            g_println("Everything up-to-date");
            return 0;
        }
        if has_old && !force && git_odb_exists(repo, old_oid) && !git_is_ancestor(repo, old_oid, new_oid) {
            return g_set_err("non-fast-forward update rejected (use --force to override)");
        }
        // Build pack of objects remote lacks
        let wants = g_vec_new(4);
        g_vec_push(wants, new_oid);
        let haves = g_vec_new(32);
        let rrefs = git_refs_list(rrepo, "refs/");
        let i = 0;
        while i < g_vec_len(rrefs) {
            let o = load64(g_vec_get(rrefs, i) + 8);
            if git_odb_exists(repo, o) { g_vec_push(haves, o); }
            i = i + 1;
        }
        g_vec_free(rrefs);
        let objs = git_collect_objects(repo, wants, haves);
        g_vec_free(wants);
        g_vec_free(haves);

        if g_vec_len(objs) > 0 {
            let pbuf = g_buf_new(65536);
            let rc = git_pack_build(repo, objs, pbuf);
            g_vec_free(objs);
            if rc < 0 { g_buf_free(pbuf); return -1; }
            rc = git_pack_index_and_install(rrepo, g_buf_data(pbuf), g_buf_len(pbuf), 0);
            g_buf_free(pbuf);
            if rc < 0 { return -1; }
        } else {
            g_vec_free(objs);
        }
        if git_ref_update(rrepo, dst_ref, new_oid, "push") < 0 { return -1; }
        if remote_name && g_starts_with(dst_ref, "refs/heads/") {
            let track = g_strjoin3("refs/remotes/", remote_name, g_strjoin2("/", dst_ref + 11));
            git_ref_update(repo, track, new_oid, "update by push");
        }
        return 0;
    }

    // Smart HTTP(S) push via git-receive-pack
    let rrefs = g_vec_new(32);
    let caps_p = g_alloc(8);
    let eff_base_p = g_alloc(8);
    let auth_p = g_alloc(8);
    if gr_discover_http(url, "git-receive-pack", rrefs, 0, caps_p, eff_base_p, auth_p) < 0 {
        g_vec_free(rrefs);
        return -1;
    }
    let caps = load64(caps_p);
    let eff_base = load64(eff_base_p);
    let auth_hdr = load64(auth_p);

    let old_oid = g_alloc(24);
    let has_old = gr_find_remote_ref_oid(rrefs, dst_ref, old_oid);
    if !is_delete && has_old && g_oid_eq(old_oid, new_oid) {
        g_vec_free(rrefs);
        g_println("Everything up-to-date");
        return 0;
    }
    if !is_delete && has_old && !force && git_odb_exists(repo, old_oid) && !git_is_ancestor(repo, old_oid, new_oid) {
        g_vec_free(rrefs);
        return g_set_err("non-fast-forward update rejected (use --force to override)");
    }

    // Build receive-pack request body: pkt-line command + flush + packfile (if non-delete)
    let req_body = g_buf_new(65536);
    let cmd = g_buf_new(256);
    g_buf_puts(cmd, g_oid_hex_alloc(old_oid));
    g_buf_push(cmd, 32);
    g_buf_puts(cmd, g_oid_hex_alloc(new_oid));
    g_buf_push(cmd, 32);
    g_buf_puts(cmd, dst_ref);
    g_buf_push(cmd, 0);
    if git_caps_has(caps, "report-status") { g_buf_puts(cmd, " report-status"); }
    if git_caps_has(caps, "agent") { g_buf_puts(cmd, " agent=flexgit/0.1"); }
    g_buf_push(cmd, 10);
    git_pkt_write(req_body, g_buf_data(cmd), g_buf_len(cmd));
    g_buf_free(cmd);
    git_pkt_flush(req_body);

    if !is_delete {
        let wants = g_vec_new(4);
        g_vec_push(wants, new_oid);
        let haves = g_vec_new(32);
        let i = 0;
        while i < g_vec_len(rrefs) {
            let o = load64(g_vec_get(rrefs, i) + 8);
            if !g_oid_is_zero(o) && git_odb_exists(repo, o) { g_vec_push(haves, o); }
            i = i + 1;
        }
        let objs = git_collect_objects(repo, wants, haves);
        g_vec_free(wants);
        g_vec_free(haves);

        let pbuf = g_buf_new(65536);
        let rc = git_pack_build(repo, objs, pbuf);
        g_vec_free(objs);
        if rc < 0 {
            g_buf_free(pbuf);
            g_buf_free(req_body);
            g_vec_free(rrefs);
            return -1;
        }
        g_buf_append(req_body, g_buf_data(pbuf), g_buf_len(pbuf));
        g_buf_free(pbuf);
    }
    g_vec_free(rrefs);

    let post_url = g_strjoin2(eff_base, "/git-receive-pack");
    let hdrs = g_strjoin3(
        "User-Agent: git/2.45.0 (flexgit)\r\nContent-Type: application/x-git-receive-pack-request\r\nAccept: application/x-git-receive-pack-result\r\n",
        auth_hdr, ""
    );

    let resp = g_buf_new(4096);
    let status = gr_http_exec("POST", post_url, hdrs, g_buf_data(req_body), g_buf_len(req_body), 0, resp, 0);
    g_buf_free(req_body);
    if status < 0 {
        g_buf_free(resp);
        return -1;
    }
    if status != 200 {
        g_buf_free(resp);
        return g_set_err(g_strjoin2("git-receive-pack failed with HTTP ", g_i64_to_str(status)));
    }
    let rc = gr_parse_receive_status(g_buf_data(resp), g_buf_len(resp));
    g_buf_free(resp);
    if rc < 0 { return -1; }

    if !is_delete && remote_name && g_starts_with(dst_ref, "refs/heads/") {
        let track = g_strjoin3("refs/remotes/", remote_name, g_strjoin2("/", dst_ref + 11));
        git_ref_update(repo, track, new_oid, "update by push");
    }
    return 0;
}
