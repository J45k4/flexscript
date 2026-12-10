// Git Remote Transport: Protocol v2 (ls-refs + fetch) with automatic Protocol v1
// fallback over Smart HTTP(S) and Local (file:// / path) transport.
// Supports shallow clone (--depth), lazy deepening (--deepen / --unshallow),
// partial clone (--filter=blob:none / blob:limit=<N>), --no-checkout, and streaming push.

import "merge.flex";

// ---- Discovery (Protocol v2 with Protocol v1 fallback & Local) ----

fn gr_discover_http_ex(raw_url, service, ref_prefixes_opt, out_refs, out_symref_p, out_caps_p, out_is_v2_p, out_eff_base_p, out_auth_p) {
    if out_is_v2_p { store64(out_is_v2_p, 0); }
    let prep = g_alloc(16);
    gr_http_prepare_url(raw_url, prep);
    let base_url = load64(prep);
    let auth_hdr = load64(prep + 8);
    if out_auth_p { store64(out_auth_p, auth_hdr); }

    let try_v2 = g_streq(service, "git-upload-pack");

    // Fast 1-RTT Protocol v2 discovery: try direct POST /git-upload-pack `command=ls-refs` first!
    // Saves an entire TCP+TLS handshake and HTTP GET /info/refs round-trip on GitHub/GitLab/git-http-backend.
    // Falls back seamlessly to GET /info/refs on redirects, empty repos, or Protocol v1 servers.
    if try_v2 {
        let lreq = g_buf_new(512);
        git_pkt_write_str(lreq, "command=ls-refs\n");
        git_pkt_write_str(lreq, "agent=flexgit/0.1\n");
        git_pkt_delim(lreq);
        git_pkt_write_str(lreq, "peel\n");
        git_pkt_write_str(lreq, "symrefs\n");
        if ref_prefixes_opt && g_vec_len(ref_prefixes_opt) > 0 {
            let pi = 0;
            while pi < g_vec_len(ref_prefixes_opt) {
                git_pkt_write_str(lreq, g_strjoin3("ref-prefix ", g_vec_get(ref_prefixes_opt, pi), "\n"));
                pi = pi + 1;
            }
        }
        git_pkt_flush(lreq);

        let lurl = g_strjoin2(base_url, "/git-upload-pack");
        let lhdrs = g_strjoin2(
            "User-Agent: git/2.45.0 (flexgit)\r\nGit-Protocol: version=2\r\nContent-Type: application/x-git-upload-pack-request\r\nAccept: application/x-git-upload-pack-result\r\n",
            auth_hdr
        );
        let lresp = g_buf_new(8192);
        let lstatus = gr_http_exec("POST", lurl, lhdrs, g_buf_data(lreq), g_buf_len(lreq), 0, lresp, 0);
        g_buf_free(lreq);
        if lstatus == 200 && g_buf_len(lresp) >= 4 {
            let saved_n = g_vec_len(out_refs);
            if git_pkt_parse_v2_ls_refs(g_buf_data(lresp), g_buf_len(lresp), out_refs, out_symref_p) == 0 && g_vec_len(out_refs) > saved_n {
                g_buf_free(lresp);
                if out_is_v2_p { store64(out_is_v2_p, 1); }
                if out_caps_p { store64(out_caps_p, 0); }
                if out_eff_base_p { store64(out_eff_base_p, base_url); }
                return 0;
            }
            store64(out_refs + 8, saved_n);
        }
        g_buf_free(lresp);
        g_clear_err();
    }

    let disc_url = g_strjoin3(base_url, "/info/refs?service=", service);
    let hdrs = 0;
    if try_v2 {
        hdrs = g_strjoin2("User-Agent: git/2.45.0 (flexgit)\r\nGit-Protocol: version=2\r\nAccept: */*\r\n", auth_hdr);
    } else {
        hdrs = g_strjoin2("User-Agent: git/2.45.0 (flexgit)\r\nAccept: */*\r\n", auth_hdr);
    }
    let redirs = 5;
    if g_strlen(auth_hdr) > 0 { redirs = 0; }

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
    let eff_base = gr_base_from_info_refs(load64(final_url_p), base_url);
    if out_eff_base_p { store64(out_eff_base_p, eff_base); }

    if try_v2 {
        let is_v2_p = g_alloc(8);
        let v2_caps_p = g_alloc(8);
        if git_pkt_parse_v2_caps(g_buf_data(resp), g_buf_len(resp), is_v2_p, v2_caps_p) {
            g_buf_free(resp);
            if out_is_v2_p { store64(out_is_v2_p, 1); }
            if out_caps_p { store64(out_caps_p, load64(v2_caps_p)); }

            // Protocol v2: run POST /git-upload-pack `command=ls-refs`
            let lreq = g_buf_new(512);
            git_pkt_write_str(lreq, "command=ls-refs\n");
            git_pkt_write_str(lreq, "agent=flexgit/0.1\n");
            git_pkt_delim(lreq);
            git_pkt_write_str(lreq, "peel\n");
            git_pkt_write_str(lreq, "symrefs\n");
            if ref_prefixes_opt && g_vec_len(ref_prefixes_opt) > 0 {
                let pi = 0;
                while pi < g_vec_len(ref_prefixes_opt) {
                    git_pkt_write_str(lreq, g_strjoin3("ref-prefix ", g_vec_get(ref_prefixes_opt, pi), "\n"));
                    pi = pi + 1;
                }
            }
            git_pkt_flush(lreq);

            let lurl = g_strjoin2(eff_base, "/git-upload-pack");
            let lhdrs = g_strjoin2(
                "User-Agent: git/2.45.0 (flexgit)\r\nGit-Protocol: version=2\r\nContent-Type: application/x-git-upload-pack-request\r\nAccept: application/x-git-upload-pack-result\r\n",
                auth_hdr
            );
            let lresp = g_buf_new(8192);
            let lstatus = gr_http_exec("POST", lurl, lhdrs, g_buf_data(lreq), g_buf_len(lreq), 0, lresp, 0);
            g_buf_free(lreq);
            if lstatus < 0 {
                g_buf_free(lresp);
                return -1;
            }
            if lstatus != 200 {
                g_buf_free(lresp);
                return g_set_err(g_strjoin2("Protocol v2 ls-refs failed with HTTP ", g_i64_to_str(lstatus)));
            }
            let rc = git_pkt_parse_v2_ls_refs(g_buf_data(lresp), g_buf_len(lresp), out_refs, out_symref_p);
            g_buf_free(lresp);
            return rc;
        }
    }

    let rc = git_pkt_parse_refs(g_buf_data(resp), g_buf_len(resp), service, out_refs, out_symref_p, out_caps_p);
    g_buf_free(resp);
    return rc;
}

fn gr_discover_http(raw_url, service, out_refs, out_symref_p, out_caps_p, out_eff_base_p, out_auth_p) {
    return gr_discover_http_ex(raw_url, service, 0, out_refs, out_symref_p, out_caps_p, 0, out_eff_base_p, out_auth_p);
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
        return gr_discover_http_ex(url, "git-upload-pack", 0, out_refs, out_symref_p, 0, 0, 0, 0);
    }
    return gr_discover_local(url, out_refs, out_symref_p);
}

// ---- Fetch (Smart HTTP v2/v1 & Local) ----
// Fetch options struct `fopts` (64 bytes):
//  [0]=depth (>0 for --depth)
//  [8]=deepen (>0 for --deepen)
//  [16]=unshallow (0/1)
//  [24]=single_branch (0/1)
//  [32]=branch_override (str or 0)
//  [40]=filter_spec (str or 0)
//  [48]=refspecs_vec (g_vec of str or 0)
//  [56]=is_promisor (0/1)

fn gr_pick_single_want(out_refs, symref, branch_override) {
    if branch_override && g_strlen(branch_override) > 0 {
        let want_h = g_strjoin2("refs/heads/", branch_override);
        let want_t = g_strjoin2("refs/tags/", branch_override);
        let i = 0;
        while i < g_vec_len(out_refs) {
            let r = g_vec_get(out_refs, i);
            let rn = load64(r);
            if g_streq(rn, want_h) || g_streq(rn, want_t) || g_streq(rn, branch_override) {
                return load64(r + 8);
            }
            i = i + 1;
        }
    }
    if symref && g_strlen(symref) > 0 {
        let i = 0;
        while i < g_vec_len(out_refs) {
            let r = g_vec_get(out_refs, i);
            if g_streq(load64(r), symref) { return load64(r + 8); }
            i = i + 1;
        }
    }
    let i = 0;
    while i < g_vec_len(out_refs) {
        let r = g_vec_get(out_refs, i);
        if g_streq(load64(r), "HEAD") { return load64(r + 8); }
        i = i + 1;
    }
    i = 0;
    while i < g_vec_len(out_refs) {
        let r = g_vec_get(out_refs, i);
        if g_starts_with(load64(r), "refs/heads/") { return load64(r + 8); }
        i = i + 1;
    }
    return 0;
}

fn gr_is_hex40(s) {
    if !s || g_strlen(s) != 40 { return 0; }
    let i = 0;
    while i < 40 {
        if g_hex_val(load8(s + i)) < 0 { return 0; }
        i = i + 1;
    }
    return 1;
}

// Resolve explicit fetch refspecs (branch, tag, refs/..., src:dst, or raw 40-hex OID) into wants!
fn gr_collect_refspec_wants(repo, out_refs, refspecs_vec, is_shallow_op, wants, seen_w) {
    let i = 0;
    while i < g_vec_len(refspecs_vec) {
        let spec = g_vec_get(refspecs_vec, i);
        let src = spec;
        if load8(src) == 43 { src = src + 1; } // strip leading '+'
        let colon = g_strchr(src, 58);
        if colon { src = g_strndup(src, colon - src); }

        if gr_is_hex40(src) {
            let oid = g_alloc(24);
            if g_hex_to_oid(src, oid) {
                if (is_shallow_op || !git_odb_exists(repo, oid)) && g_oidset_add(seen_w, oid) {
                    g_vec_push(wants, oid);
                }
            }
        } else {
            let wh = g_strjoin2("refs/heads/", src);
            let wt = g_strjoin2("refs/tags/", src);
            let matched = 0;
            let k = 0;
            while k < g_vec_len(out_refs) {
                let r = g_vec_get(out_refs, k);
                let rn = load64(r);
                let oid = load64(r + 8);
                if (g_streq(rn, src) || g_streq(rn, wh) || g_streq(rn, wt)) && !g_oid_is_zero(oid) {
                    matched = 1;
                    if (is_shallow_op || !git_odb_exists(repo, oid)) && g_oidset_add(seen_w, oid) {
                        g_vec_push(wants, oid);
                    }
                }
                k = k + 1;
            }
            if !matched {
                return g_set_err(g_strjoin2("couldn't find remote ref ", src));
            }
        }
        i = i + 1;
    }
    return 0;
}

fn gr_build_ls_prefixes(single_branch, branch_override, refspecs_vec) {
    let pre = g_vec_new(8);
    g_vec_push(pre, "HEAD");
    if refspecs_vec && g_vec_len(refspecs_vec) > 0 {
        let i = 0;
        while i < g_vec_len(refspecs_vec) {
            let src = g_vec_get(refspecs_vec, i);
            if load8(src) == 43 { src = src + 1; }
            let colon = g_strchr(src, 58);
            if colon { src = g_strndup(src, colon - src); }
            if !gr_is_hex40(src) {
                if g_starts_with(src, "refs/") { g_vec_push(pre, src); }
                else {
                    g_vec_push(pre, g_strjoin2("refs/heads/", src));
                    g_vec_push(pre, g_strjoin2("refs/tags/", src));
                }
            }
            i = i + 1;
        }
        return pre;
    }
    if single_branch && branch_override && g_strlen(branch_override) > 0 {
        g_vec_push(pre, g_strjoin2("refs/heads/", branch_override));
        g_vec_push(pre, g_strjoin2("refs/tags/", branch_override));
        return pre;
    }
    g_vec_push(pre, "refs/heads/");
    if !single_branch { g_vec_push(pre, "refs/tags/"); }
    return pre;
}

fn gr_fetch_http_opts(repo, raw_url, fopts, out_refs, out_symref_p) {
    let depth = load64(fopts + 0);
    let deepen = load64(fopts + 8);
    let unshallow = load64(fopts + 16);
    let single_branch = load64(fopts + 24);
    let branch_override = load64(fopts + 32);
    let filter_spec = load64(fopts + 40);
    let refspecs_vec = load64(fopts + 48);
    let is_promisor = load64(fopts + 56);
    let is_shallow_op = (depth > 0 || deepen > 0 || unshallow);

    let pre = gr_build_ls_prefixes(single_branch || is_shallow_op, branch_override, refspecs_vec);
    let caps_p = g_alloc(8);
    let is_v2_p = g_alloc(8);
    let eff_base_p = g_alloc(8);
    let auth_p = g_alloc(8);
    if gr_discover_http_ex(raw_url, "git-upload-pack", pre, out_refs, out_symref_p, caps_p, is_v2_p, eff_base_p, auth_p) < 0 {
        g_vec_free(pre);
        return -1;
    }
    g_vec_free(pre);

    let caps = load64(caps_p);
    let is_v2 = load64(is_v2_p);
    let eff_base = load64(eff_base_p);
    let auth_hdr = load64(auth_p);
    let symref = 0;
    if out_symref_p { symref = load64(out_symref_p); }

    // Cache discovered endpoint for any immediate promisor fetches in this process
    if is_promisor {
        gp_prom_url_raw = g_strdup(raw_url);
        gp_prom_url_eff = eff_base;
        gp_prom_auth = auth_hdr;
        gp_prom_is_v2 = is_v2;
    }

    let wants = g_vec_new(32);
    let seen_w = g_oidset_new(64);
    if refspecs_vec && g_vec_len(refspecs_vec) > 0 {
        if gr_collect_refspec_wants(repo, out_refs, refspecs_vec, is_shallow_op, wants, seen_w) < 0 {
            g_oidset_free(seen_w); g_vec_free(wants);
            return -1;
        }
    } else if single_branch || is_shallow_op {
        let eff_br = branch_override;
        if !eff_br {
            let hs = git_head_symref(repo);
            if hs && g_starts_with(hs, "refs/heads/") { eff_br = hs + 11; }
        }
        let w = gr_pick_single_want(out_refs, symref, eff_br);
        if !w { w = gr_pick_single_want(out_refs, symref, 0); }
        if w && !g_oid_is_zero(w) && (is_shallow_op || !git_odb_exists(repo, w)) {
            if g_oidset_add(seen_w, w) { g_vec_push(wants, w); }
        }
    } else {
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
    }
    g_oidset_free(seen_w);

    if g_vec_len(wants) == 0 {
        g_vec_free(wants);
        return 0;
    }

    let existing_shallow = gr_read_shallow_oids(repo);
    if unshallow && g_vec_len(existing_shallow) == 0 {
        g_vec_free(existing_shallow);
        g_vec_free(wants);
        return 0; // Already a complete (non-shallow) repository!
    }

    // Collect local "have" commit tips (up to 64)
    let local_refs = git_refs_list(repo, "refs/");
    let haves = g_vec_new(32);
    let seen_h = g_oidset_new(64);
    let i = 0;
    while i < g_vec_len(local_refs) && g_vec_len(haves) < 64 {
        let o = load64(g_vec_get(local_refs, i) + 8);
        if !g_oid_is_zero(o) && git_odb_exists(repo, o) && g_oidset_add(seen_h, o) {
            g_vec_push(haves, o);
        }
        i = i + 1;
    }
    g_oidset_free(seen_h);
    g_vec_free(local_refs);

    let req_body = g_buf_new(4096);
    if is_v2 {
        git_pkt_write_str(req_body, "command=fetch\n");
        git_pkt_write_str(req_body, "agent=flexgit/0.1\n");
        git_pkt_delim(req_body);
        git_pkt_write_str(req_body, "ofs-delta\n");
        git_pkt_write_str(req_body, "no-progress\n");
        if g_vec_len(haves) > 0 { git_pkt_write_str(req_body, "thin-pack\n"); }
        if filter_spec && g_strlen(filter_spec) > 0 {
            if caps && g_strlen(caps) > 0 && !git_v2_caps_has(caps, "fetch", "filter") {
                g_buf_free(req_body); g_vec_free(wants); g_vec_free(haves); g_vec_free(existing_shallow);
                return g_set_err("remote server does not support --filter (uploadpack.allowFilter)");
            }
            git_pkt_write_str(req_body, g_strjoin3("filter ", filter_spec, "\n"));
        }
        i = 0;
        while i < g_vec_len(existing_shallow) {
            git_pkt_write_str(req_body, g_strjoin3("shallow ", g_vec_get(existing_shallow, i), "\n"));
            i = i + 1;
        }
        if depth > 0 {
            git_pkt_write_str(req_body, g_strjoin3("deepen ", g_i64_to_str(depth), "\n"));
        } else if deepen > 0 {
            git_pkt_write_str(req_body, g_strjoin3("deepen ", g_i64_to_str(deepen), "\n"));
            git_pkt_write_str(req_body, "deepen-relative\n");
        } else if unshallow {
            git_pkt_write_str(req_body, "deepen 2147483647\n");
        }
        i = 0;
        while i < g_vec_len(wants) {
            git_pkt_write_str(req_body, g_strjoin3("want ", g_oid_hex_alloc(g_vec_get(wants, i)), "\n"));
            i = i + 1;
        }
        i = 0;
        while i < g_vec_len(haves) {
            git_pkt_write_str(req_body, g_strjoin3("have ", g_oid_hex_alloc(g_vec_get(haves, i)), "\n"));
            i = i + 1;
        }
        git_pkt_write_str(req_body, "done\n");
        git_pkt_flush(req_body);
    } else {
        // Protocol v1 fallback
        let cap_str = g_buf_new(256);
        if git_caps_has(caps, "side-band-64k") { g_buf_puts(cap_str, " side-band-64k"); }
        else if git_caps_has(caps, "side-band") { g_buf_puts(cap_str, " side-band"); }
        if git_caps_has(caps, "ofs-delta") { g_buf_puts(cap_str, " ofs-delta"); }
        if git_caps_has(caps, "no-progress") { g_buf_puts(cap_str, " no-progress"); }
        if g_vec_len(haves) > 0 && git_caps_has(caps, "thin-pack") { g_buf_puts(cap_str, " thin-pack"); }
        if deepen > 0 && git_caps_has(caps, "deepen-relative") { g_buf_puts(cap_str, " deepen-relative"); }
        if filter_spec && g_strlen(filter_spec) > 0 && git_caps_has(caps, "filter") { g_buf_puts(cap_str, " filter"); }
        if git_caps_has(caps, "agent") { g_buf_puts(cap_str, " agent=flexgit/0.1"); }
        let req_caps = g_buf_to_str(cap_str);
        g_buf_free(cap_str);

        i = 0;
        while i < g_vec_len(wants) {
            let hex = g_oid_hex_alloc(g_vec_get(wants, i));
            if i == 0 && g_strlen(req_caps) > 0 {
                git_pkt_write_str(req_body, g_strjoin3("want ", hex, g_strjoin2(req_caps, "\n")));
            } else {
                git_pkt_write_str(req_body, g_strjoin3("want ", hex, "\n"));
            }
            i = i + 1;
        }
        i = 0;
        while i < g_vec_len(existing_shallow) {
            git_pkt_write_str(req_body, g_strjoin3("shallow ", g_vec_get(existing_shallow, i), "\n"));
            i = i + 1;
        }
        if depth > 0 {
            git_pkt_write_str(req_body, g_strjoin3("deepen ", g_i64_to_str(depth), "\n"));
        } else if deepen > 0 {
            git_pkt_write_str(req_body, g_strjoin3("deepen ", g_i64_to_str(deepen), "\n"));
        } else if unshallow {
            git_pkt_write_str(req_body, "deepen 2147483647\n");
        }
        if filter_spec && g_strlen(filter_spec) > 0 {
            git_pkt_write_str(req_body, g_strjoin3("filter ", filter_spec, "\n"));
        }
        git_pkt_flush(req_body);
        i = 0;
        while i < g_vec_len(haves) {
            git_pkt_write_str(req_body, g_strjoin3("have ", g_oid_hex_alloc(g_vec_get(haves, i)), "\n"));
            i = i + 1;
        }
        git_pkt_write_str(req_body, "done\n");
    }
    g_vec_free(wants);
    g_vec_free(haves);
    g_vec_free(existing_shallow);

    let post_url = g_strjoin2(eff_base, "/git-upload-pack");
    let pack_dir = g_path_join(git_repo_odb_dir(repo), "pack");
    g_mkdir_p(pack_dir, 493);
    let pid = syscall(39, 0, 0, 0, 0, 0, 0);
    let tmp_pack = g_path_join(pack_dir, g_strjoin2("tmp_pack_", g_i64_to_str(pid)));
    let shallow_add = g_vec_new(8);
    let shallow_rem = g_vec_new(8);
    let pack_oid = g_alloc(24);
    g_oid_zero(pack_oid);

    let rc = gr_http_stream_upload_pack(repo, post_url, auth_hdr, is_v2,
        g_buf_data(req_body), g_buf_len(req_body), tmp_pack, shallow_add, shallow_rem, pack_oid);
    g_buf_free(req_body);
    if rc < 0 {
        g_vec_free(shallow_add); g_vec_free(shallow_rem);
        g_unlink(tmp_pack);
        return -1;
    }
    if is_promisor { git_promisor_mark_pack(repo, pack_oid); }
    if g_vec_len(shallow_add) > 0 || g_vec_len(shallow_rem) > 0 {
        rc = gr_write_shallow_file(repo, shallow_add, shallow_rem);
    }
    g_vec_free(shallow_add);
    g_vec_free(shallow_rem);
    return rc;
}

fn gr_fetch_local_opts(repo, raw_url, fopts, out_refs, out_symref_p) {
    let depth = load64(fopts + 0);
    let deepen = load64(fopts + 8);
    let unshallow = load64(fopts + 16);
    let single_branch = load64(fopts + 24);
    let branch_override = load64(fopts + 32);
    let filter_spec = load64(fopts + 40);
    let refspecs_vec = load64(fopts + 48);
    let is_promisor = load64(fopts + 56);
    let is_shallow_op = (depth > 0 || deepen > 0 || unshallow);

    let path = gr_local_path_from_url(raw_url);
    let rrepo = git_repo_open(path);
    if !rrepo { return g_set_err(g_strjoin2("cannot open local repository: ", path)); }

    if gr_discover_local(raw_url, out_refs, out_symref_p) < 0 { return -1; }
    let symref = 0;
    if out_symref_p { symref = load64(out_symref_p); }

    let wants = g_vec_new(32);
    let seen_w = g_oidset_new(64);
    if refspecs_vec && g_vec_len(refspecs_vec) > 0 {
        if gr_collect_refspec_wants(repo, out_refs, refspecs_vec, is_shallow_op, wants, seen_w) < 0 {
            g_oidset_free(seen_w); g_vec_free(wants);
            return -1;
        }
    } else if single_branch || is_shallow_op {
        let eff_br = branch_override;
        if !eff_br {
            let hs = git_head_symref(repo);
            if hs && g_starts_with(hs, "refs/heads/") { eff_br = hs + 11; }
        }
        let w = gr_pick_single_want(out_refs, symref, eff_br);
        if !w { w = gr_pick_single_want(out_refs, symref, 0); }
        if w && !g_oid_is_zero(w) && (is_shallow_op || !git_odb_exists(repo, w)) {
            if g_oidset_add(seen_w, w) { g_vec_push(wants, w); }
        }
    } else {
        let i = 0;
        while i < g_vec_len(out_refs) {
            let r = g_vec_get(out_refs, i);
            let rname = load64(r);
            let oid = load64(r + 8);
            let match_ref = g_streq(rname, "HEAD") || g_starts_with(rname, "refs/heads/") || g_starts_with(rname, "refs/tags/");
            if match_ref && !g_oid_is_zero(oid) && !git_odb_exists(repo, oid) && g_oidset_add(seen_w, oid) {
                g_vec_push(wants, oid);
            }
            i = i + 1;
        }
    }
    g_oidset_free(seen_w);
    if g_vec_len(wants) == 0 {
        g_vec_free(wants);
        return 0;
    }

    let existing_shallow = gr_read_shallow_oids(repo);
    let haves = g_vec_new(32);
    let lrefs = git_refs_list(repo, "refs/");
    let i = 0;
    while i < g_vec_len(lrefs) {
        let o = load64(g_vec_get(lrefs, i) + 8);
        if git_odb_exists(rrepo, o) { g_vec_push(haves, o); }
        i = i + 1;
    }
    g_vec_free(lrefs);

    let shallow_add = g_vec_new(8);
    let shallow_rem = g_vec_new(8);
    let objs = git_collect_objects_ex(rrepo, wants, haves, depth, deepen, unshallow,
        existing_shallow, filter_spec, shallow_add, shallow_rem);
    g_vec_free(wants);
    g_vec_free(haves);
    g_vec_free(existing_shallow);

    // Filter out objects already present in local repo!
    let send_objs = g_vec_new(g_vec_len(objs) + 4);
    i = 0;
    while i < g_vec_len(objs) {
        let o = g_vec_get(objs, i);
        if !git_odb_exists(repo, o) { g_vec_push(send_objs, o); }
        i = i + 1;
    }
    g_vec_free(objs);

    let rc = 0;
    if g_vec_len(send_objs) > 0 {
        let pack_dir = g_path_join(git_repo_odb_dir(repo), "pack");
        g_mkdir_p(pack_dir, 493);
        let pid = syscall(39, 0, 0, 0, 0, 0, 0);
        let tmp_pack = g_path_join(pack_dir, g_strjoin2("tmp_local_pack_", g_i64_to_str(pid)));
        let pfd = syscall(2, tmp_pack, 577, 420, 0, 0, 0);
        if pfd < 0 {
            g_vec_free(send_objs); g_vec_free(shallow_add); g_vec_free(shallow_rem);
            return g_set_err("cannot create temp packfile");
        }
        rc = git_pack_build_to_fd(rrepo, send_objs, pfd, 0);
        syscall(3, pfd, 0, 0, 0, 0, 0);
        if rc == 0 {
            let pack_oid = g_alloc(24);
            g_oid_zero(pack_oid);
            rc = git_pack_index_file(repo, tmp_pack, 1, pack_oid);
            if rc == 0 && is_promisor { git_promisor_mark_pack(repo, pack_oid); }
        }
        if rc < 0 { g_unlink(tmp_pack); }
    }
    g_vec_free(send_objs);

    if rc == 0 && (g_vec_len(shallow_add) > 0 || g_vec_len(shallow_rem) > 0) {
        rc = gr_write_shallow_file(repo, shallow_add, shallow_rem);
    }
    g_vec_free(shallow_add);
    g_vec_free(shallow_rem);
    return rc;
}

fn git_fetch_opts(repo, remote_or_url, fopts, out_refs_opt, out_symref_opt) {
    if !remote_or_url || g_strlen(remote_or_url) == 0 { remote_or_url = "origin"; }
    let url = git_remote_get_url(repo, remote_or_url);
    let remote_name = 0;
    if url { remote_name = remote_or_url; } else { url = remote_or_url; }

    // Auto-inherit configured partialclonefilter on promisor remotes if caller didn't pass --filter!
    let eff_opts = g_alloc(64);
    g_memcpy(eff_opts, fopts, 64);
    let prem = git_promisor_remote(repo);
    if prem && remote_name && g_streq(prem, remote_name) {
        store64(eff_opts + 56, 1);
        if !load64(eff_opts + 40) {
            let cf = git_promisor_filter(repo, remote_name);
            if cf && g_strlen(cf) > 0 { store64(eff_opts + 40, cf); }
        }
    }

    let rrefs = out_refs_opt;
    if !rrefs { rrefs = g_vec_new(32); }
    let sym_p = g_alloc(8);
    store64(sym_p, 0);

    let rc = 0;
    if gr_is_http_url(url) {
        rc = gr_fetch_http_opts(repo, url, eff_opts, rrefs, sym_p);
    } else {
        rc = gr_fetch_local_opts(repo, url, eff_opts, rrefs, sym_p);
    }
    if rc < 0 {
        if !out_refs_opt { g_vec_free(rrefs); }
        return -1;
    }
    if out_symref_opt { store64(out_symref_opt, load64(sym_p)); }

    let depth = load64(eff_opts + 0);
    let single_branch = load64(eff_opts + 24);
    let refspecs_vec = load64(eff_opts + 48);

    // Update remote-tracking refs, tags, and FETCH_HEAD ONLY for refs whose target OID exists locally!
    let fh_buf = g_buf_new(1024);
    let i = 0;
    while i < g_vec_len(rrefs) {
        let r = g_vec_get(rrefs, i);
        let rname = load64(r);
        let oid = load64(r + 8);
        if !g_ends_with(rname, "^{}") && !g_oid_is_zero(oid) && git_odb_exists(repo, oid) {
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
            } else if (!single_branch && depth == 0 || (refspecs_vec && g_vec_len(refspecs_vec) > 0)) && g_starts_with(rname, "refs/tags/") {
                git_ref_update(repo, rname, oid, "fetch tag");
            }
        }
        i = i + 1;
    }

    // Also handle explicit src:dst refspecs and raw 40-hex OIDs in FETCH_HEAD!
    if refspecs_vec && g_vec_len(refspecs_vec) > 0 {
        i = 0;
        while i < g_vec_len(refspecs_vec) {
            let spec = g_vec_get(refspecs_vec, i);
            let s0 = spec;
            if load8(s0) == 43 { s0 = s0 + 1; }
            let colon = g_strchr(s0, 58);
            if colon {
                let src = g_strndup(s0, colon - s0);
                let dst = colon + 1;
                if g_strlen(dst) > 0 && !g_starts_with(dst, "refs/") {
                    dst = g_strjoin2("refs/heads/", dst);
                }
                let wh = g_strjoin2("refs/heads/", src);
                let wt = g_strjoin2("refs/tags/", src);
                let k = 0;
                while k < g_vec_len(rrefs) {
                    let r = g_vec_get(rrefs, k);
                    let rn = load64(r);
                    let oid = load64(r + 8);
                    if (g_streq(rn, src) || g_streq(rn, wh) || g_streq(rn, wt)) && git_odb_exists(repo, oid) {
                        git_ref_update(repo, dst, oid, "fetch refspec");
                    }
                    k = k + 1;
                }
            } else if gr_is_hex40(s0) {
                g_buf_puts(fh_buf, s0);
                g_buf_puts(fh_buf, "\t\t");
                g_buf_puts(fh_buf, url);
                g_buf_push(fh_buf, 10);
            }
            i = i + 1;
        }
    }

    if g_buf_len(fh_buf) > 0 {
        g_write_file(g_path_join(git_repo_git_dir(repo), "FETCH_HEAD"), g_buf_data(fh_buf), g_buf_len(fh_buf), 420);
    }
    g_buf_free(fh_buf);

    if remote_name && load64(sym_p) && g_starts_with(load64(sym_p), "refs/heads/") {
        let sym_target = g_strjoin3("refs/remotes/", remote_name, g_strjoin2("/", load64(sym_p) + 11));
        let dummy = g_alloc(24);
        if git_ref_resolve(repo, sym_target, dummy) {
            git_ref_update_sym(repo, g_strjoin3("refs/remotes/", remote_name, "/HEAD"), sym_target);
        }
    }

    if !out_refs_opt { g_vec_free(rrefs); }
    return 0;
}

fn git_fetch_ex(repo, remote_or_url, depth, single_branch, branch_override, out_refs_opt, out_symref_opt) {
    let fopts = g_alloc(64);
    g_memset(fopts, 0, 64);
    store64(fopts + 0, depth);
    store64(fopts + 24, single_branch);
    store64(fopts + 32, branch_override);
    return git_fetch_opts(repo, remote_or_url, fopts, out_refs_opt, out_symref_opt);
}

fn git_fetch(repo, remote_or_url, out_refs_opt, out_symref_opt) {
    return git_fetch_ex(repo, remote_or_url, 0, 0, 0, out_refs_opt, out_symref_opt);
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

fn git_clone_opts(url, dest_dir, is_bare, branch_override, depth, single_branch, filter_spec, no_checkout) {
    if depth > 0 { single_branch = 1; }
    if !dest_dir || g_strlen(dest_dir) == 0 {
        dest_dir = gr_default_clone_dir(url);
        if is_bare && !g_ends_with(dest_dir, ".git") {
            dest_dir = g_strjoin2(dest_dir, ".git");
        }
    }

    let repo = git_repo_init(dest_dir, is_bare, "master");
    if !repo { return 0; }
    if git_remote_add(repo, "origin", url) < 0 { return 0; }

    let has_filter = (filter_spec && g_strlen(filter_spec) > 0);
    if has_filter {
        let cfg = g_path_join(git_repo_git_dir(repo), "config");
        git_config_set_file(cfg, "core", 0, "repositoryformatversion", "1");
        git_config_set_file(cfg, "extensions", 0, "partialclone", "origin");
        git_config_set_file(cfg, "remote", "origin", "promisor", "true");
        git_config_set_file(cfg, "remote", "origin", "partialclonefilter", filter_spec);
        git_promisor_invalidate_cache();
    }

    let fopts = g_alloc(64);
    g_memset(fopts, 0, 64);
    store64(fopts + 0, depth);
    store64(fopts + 24, single_branch);
    store64(fopts + 32, branch_override);
    if has_filter {
        store64(fopts + 40, filter_spec);
        store64(fopts + 56, 1);
    }

    let rrefs = g_vec_new(32);
    let sym_p = g_alloc(8);
    if git_fetch_opts(repo, "origin", fopts, rrefs, sym_p) < 0 {
        g_vec_free(rrefs);
        return 0;
    }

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
        if !target_oid {
            i = 0;
            while i < g_vec_len(rrefs) && !target_oid {
                let r = g_vec_get(rrefs, i);
                if g_starts_with(load64(r), "refs/heads/") && git_odb_exists(repo, load64(r + 8)) {
                    target_ref = load64(r);
                    target_oid = load64(r + 8);
                }
                i = i + 1;
            }
        }
    }

    if single_branch && target_ref && g_starts_with(target_ref, "refs/heads/") {
        let bname = target_ref + 11;
        let cfg = g_path_join(git_repo_git_dir(repo), "config");
        let spec = g_strjoin3("+refs/heads/", bname, g_strjoin2(":refs/remotes/origin/", bname));
        git_config_set_file(cfg, "remote", "origin", "fetch", spec);
    }

    if is_bare {
        let i = 0;
        while i < g_vec_len(rrefs) {
            let r = g_vec_get(rrefs, i);
            let rname = load64(r);
            if g_starts_with(rname, "refs/heads/") && git_odb_exists(repo, load64(r + 8)) {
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

        if !no_checkout {
            let cm = git_commit_read(repo, target_oid);
            if cm {
                if git_wt_checkout_tree(repo, load64(cm), 1) < 0 {
                    g_vec_free(rrefs);
                    return 0;
                }
            }
        }
    }

    g_vec_free(rrefs);
    return repo;
}

fn git_clone_ex(url, dest_dir, is_bare, branch_override, depth, single_branch) {
    return git_clone_opts(url, dest_dir, is_bare, branch_override, depth, single_branch, 0, 0);
}

fn git_clone(url, dest_dir, is_bare, branch_override) {
    return git_clone_opts(url, dest_dir, is_bare, branch_override, 0, 0, 0, 0);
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

// ---- Push (Smart HTTP git-receive-pack & Local, streaming multi-GiB safe) ----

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
            let rpack_dir = g_path_join(git_repo_odb_dir(rrepo), "pack");
            g_mkdir_p(rpack_dir, 493);
            let pid = syscall(39, 0, 0, 0, 0, 0, 0);
            let tmp_pack = g_path_join(rpack_dir, g_strjoin2("tmp_push_pack_", g_i64_to_str(pid)));
            let pfd = syscall(2, tmp_pack, 577, 420, 0, 0, 0);
            if pfd < 0 { g_vec_free(objs); return g_set_err("cannot create temp push pack"); }
            let rc = git_pack_build_to_fd(repo, objs, pfd, 0);
            syscall(3, pfd, 0, 0, 0, 0, 0);
            g_vec_free(objs);
            if rc < 0 { g_unlink(tmp_pack); return -1; }
            rc = git_pack_index_file(rrepo, tmp_pack, 1, 0);
            if rc < 0 { g_unlink(tmp_pack); return -1; }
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

    // Smart HTTP(S) push via git-receive-pack (streaming request file -> zero 64 MiB limit!)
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

    let req_hdr = g_buf_new(1024);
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
    git_pkt_write(req_hdr, g_buf_data(cmd), g_buf_len(cmd));
    g_buf_free(cmd);
    git_pkt_flush(req_hdr);

    let objs = 0;
    let use_stream_chunked = 0;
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
        objs = git_collect_objects(repo, wants, haves);
        g_vec_free(wants);
        g_vec_free(haves);

        // Use direct zero-tempfile overlapped chunked HTTP push when pushing >= 1 MiB of objects!
        let sz_p = g_alloc(8);
        let tot_est = 0;
        i = 0;
        while i < g_vec_len(objs) && !use_stream_chunked {
            if git_odb_object_info(repo, g_vec_get(objs, i), 0, sz_p) == 0 {
                tot_est = tot_est + load64(sz_p);
                if tot_est >= 1048576 { use_stream_chunked = 1; }
            }
            i = i + 1;
        }
    }
    g_vec_free(rrefs);

    let post_url = g_strjoin2(eff_base, "/git-receive-pack");
    let resp = g_buf_new(4096);
    let status = -1;

    if use_stream_chunked {
        let pp = g_alloc(16);
        if syscall(293, pp, 0, 0, 0, 0, 0) < 0 {
            g_buf_free(req_hdr); g_vec_free(objs); g_buf_free(resp);
            return g_set_err("cannot create push pipe");
        }
        let prd = g_le32(pp) & 0xffffffff;
        let pwr = g_le32(pp + 4) & 0xffffffff;
        syscall(72, pwr, 1031, 1048576, 0, 0, 0);
        let cpid = syscall(57, 0, 0, 0, 0, 0, 0);
        if cpid < 0 {
            syscall(3, prd, 0, 0, 0, 0, 0); syscall(3, pwr, 0, 0, 0, 0, 0);
            g_buf_free(req_hdr); g_vec_free(objs); g_buf_free(resp);
            return g_set_err("fork failed for push streamer");
        }
        if cpid == 0 {
            syscall(3, prd, 0, 0, 0, 0, 0);
            let crc = 0;
            if g_write_all(pwr, g_buf_data(req_hdr), g_buf_len(req_hdr)) < 0 { crc = 1; }
            else if git_pack_build_to_fd(repo, objs, pwr, 0) < 0 { crc = 1; }
            syscall(3, pwr, 0, 0, 0, 0, 0);
            syscall(60, crc, 0, 0, 0, 0, 0);
        }
        syscall(3, pwr, 0, 0, 0, 0, 0);
        g_buf_free(req_hdr);
        g_vec_free(objs);
        status = gr_http_post_chunked_fd(post_url, "application/x-git-receive-pack-request",
            "application/x-git-receive-pack-result", auth_hdr, prd, resp);
        syscall(3, prd, 0, 0, 0, 0, 0);
        let wst = g_alloc(8);
        syscall(61, cpid, wst, 0, 0, 0, 0);
        if (g_le32(wst) & 0xffffffff) != 0 && status >= 0 {
            g_buf_free(resp);
            return g_set_err("pack stream builder failed during push");
        }
    } else {
        let pid = syscall(39, 0, 0, 0, 0, 0, 0);
        let tmp_req = g_path_join(git_repo_odb_dir(repo), g_strjoin2("tmp_push_req_", g_i64_to_str(pid)));
        let rfd = syscall(2, tmp_req, 577, 384, 0, 0, 0);
        if rfd < 0 {
            g_buf_free(req_hdr); if objs { g_vec_free(objs); } g_buf_free(resp);
            return g_set_err("cannot create temp push request file");
        }
        let wr_rc = g_write_all(rfd, g_buf_data(req_hdr), g_buf_len(req_hdr));
        g_buf_free(req_hdr);
        if wr_rc >= 0 && objs {
            wr_rc = git_pack_build_to_fd(repo, objs, rfd, 0);
        }
        if objs { g_vec_free(objs); }
        syscall(3, rfd, 0, 0, 0, 0, 0);
        if wr_rc < 0 {
            g_unlink(tmp_req); g_buf_free(resp);
            return -1;
        }
        status = gr_http_post_file(post_url, "application/x-git-receive-pack-request",
            "application/x-git-receive-pack-result", auth_hdr, tmp_req, resp);
        g_unlink(tmp_req);
    }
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
