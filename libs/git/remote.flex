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

// ---- Streaming HTTP/HTTPS git-upload-pack (unlimited packfile size, <1 MiB RAM) ----

fn gr_tolower(c) {
    if c >= 65 && c <= 90 { return c + 32; }
    return c;
}

fn gr_starts_with_ci(s, pre) {
    let i = 0;
    while load8(pre + i) != 0 {
        let a = load8(s + i);
        if a == 0 || gr_tolower(a) != gr_tolower(load8(pre + i)) { return 0; }
        i = i + 1;
    }
    return 1;
}

fn gr_contains_ci(hay, hlen, needle) {
    let nlen = g_strlen(needle);
    if nlen == 0 { return 1; }
    if hlen < nlen { return 0; }
    let i = 0;
    while i + nlen <= hlen {
        let j = 0;
        let ok = 1;
        while j < nlen && ok {
            if gr_tolower(load8(hay + i + j)) != gr_tolower(load8(needle + j)) { ok = 0; }
            j = j + 1;
        }
        if ok { return 1; }
        i = i + 1;
    }
    return 0;
}

// Parse http(s)://host[:port][/path] into out (40B):
// [0]=is_tls, [8]=host, [16]=port_str, [24]=host_hdr, [32]=path
fn gr_parse_http_url(url, out) {
    let is_tls = 0;
    let scheme_len = 7;
    if g_starts_with(url, "https://") { is_tls = 1; scheme_len = 8; }
    else if !g_starts_with(url, "http://") { return g_set_err("unsupported HTTP URL scheme"); }

    let rest = url + scheme_len;
    let slash = g_strchr(rest, 47);
    let auth_len = g_strlen(rest);
    let path = "/";
    if slash {
        auth_len = slash - rest;
        path = g_strdup(slash);
    }
    if auth_len <= 0 { return g_set_err("empty HTTP host"); }

    let authority = g_strndup(rest, auth_len);
    let host = authority;
    let port_str = "80";
    if is_tls { port_str = "443"; }
    let host_hdr = authority;

    // Split optional :port (handling IPv6 [addr]:port)
    let colon = 0;
    if load8(authority) == 91 {
        let rb = g_strchr(authority, 93);
        if rb && load8(rb + 1) == 58 { colon = rb + 1; }
        if rb { host = g_strndup(authority + 1, rb - (authority + 1)); }
    } else {
        colon = g_strchr(authority, 58);
        if colon { host = g_strndup(authority, colon - authority); }
    }
    if colon {
        port_str = g_strdup(colon + 1);
    }

    store64(out + 0, is_tls);
    store64(out + 8, host);
    store64(out + 16, port_str);
    store64(out + 24, host_hdr);
    store64(out + 32, path);
    return 0;
}

// Zero-mmap clock & poll helpers (avoids 40,000+ mmap/munmap + TLB shootdowns during TLS streaming!)
fn gr_now_ms(clk16) {
    if syscall(228, 1, clk16, 0, 0, 0, 0) < 0 { return -1; }
    return load64(clk16) * 1000 + load64(clk16 + 8) / 1000000;
}

fn gr_poll_fd(fd, events, deadline, poll8, clk16) {
    while 1 {
        let now = gr_now_ms(clk16);
        let left = deadline - now;
        if now < 0 || left <= 0 { return 0; }
        store64(poll8, (fd & 0xffffffff) | (events << 32));
        let ready = syscall(7, poll8, 1, left, 0, 0, 0);
        if ready > 0 { return 1; }
        if ready != -4 { return 0; }
    }
    return 0;
}

fn gr_stream_read(is_tls, sess, fd, deadline, buf, cap, rx_8b, poll8, clk16) {
    if is_tls {
        let sfd = load64(sess + 16);
        let sdead = load64(sess + 24);
        let ssl = load64(sess);
        let more = 1;
        let n = -1;
        while more {
            let res = ffi_call_i32(tls_read_ex, ssl, buf, cap, rx_8b, 0, 0);
            if res == 1 {
                n = load64(rx_8b);
                more = 0;
            } else {
                let err = ffi_call_i32(tls_get_error, ssl, res, 0, 0, 0, 0);
                if err == 6 || err == 5 { n = 0; more = 0; }
                else if err == 2 { if !gr_poll_fd(sfd, 1, sdead, poll8, clk16) { more = 0; } }
                else if err == 3 { if !gr_poll_fd(sfd, 4, sdead, poll8, clk16) { more = 0; } }
                else { more = 0; }
            }
        }
        return n;
    }
    while 1 {
        let n = syscall(0, fd, buf, cap, 0, 0, 0);
        if n >= 0 { return n; }
        if n != -4 && n != -11 { return -1; }
        if n == -11 && !gr_poll_fd(fd, 1, deadline, poll8, clk16) { return -1; }
    }
    return -1;
}

fn gr_stream_write(is_tls, sess, fd, deadline, buf, len) {
    if is_tls { return tls_write(sess, buf, len); }
    return tcp_write(fd, buf, len, deadline);
}

// Write demuxed PACK bytes into the dedicated pack pipe (256 KiB buffered for max throughput)
fn gr_demux_flush_pipe(ds) {
    let wused = load64(ds + 16);
    if wused <= 0 { return 0; }
    if g_write_all(load64(ds + 0), load64(ds + 8), wused) < 0 {
        store64(ds + 96, 1);
        return -1;
    }
    store64(ds + 16, 0);
    return 0;
}

fn gr_demux_write_pack(ds, ptr, len) {
    if len <= 0 || load64(ds + 96) { return 0; }
    let wbuf = load64(ds + 8);
    let wused = load64(ds + 16);
    let off = 0;
    while off < len {
        let rem = len - off;
        if wused == 0 && rem >= 65536 {
            if g_write_all(load64(ds + 0), ptr + off, rem) < 0 {
                store64(ds + 96, 1);
                return -1;
            }
            off = len;
        } else {
            let space = 65536 - wused;
            let take = rem;
            if take > space { take = space; }
            g_memcpy(wbuf + wused, ptr + off, take);
            wused = wused + take;
            off = off + take;
            store64(ds + 16, wused);
            if wused >= 65536 {
                if gr_demux_flush_pipe(ds) < 0 { return -1; }
                wused = 0;
            }
        }
    }
    store64(ds + 24, load64(ds + 24) + len);
    return 0;
}

// Incremental pkt-line + sideband-64k + shallow-line + raw-PACK demuxer
// ds (128B):
// [0]=pack_fd, [8]=wbuf(256KiB), [16]=wused, [24]=pack_bytes, [32]=mode(0=hdr4,1=payload,3=raw),
// [40]=hdr_n, [48]=hdr4(4B), [56]=pkt_rem, [64]=pkt_type(0=unk,1=pack,2=prog,3=err,4=ctrl),
// [72]=ctrl_buf(1024B), [80]=ctrl_len, [88]=out_shallow(g_vec), [96]=failed, [104]=done_flush
fn gr_demux_feed(ds, data, len) {
    let pos = 0;
    while pos < len && !load64(ds + 96) {
        let mode = load64(ds + 32);
        if mode == 3 {
            if gr_demux_write_pack(ds, data + pos, len - pos) < 0 { return -1; }
            pos = len;
        } else if mode == 0 {
            let hdr_n = load64(ds + 40);
            let need = 4 - hdr_n;
            let take = len - pos;
            if take > need { take = need; }
            g_memcpy(ds + 48 + hdr_n, data + pos, take);
            hdr_n = hdr_n + take;
            pos = pos + take;
            store64(ds + 40, hdr_n);
            if hdr_n == 4 {
                if g_memcmp(ds + 48, "PACK", 4) == 0 {
                    store64(ds + 32, 3);
                    if gr_demux_write_pack(ds, ds + 48, 4) < 0 { return -1; }
                } else {
                    let d0 = g_hex_val(load8(ds + 48));
                    let d1 = g_hex_val(load8(ds + 49));
                    let d2 = g_hex_val(load8(ds + 50));
                    let d3 = g_hex_val(load8(ds + 51));
                    if d0 < 0 || d1 < 0 || d2 < 0 || d3 < 0 {
                        store64(ds + 96, 1);
                        return g_set_err("invalid pkt-line header in upload-pack stream");
                    }
                    let plen = (d0 << 12) | (d1 << 8) | (d2 << 4) | d3;
                    if plen == 0 {
                        store64(ds + 40, 0);
                        if load64(ds + 24) > 0 { store64(ds + 104, 1); }
                    } else if plen == 1 || plen == 2 || plen == 4 {
                        store64(ds + 40, 0);
                    } else if plen < 4 {
                        store64(ds + 96, 1);
                        return g_set_err("corrupt pkt-line length in upload-pack stream");
                    } else {
                        store64(ds + 32, 1);
                        store64(ds + 56, plen - 4);
                        store64(ds + 64, 0);
                        store64(ds + 80, 0);
                    }
                }
            }
        } else {
            let pkt_rem = load64(ds + 56);
            let ptype = load64(ds + 64);
            if ptype == 0 {
                let b0 = load8(data + pos);
                if b0 == 1 { ptype = 1; pos = pos + 1; pkt_rem = pkt_rem - 1; }
                else if b0 == 2 { ptype = 2; pos = pos + 1; pkt_rem = pkt_rem - 1; }
                else if b0 == 3 { ptype = 3; pos = pos + 1; pkt_rem = pkt_rem - 1; }
                else { ptype = 4; }
                store64(ds + 64, ptype);
                store64(ds + 56, pkt_rem);
            }
            if pkt_rem > 0 && pos < len {
                let take = len - pos;
                if take > pkt_rem { take = pkt_rem; }
                if ptype == 1 {
                    if gr_demux_write_pack(ds, data + pos, take) < 0 { return -1; }
                } else if ptype == 3 || ptype == 4 {
                    let clen = load64(ds + 80);
                    let space = 1020 - clen;
                    let cp = take;
                    if cp > space { cp = space; }
                    if cp > 0 {
                        g_memcpy(load64(ds + 72) + clen, data + pos, cp);
                        store64(ds + 80, clen + cp);
                    }
                }
                pos = pos + take;
                pkt_rem = pkt_rem - take;
                store64(ds + 56, pkt_rem);
            }
            if pkt_rem == 0 && !load64(ds + 96) {
                let cbuf = load64(ds + 72);
                let clen = load64(ds + 80);
                store8(cbuf + clen, 0);
                if ptype == 3 {
                    store64(ds + 96, 1);
                    return g_set_err(g_strdup(cbuf));
                } else if ptype == 4 {
                    if clen >= 48 && g_memcmp(cbuf, "shallow ", 8) == 0 {
                        let tmp_oid = g_alloc(24);
                        if g_hex_to_oid(cbuf + 8, tmp_oid) && load64(ds + 88) {
                            g_vec_push(load64(ds + 88), g_strndup(cbuf + 8, 40));
                        }
                    }
                }
                store64(ds + 32, 0);
                store64(ds + 40, 0);
            }
        }
    }
    if load64(ds + 96) { return -1; }
    return 0;
}

// Incremental HTTP Transfer-Encoding: chunked decoder feeding gr_demux_feed
// cs (40B): [0]=cstate(0=size_line,1=data,2=crlf,3=eof), [8]=chunk_rem, [16]=line_buf(64B), [24]=line_len
fn gr_chunked_feed(cs, ds, data, len) {
    let pos = 0;
    while pos < len && load64(cs) != 3 && !load64(ds + 96) {
        let st = load64(cs);
        if st == 0 {
            let b = load8(data + pos);
            pos = pos + 1;
            if b == 10 {
                let lbuf = load64(cs + 16);
                let llen = load64(cs + 24);
                let k = 0;
                while k < llen && (load8(lbuf + k) == 32 || load8(lbuf + k) == 9) { k = k + 1; }
                let val = 0;
                let digs = 0;
                while k < llen {
                    let hv = g_hex_val(load8(lbuf + k));
                    if hv < 0 { k = llen; }
                    else { val = (val << 4) | hv; digs = digs + 1; k = k + 1; }
                }
                store64(cs + 24, 0);
                if digs == 0 {
                    store64(ds + 96, 1);
                    return g_set_err("invalid HTTP chunk size");
                }
                if val == 0 {
                    store64(cs, 3);
                } else {
                    store64(cs + 8, val);
                    store64(cs, 1);
                }
            } else if b != 13 {
                let llen = load64(cs + 24);
                if llen < 60 {
                    store8(load64(cs + 16) + llen, b);
                    store64(cs + 24, llen + 1);
                }
            }
        } else if st == 1 {
            let crem = load64(cs + 8);
            let take = len - pos;
            if take > crem { take = crem; }
            if gr_demux_feed(ds, data + pos, take) < 0 { return -1; }
            pos = pos + take;
            crem = crem - take;
            store64(cs + 8, crem);
            if crem == 0 { store64(cs, 2); }
        } else if st == 2 {
            let b = load8(data + pos);
            pos = pos + 1;
            if b == 10 {
                store64(cs, 0);
                store64(cs + 24, 0);
            }
        }
    }
    if load64(ds + 96) { return -1; }
    return 0;
}

// Dedicated zero-stall TLS/HTTP downloader child: drains socket at full line speed into pack_wr_fd
// without ever pausing for zlib inflate, SHA-1, or disk writes!
fn gr_http_download_child(pu, auth_hdr, req_ptr, req_len, pack_wr_fd, meta_wr_fd) {
    let is_tls = load64(pu + 0);
    let host = load64(pu + 8);
    let port_str = load64(pu + 16);
    let host_hdr = load64(pu + 24);
    let path = load64(pu + 32);

    let timeout = 300000;
    let sess = 0;
    let fd = -1;
    let poll8 = g_alloc(8);
    let clk16 = g_alloc(16);
    let deadline = gr_now_ms(clk16) + timeout;
    if is_tls {
        sess = tls_connect(host, port_str, timeout);
        if !sess {
            let em = net_message;
            if !em { em = "TLS connection failed"; }
            let msg = g_strjoin3("E", em, "\n");
            g_write_all(meta_wr_fd, msg, g_strlen(msg));
            return 1;
        }
        let sfd = load64(sess + 16);
        let one4 = g_alloc(8); g_put_le32(one4, 1);
        syscall(54, sfd, 6, 1, one4, 4, 0); // TCP_NODELAY
    } else {
        fd = tcp_connect(host, port_str, timeout);
        if fd < 0 {
            let em = net_message;
            if !em { em = "TCP connection failed"; }
            let msg = g_strjoin3("E", em, "\n");
            g_write_all(meta_wr_fd, msg, g_strlen(msg));
            return 1;
        }
        let one4 = g_alloc(8); g_put_le32(one4, 1);
        syscall(54, fd, 6, 1, one4, 4, 0); // TCP_NODELAY
    }

    let hreq = g_buf_new(1024);
    g_buf_puts(hreq, "POST "); g_buf_puts(hreq, path); g_buf_puts(hreq, " HTTP/1.1\r\nHost: ");
    g_buf_puts(hreq, host_hdr);
    g_buf_puts(hreq, "\r\nUser-Agent: git/2.45.0 (flexgit)\r\nContent-Type: application/x-git-upload-pack-request\r\nAccept: application/x-git-upload-pack-result\r\nContent-Length: ");
    g_buf_put_i64(hreq, req_len);
    g_buf_puts(hreq, "\r\nConnection: close\r\n");
    if auth_hdr && g_strlen(auth_hdr) > 0 { g_buf_puts(hreq, auth_hdr); }
    g_buf_puts(hreq, "\r\n");

    let wok = gr_stream_write(is_tls, sess, fd, deadline, g_buf_data(hreq), g_buf_len(hreq));
    g_buf_free(hreq);
    if wok && req_len > 0 {
        wok = gr_stream_write(is_tls, sess, fd, deadline, req_ptr, req_len);
    }
    if !wok {
        if is_tls { tls_close(sess); } else { tcp_close(fd); }
        let msg = "EHTTP upload-pack write failed\n";
        g_write_all(meta_wr_fd, msg, g_strlen(msg));
        return 1;
    }

    let net_buf = g_raw_alloc(262144);
    let rx_8b = g_alloc(8);
    let hdr_buf = g_buf_new(8192);
    let hdr_end = -1;
    let hdr_ok = 1;
    while hdr_end < 0 && hdr_ok {
        let n = gr_stream_read(is_tls, sess, fd, deadline, net_buf, 65536, rx_8b, poll8, clk16);
        if n <= 0 { hdr_ok = 0; }
        else {
            g_buf_append(hdr_buf, net_buf, n);
            let hdata = g_buf_data(hdr_buf);
            let hlen = g_buf_len(hdr_buf);
            let k = 0;
            while k + 4 <= hlen && hdr_end < 0 {
                if load8(hdata + k) == 13 && load8(hdata + k + 1) == 10
                    && load8(hdata + k + 2) == 13 && load8(hdata + k + 3) == 10 {
                    hdr_end = k + 4;
                }
                k = k + 1;
            }
            if hlen > 65536 && hdr_end < 0 { hdr_ok = 0; }
        }
    }

    if !hdr_ok || hdr_end < 0 {
        if is_tls { tls_close(sess); } else { tcp_close(fd); }
        let msg = "Efailed reading HTTP upload-pack response headers\n";
        g_write_all(meta_wr_fd, msg, g_strlen(msg));
        return 1;
    }

    let hdata = g_buf_data(hdr_buf);
    let sp = 0;
    while sp < hdr_end && load8(hdata + sp) != 32 { sp = sp + 1; }
    while sp < hdr_end && load8(hdata + sp) == 32 { sp = sp + 1; }
    let status = 0;
    while sp < hdr_end && load8(hdata + sp) >= 48 && load8(hdata + sp) <= 57 {
        status = status * 10 + (load8(hdata + sp) - 48);
        sp = sp + 1;
    }
    if status != 200 {
        if is_tls { tls_close(sess); } else { tcp_close(fd); }
        let msg = g_strjoin3("Egit-upload-pack failed with HTTP ", g_i64_to_str(status), "\n");
        g_write_all(meta_wr_fd, msg, g_strlen(msg));
        return 1;
    }

    let is_chunked = 0;
    let has_clen = 0;
    let clen_rem = 0;
    let lp = 0;
    while lp < hdr_end && load8(hdata + lp) != 10 { lp = lp + 1; }
    if lp < hdr_end { lp = lp + 1; }
    while lp < hdr_end - 2 {
        let le = lp;
        while le < hdr_end && load8(hdata + le) != 10 { le = le + 1; }
        let line_len = le - lp;
        if line_len > 0 && load8(hdata + lp + line_len - 1) == 13 { line_len = line_len - 1; }
        if line_len > 0 {
            let line = g_strndup(hdata + lp, line_len);
            if gr_starts_with_ci(line, "transfer-encoding:") {
                if gr_contains_ci(line + 18, line_len - 18, "chunked") { is_chunked = 1; }
            } else if gr_starts_with_ci(line, "content-length:") {
                let v = line + 15;
                while load8(v) == 32 || load8(v) == 9 { v = v + 1; }
                has_clen = 1;
                clen_rem = g_str_to_i64(v);
            }
        }
        lp = le + 1;
    }

    let child_shallow = g_vec_new(8);
    let wbuf = g_raw_alloc(65536);
    let ds = g_alloc(128);
    g_memset(ds, 0, 128);
    store64(ds + 0, pack_wr_fd);
    store64(ds + 8, wbuf);
    store64(ds + 72, g_alloc(1024));
    store64(ds + 88, child_shallow);

    let cs = g_alloc(40);
    g_memset(cs, 0, 40);
    store64(cs + 16, g_alloc(64));

    let rc = 0;
    let init_len = g_buf_len(hdr_buf) - hdr_end;
    if init_len > 0 {
        if is_chunked {
            rc = gr_chunked_feed(cs, ds, hdata + hdr_end, init_len);
        } else if has_clen {
            let take = init_len;
            if take > clen_rem { take = clen_rem; }
            rc = gr_demux_feed(ds, hdata + hdr_end, take);
            clen_rem = clen_rem - take;
        } else {
            rc = gr_demux_feed(ds, hdata + hdr_end, init_len);
        }
    }
    g_buf_free(hdr_buf);

    let done = 0;
    if is_chunked && load64(cs) == 3 { done = 1; }
    if !is_chunked && has_clen && clen_rem <= 0 { done = 1; }
    while rc == 0 && !done {
        let n = gr_stream_read(is_tls, sess, fd, deadline, net_buf, 262144, rx_8b, poll8, clk16);
        if n < 0 {
            rc = g_set_err("HTTP upload-pack stream read failed");
        } else if n == 0 {
            done = 1;
        } else {
            if is_chunked {
                rc = gr_chunked_feed(cs, ds, net_buf, n);
                if load64(cs) == 3 { done = 1; }
            } else if has_clen {
                let take = n;
                if take > clen_rem { take = clen_rem; }
                rc = gr_demux_feed(ds, net_buf, take);
                clen_rem = clen_rem - take;
                if clen_rem <= 0 { done = 1; }
            } else {
                rc = gr_demux_feed(ds, net_buf, n);
            }
        }
    }

    if rc == 0 { rc = gr_demux_flush_pipe(ds); }
    syscall(3, pack_wr_fd, 0, 0, 0, 0, 0);
    if is_tls { tls_close(sess); } else { tcp_close(fd); }

    if rc < 0 {
        let msg = g_strjoin3("E", g_get_err(), "\n");
        g_write_all(meta_wr_fd, msg, g_strlen(msg));
        return 1;
    }
    let si = 0;
    while si < g_vec_len(child_shallow) {
        let line = g_strjoin3("S", g_vec_get(child_shallow, si), "\n");
        g_write_all(meta_wr_fd, line, g_strlen(line));
        si = si + 1;
    }
    return 0;
}

// Stream HTTP/HTTPS POST /git-upload-pack using a dedicated fork()'d TLS downloader child
// piped (1 MiB pipe) into the parent's concurrent 8-thread git_pack_stream indexer!
fn gr_http_stream_upload_pack(repo, url, auth_hdr, req_ptr, req_len, out_pack_path, out_shallow) {
    let pu = g_alloc(40);
    if gr_parse_http_url(url, pu) < 0 { return -1; }

    let pp = g_alloc(16);
    let mp = g_alloc(16);
    if syscall(293, pp, 0, 0, 0, 0, 0) < 0 { return g_set_err("cannot create pack pipe"); }
    if syscall(293, mp, 0, 0, 0, 0, 0) < 0 {
        syscall(3, g_le32(pp), 0, 0, 0, 0, 0);
        syscall(3, g_le32(pp + 4), 0, 0, 0, 0, 0);
        return g_set_err("cannot create meta pipe");
    }
    let pack_rd = g_le32(pp) & 0xffffffff;
    let pack_wr = g_le32(pp + 4) & 0xffffffff;
    let meta_rd = g_le32(mp) & 0xffffffff;
    let meta_wr = g_le32(mp + 4) & 0xffffffff;
    // Grow kernel pipe buffer to 1 MiB (F_SETPIPE_SZ=1031) to decouple TLS bursts from inflate!
    syscall(72, pack_wr, 1031, 1048576, 0, 0, 0);

    let pid = syscall(57, 0, 0, 0, 0, 0, 0);
    if pid < 0 {
        syscall(3, pack_rd, 0, 0, 0, 0, 0); syscall(3, pack_wr, 0, 0, 0, 0, 0);
        syscall(3, meta_rd, 0, 0, 0, 0, 0); syscall(3, meta_wr, 0, 0, 0, 0, 0);
        return g_set_err("fork failed for HTTP downloader");
    }
    if pid == 0 {
        syscall(3, pack_rd, 0, 0, 0, 0, 0);
        syscall(3, meta_rd, 0, 0, 0, 0, 0);
        let code = gr_http_download_child(pu, auth_hdr, req_ptr, req_len, pack_wr, meta_wr);
        syscall(3, meta_wr, 0, 0, 0, 0, 0);
        syscall(60, code, 0, 0, 0, 0, 0);
    }

    // Parent: close write ends, stream from pack_rd directly into concurrent git_pack_stream indexer!
    syscall(3, pack_wr, 0, 0, 0, 0, 0);
    syscall(3, meta_wr, 0, 0, 0, 0, 0);

    let ps = git_pack_stream_begin(repo, out_pack_path);
    if !ps {
        syscall(3, pack_rd, 0, 0, 0, 0, 0);
        syscall(3, meta_rd, 0, 0, 0, 0, 0);
        let st_p = g_alloc(8);
        syscall(61, pid, st_p, 0, 0, 0, 0);
        return -1;
    }

    let pbuf = g_raw_alloc(262144);
    let rc = 0;
    let done = 0;
    while rc == 0 && !done {
        let n = syscall(0, pack_rd, pbuf, 262144, 0, 0, 0);
        if n == -4 { n = 0; }
        else if n < 0 { rc = g_set_err("pack pipe read error"); }
        else if n == 0 { done = 1; }
        else { rc = git_pack_stream_feed(ps, pbuf, n); }
    }
    g_raw_free(pbuf, 262144);
    syscall(3, pack_rd, 0, 0, 0, 0, 0);

    // Read shallow OIDs / error line from meta_rd and reap child
    let mbuf = g_buf_new(4096);
    g_read_fd_all(meta_rd, mbuf);
    syscall(3, meta_rd, 0, 0, 0, 0, 0);
    let st_p = g_alloc(8);
    syscall(61, pid, st_p, 0, 0, 0, 0);
    let child_status = g_le32(st_p) & 0xffffffff;

    let mdata = g_buf_data(mbuf);
    let mlen = g_buf_len(mbuf);
    let mp_pos = 0;
    let child_err = 0;
    while mp_pos < mlen {
        let s0 = mp_pos;
        while mp_pos < mlen && load8(mdata + mp_pos) != 10 { mp_pos = mp_pos + 1; }
        let llen = mp_pos - s0;
        if mp_pos < mlen { mp_pos = mp_pos + 1; }
        if llen > 1 {
            let tag = load8(mdata + s0);
            if tag == 69 { child_err = g_strndup(mdata + s0 + 1, llen - 1); } // 'E'
            else if tag == 83 && llen >= 41 && out_shallow { // 'S'
                g_vec_push(out_shallow, g_strndup(mdata + s0 + 1, 40));
            }
        }
    }
    g_buf_free(mbuf);

    if child_status != 0 || child_err {
        git_pack_stream_abort(ps);
        if child_err { return g_set_err(child_err); }
        return g_set_err("HTTP upload-pack download failed");
    }
    if rc < 0 {
        git_pack_stream_abort(ps);
        return -1;
    }
    return git_pack_stream_finish(ps, 0);
}

// ---- Fetch (Smart HTTP & Local) ----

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

fn gr_write_shallow_file(repo, shallow_hex_vec) {
    if !shallow_hex_vec || g_vec_len(shallow_hex_vec) == 0 { return 0; }
    let spath = g_path_join(git_repo_git_dir(repo), "shallow");
    let out = g_buf_new(256);
    if g_exists(spath) {
        g_read_file(spath, out);
        if g_buf_len(out) > 0 && load8(g_buf_data(out) + g_buf_len(out) - 1) != 10 {
            g_buf_push(out, 10);
        }
    }
    let i = 0;
    while i < g_vec_len(shallow_hex_vec) {
        let hex = g_vec_get(shallow_hex_vec, i);
        if !g_strstr(g_buf_data(out), hex) {
            g_buf_puts(out, hex);
            g_buf_push(out, 10);
        }
        i = i + 1;
    }
    let rc = g_write_file_atomic(spath, g_buf_data(out), g_buf_len(out), 420);
    g_buf_free(out);
    return rc;
}

fn gr_fetch_http(repo, raw_url, depth, single_branch, branch_override, out_refs, out_symref_p) {
    let caps_p = g_alloc(8);
    let eff_base_p = g_alloc(8);
    let auth_p = g_alloc(8);
    if gr_discover_http(raw_url, "git-upload-pack", out_refs, out_symref_p, caps_p, eff_base_p, auth_p) < 0 {
        return -1;
    }
    let caps = load64(caps_p);
    let eff_base = load64(eff_base_p);
    let auth_hdr = load64(auth_p);
    let symref = 0;
    if out_symref_p { symref = load64(out_symref_p); }

    let wants = g_vec_new(32);
    if single_branch || depth > 0 {
        let w = gr_pick_single_want(out_refs, symref, branch_override);
        if w && !g_oid_is_zero(w) && !git_odb_exists(repo, w) {
            g_vec_push(wants, w);
        }
    } else {
        // Collect unique want OIDs for HEAD, refs/heads/*, and refs/tags/* that we do NOT already have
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
    }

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

    let i = 0;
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
    if depth > 0 {
        git_pkt_write_str(req_body, g_strjoin3("deepen ", g_i64_to_str(depth), "\n"));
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
    let pack_dir = g_path_join(git_repo_odb_dir(repo), "pack");
    g_mkdir_p(pack_dir, 493);
    let pid = syscall(39, 0, 0, 0, 0, 0, 0);
    let tmp_pack = g_path_join(pack_dir, g_strjoin2("tmp_pack_", g_i64_to_str(pid)));
    let shallow_oids = g_vec_new(8);

    let rc = gr_http_stream_upload_pack(repo, post_url, auth_hdr, g_buf_data(req_body), g_buf_len(req_body), tmp_pack, shallow_oids);
    g_buf_free(req_body);
    if rc < 0 {
        g_vec_free(shallow_oids);
        g_unlink(tmp_pack);
        return -1;
    }
    if g_vec_len(shallow_oids) > 0 {
        rc = gr_write_shallow_file(repo, shallow_oids);
    }
    g_vec_free(shallow_oids);
    return rc;
}

fn gr_fetch_local(repo, raw_url, single_branch, branch_override, out_refs, out_symref_p) {
    let path = gr_local_path_from_url(raw_url);
    let rrepo = git_repo_open(path);
    if !rrepo { return g_set_err(g_strjoin2("cannot open local repository: ", path)); }

    if gr_discover_local(raw_url, out_refs, out_symref_p) < 0 { return -1; }
    let symref = 0;
    if out_symref_p { symref = load64(out_symref_p); }

    let wants = g_vec_new(32);
    if single_branch {
        let w = gr_pick_single_want(out_refs, symref, branch_override);
        if w && !g_oid_is_zero(w) && !git_odb_exists(repo, w) { g_vec_push(wants, w); }
    } else {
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
    }
    if g_vec_len(wants) == 0 {
        g_vec_free(wants);
        return 0;
    }

    // Have commits: local refs that also exist in remote repo
    let haves = g_vec_new(32);
    let lrefs = git_refs_list(repo, "refs/");
    let i = 0;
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

// Fetch from remote name (e.g. "origin") or direct URL with optional depth & single-branch.
// Updates refs/remotes/<remote>/<branch>, refs/tags/*, and FETCH_HEAD for fetched objects.
fn git_fetch_ex(repo, remote_or_url, depth, single_branch, branch_override, out_refs_opt, out_symref_opt) {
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
        rc = gr_fetch_http(repo, url, depth, single_branch, branch_override, rrefs, sym_p);
    } else {
        rc = gr_fetch_local(repo, url, single_branch, branch_override, rrefs, sym_p);
    }
    if rc < 0 {
        if !out_refs_opt { g_vec_free(rrefs); }
        return -1;
    }
    if out_symref_opt { store64(out_symref_opt, load64(sym_p)); }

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
            } else if !single_branch && depth == 0 && g_starts_with(rname, "refs/tags/") {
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
        let dummy = g_alloc(24);
        if git_ref_resolve(repo, sym_target, dummy) {
            git_ref_update_sym(repo, g_strjoin3("refs/remotes/", remote_name, "/HEAD"), sym_target);
        }
    }

    if !out_refs_opt { g_vec_free(rrefs); }
    return 0;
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

fn git_clone_ex(url, dest_dir, is_bare, branch_override, depth, single_branch) {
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

    let rrefs = g_vec_new(32);
    let sym_p = g_alloc(8);
    if git_fetch_ex(repo, "origin", depth, single_branch, branch_override, rrefs, sym_p) < 0 {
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
        // Mirror all fetched branches into refs/heads/* for bare clone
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

fn git_clone(url, dest_dir, is_bare, branch_override) {
    return git_clone_ex(url, dest_dir, is_bare, branch_override, 0, 0);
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
