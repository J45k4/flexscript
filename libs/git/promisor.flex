// Git shared transport (streaming HTTP/HTTPS, SSH and local repositories) and
// Automatic On-Demand Lazy Promisor Object Fetcher (partial clone support).

import "pktline.flex";
import "ssh.flex";
import "../http.flex";

global gp_prom_repo = 0;
global gp_prom_rem = 0;
global gp_in_promisor = 0;
global gp_prom_url_raw = 0;
global gp_prom_url_eff = 0;
global gp_prom_auth = 0;
global gp_prom_is_v2 = 0;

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

// ---- URL Classification & HTTP Helpers ----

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
    let slash = g_strchr(rest, 47);
    let auth_end = rest + g_strlen(rest);
    if slash { auth_end = slash; }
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

fn gr_http_raw_exec(method, url, extra_headers, body_ptr, body_len, allow_redirects, out_body, out_final_url_p) {
    let cur_url = url;
    let redirs = allow_redirects;
    while 1 {
        let pu = g_alloc(40);
        if gr_parse_http_url(cur_url, pu) < 0 { return -1; }
        let is_tls = load64(pu + 0);
        let host = load64(pu + 8);
        let port_str = load64(pu + 16);
        let host_hdr = load64(pu + 24);
        let path = load64(pu + 32);

        let timeout = 120000;
        let sess = 0;
        let sfd = -1;
        let poll8 = g_alloc(8);
        let clk16 = g_alloc(16);
        let deadline = gr_now_ms(clk16) + timeout;
        if is_tls {
            sess = tls_connect(host, port_str, timeout);
            if !sess { return g_set_err("TLS connection failed"); }
        } else {
            sfd = tcp_connect(host, port_str, timeout);
            if sfd < 0 { return g_set_err("TCP connection failed"); }
        }

        let hreq = g_buf_new(1024);
        g_buf_puts(hreq, method); g_buf_push(hreq, 32); g_buf_puts(hreq, path);
        g_buf_puts(hreq, " HTTP/1.1\r\nHost: "); g_buf_puts(hreq, host_hdr);
        g_buf_puts(hreq, "\r\nConnection: close\r\n");
        if extra_headers && g_strlen(extra_headers) > 0 { g_buf_puts(hreq, extra_headers); }
        if body_len > 0 || g_streq(method, "POST") {
            g_buf_puts(hreq, "Content-Length: "); g_buf_put_i64(hreq, body_len); g_buf_puts(hreq, "\r\n");
        }
        g_buf_puts(hreq, "\r\n");

        let wok = gr_stream_write(is_tls, sess, sfd, deadline, g_buf_data(hreq), g_buf_len(hreq));
        g_buf_free(hreq);
        if wok && body_len > 0 {
            wok = gr_stream_write(is_tls, sess, sfd, deadline, body_ptr, body_len);
        }
        if !wok {
            if is_tls { tls_close(sess); } else { tcp_close(sfd); }
            return g_set_err("HTTP request write failed");
        }

        let cbuf = g_raw_alloc(65536);
        let rx_8b = g_alloc(8);
        let raw = g_buf_new(8192);
        let hdr_end = -1;
        let rd_ok = 1;
        while rd_ok {
            let n = gr_stream_read(is_tls, sess, sfd, deadline, cbuf, 65536, rx_8b, poll8, clk16);
            if n <= 0 { rd_ok = 0; }
            else {
                g_buf_append(raw, cbuf, n);
                if hdr_end < 0 {
                    let d = g_buf_data(raw);
                    let l = g_buf_len(raw);
                    let k = 0;
                    while k + 4 <= l && hdr_end < 0 {
                        if load8(d + k) == 13 && load8(d + k + 1) == 10
                            && load8(d + k + 2) == 13 && load8(d + k + 3) == 10 {
                            hdr_end = k + 4;
                        }
                        k = k + 1;
                    }
                }
            }
        }
        g_raw_free(cbuf, 65536);
        if is_tls { tls_close(sess); } else { tcp_close(sfd); }

        if hdr_end < 0 { g_buf_free(raw); return g_set_err("invalid HTTP response"); }
        let hdata = g_buf_data(raw);
        let sp = 0;
        while sp < hdr_end && load8(hdata + sp) != 32 { sp = sp + 1; }
        while sp < hdr_end && load8(hdata + sp) == 32 { sp = sp + 1; }
        let status = 0;
        while sp < hdr_end && load8(hdata + sp) >= 48 && load8(hdata + sp) <= 57 {
            status = status * 10 + (load8(hdata + sp) - 48);
            sp = sp + 1;
        }

        let is_chunked = 0;
        let location = 0;
        let pos = 0;
        while pos < hdr_end {
            let l0 = pos;
            while pos < hdr_end && load8(hdata + pos) != 10 { pos = pos + 1; }
            let ll = pos - l0;
            if pos < hdr_end { pos = pos + 1; }
            if ll > 0 && load8(hdata + l0 + ll - 1) == 13 { ll = ll - 1; }
            let line = g_strndup(hdata + l0, ll);
            if gr_starts_with_ci(line, "transfer-encoding:") && gr_contains_ci(line + 18, ll - 18, "chunked") {
                is_chunked = 1;
            } else if gr_starts_with_ci(line, "location:") {
                let v = line + 9;
                while load8(v) == 32 || load8(v) == 9 { v = v + 1; }
                location = g_strdup(v);
            }
        }

        if (status == 301 || status == 302 || status == 303 || status == 307 || status == 308) && location && redirs > 0 {
            g_buf_free(raw);
            if load8(location) == 47 {
                let sch = "http://";
                if is_tls { sch = "https://"; }
                cur_url = g_strjoin3(sch, host_hdr, location);
            } else {
                cur_url = location;
            }
            redirs = redirs - 1;
        } else {
            g_buf_clear(out_body);
            let bptr = hdata + hdr_end;
            let blen = g_buf_len(raw) - hdr_end;
            if is_chunked {
                let p = 0;
                while p < blen {
                    let l0 = p;
                    while p < blen && load8(bptr + p) != 10 { p = p + 1; }
                    let ll = p - l0;
                    if p < blen { p = p + 1; }
                    if ll > 0 && load8(bptr + l0 + ll - 1) == 13 { ll = ll - 1; }
                    let val = 0;
                    let k = 0;
                    while k < ll {
                        let hv = g_hex_val(load8(bptr + l0 + k));
                        if hv < 0 { k = ll; } else { val = (val << 4) | hv; k = k + 1; }
                    }
                    if val == 0 { p = blen; }
                    else {
                        if p + val > blen { val = blen - p; }
                        g_buf_append(out_body, bptr + p, val);
                        p = p + val;
                        if p < blen && load8(bptr + p) == 13 { p = p + 1; }
                        if p < blen && load8(bptr + p) == 10 { p = p + 1; }
                    }
                }
            } else if blen > 0 {
                g_buf_append(out_body, bptr, blen);
            }
            g_buf_free(raw);
            if out_final_url_p { store64(out_final_url_p, g_strdup(cur_url)); }
            return status;
        }
    }
    return -1;
}

fn gr_read_exact(fd, buf, n) {
    let off = 0;
    while off < n {
        let r = syscall(0, fd, buf + off, n - off, 0, 0, 0);
        if r == -4 { r = 0; }
        else if r <= 0 { return -1; }
        else { off = off + r; }
    }
    return 0;
}

fn gr_http_exec(method, url, extra_headers, body_ptr, body_len, allow_redirects, out_body, out_final_url_p) {
    // Isolate OpenSSL (~11 MiB shared libs + CA store) in a short-lived child for HTTPS requests
    // so the parent process never stacks OpenSSL RSS on top of pack indexing / worktree buffers!
    if g_starts_with(url, "https://") {
        let pfd = g_alloc(8);
        if syscall(293, pfd, 0, 0, 0, 0, 0) == 0 {
            let rfd = g_le32(pfd);
            let wfd = g_le32(pfd + 4);
            let pid = syscall(57, 0, 0, 0, 0, 0, 0);
            if pid == 0 {
                syscall(3, rfd, 0, 0, 0, 0, 0);
                let cbody = g_buf_new(8192);
                let cfurl_p = g_alloc(8);
                store64(cfurl_p, 0);
                let st = gr_http_raw_exec(method, url, extra_headers, body_ptr, body_len, allow_redirects, cbody, cfurl_p);
                let furl = load64(cfurl_p);
                let flen = 0;
                if furl { flen = g_strlen(furl); }
                let blen = g_buf_len(cbody);
                let emsg = 0;
                let elen = 0;
                if st < 0 { emsg = g_get_err(); elen = g_strlen(emsg); }
                let hdr = g_alloc(32);
                store64(hdr + 0, st);
                store64(hdr + 8, flen);
                store64(hdr + 16, blen);
                store64(hdr + 24, elen);
                g_write_all(wfd, hdr, 32);
                if flen > 0 { g_write_all(wfd, furl, flen); }
                if blen > 0 { g_write_all(wfd, g_buf_data(cbody), blen); }
                if elen > 0 { g_write_all(wfd, emsg, elen); }
                syscall(3, wfd, 0, 0, 0, 0, 0);
                syscall(231, 0, 0, 0, 0, 0, 0);
            } else if pid > 0 {
                syscall(3, wfd, 0, 0, 0, 0, 0);
                let hdr = g_alloc(32);
                let ok = (gr_read_exact(rfd, hdr, 32) == 0);
                let st = -1;
                if ok {
                    st = load64(hdr + 0);
                    let flen = load64(hdr + 8);
                    let blen = load64(hdr + 16);
                    let elen = load64(hdr + 24);
                    if flen > 0 {
                        let fs = g_alloc(flen + 1);
                        if gr_read_exact(rfd, fs, flen) == 0 {
                            store8(fs + flen, 0);
                            if out_final_url_p { store64(out_final_url_p, fs); }
                        } else { ok = 0; }
                    }
                    g_buf_clear(out_body);
                    if ok && blen > 0 {
                        if g_buf_reserve(out_body, blen) && gr_read_exact(rfd, g_buf_data(out_body), blen) == 0 {
                            store64(out_body + 8, blen);
                        } else { ok = 0; }
                    }
                    if ok && elen > 0 {
                        let es = g_alloc(elen + 1);
                        if gr_read_exact(rfd, es, elen) == 0 {
                            store8(es + elen, 0);
                            g_set_err(es);
                        }
                    }
                }
                syscall(3, rfd, 0, 0, 0, 0, 0);
                let wst = g_alloc(8);
                while syscall(61, pid, wst, 0, 0, 0, 0) == -4 { }
                if !ok { return g_set_err("HTTPS helper process failed"); }
                return st;
            }
            syscall(3, rfd, 0, 0, 0, 0, 0);
            syscall(3, wfd, 0, 0, 0, 0, 0);
        }
    }
    return gr_http_raw_exec(method, url, extra_headers, body_ptr, body_len, allow_redirects, out_body, out_final_url_p);
}

fn gr_base_from_info_refs(final_url, fallback_base) {
    let idx = g_strstr(final_url, "/info/refs");
    if idx {
        return g_strndup(final_url, idx - final_url);
    }
    return fallback_base;
}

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

// ---- Streaming Upload-Pack Demuxer (Protocol v1 & v2, sideband-64k, shallow & unshallow) ----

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

// ds (128B):
// [0]=pack_fd, [8]=wbuf(64KiB), [16]=wused, [24]=pack_bytes, [32]=mode(0=hdr4,1=payload,3=raw),
// [40]=hdr_n, [48]=hdr4(4B), [56]=pkt_rem, [64]=pkt_type(0=unk,1=pack,2=prog,3=err,4=ctrl),
// [72]=ctrl_buf(1024B), [80]=ctrl_len, [88]=out_shallow(g_vec), [96]=failed, [104]=done_flush,
// [112]=out_unshallow(g_vec)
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
                    } else if clen >= 50 && g_memcmp(cbuf, "unshallow ", 10) == 0 {
                        let tmp_oid = g_alloc(24);
                        if g_hex_to_oid(cbuf + 10, tmp_oid) && load64(ds + 112) {
                            g_vec_push(load64(ds + 112), g_strndup(cbuf + 10, 40));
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

fn gr_http_download_child(pu, auth_hdr, is_v2, req_ptr, req_len, pack_wr_fd, meta_wr_fd) {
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
        syscall(54, sfd, 6, 1, one4, 4, 0);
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
        syscall(54, fd, 6, 1, one4, 4, 0);
    }

    let hreq = g_buf_new(1024);
    g_buf_puts(hreq, "POST "); g_buf_puts(hreq, path); g_buf_puts(hreq, " HTTP/1.1\r\nHost: ");
    g_buf_puts(hreq, host_hdr);
    g_buf_puts(hreq, "\r\nUser-Agent: git/2.45.0 (flexgit)\r\nContent-Type: application/x-git-upload-pack-request\r\nAccept: application/x-git-upload-pack-result\r\n");
    if is_v2 { g_buf_puts(hreq, "Git-Protocol: version=2\r\n"); }
    g_buf_puts(hreq, "Content-Length: ");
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
    let child_unshallow = g_vec_new(8);
    let wbuf = g_raw_alloc(65536);
    let ds = g_alloc(128);
    g_memset(ds, 0, 128);
    store64(ds + 0, pack_wr_fd);
    store64(ds + 8, wbuf);
    store64(ds + 72, g_alloc(1024));
    store64(ds + 88, child_shallow);
    store64(ds + 112, child_unshallow);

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
    si = 0;
    while si < g_vec_len(child_unshallow) {
        let line = g_strjoin3("U", g_vec_get(child_unshallow, si), "\n");
        g_write_all(meta_wr_fd, line, g_strlen(line));
        si = si + 1;
    }
    return 0;
}

fn gr_http_stream_upload_pack(repo, url, auth_hdr, is_v2, req_ptr, req_len, out_pack_path, out_shallow, out_unshallow, out_pack_oid) {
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
        let code = gr_http_download_child(pu, auth_hdr, is_v2, req_ptr, req_len, pack_wr, meta_wr);
        syscall(3, meta_wr, 0, 0, 0, 0, 0);
        syscall(60, code, 0, 0, 0, 0, 0);
    }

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
            } else if tag == 85 && llen >= 41 && out_unshallow { // 'U'
                g_vec_push(out_unshallow, g_strndup(mdata + s0 + 1, 40));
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
    return git_pack_stream_finish(ps, out_pack_oid);
}

fn gr_http_post_file(url, content_type, accept, auth_hdr, file_path, out_resp) {
    let pu = g_alloc(40);
    if gr_parse_http_url(url, pu) < 0 { return -1; }
    let rfd = syscall(2, file_path, 0, 0, 0, 0, 0);
    if rfd < 0 { return g_set_err("cannot open request file for HTTP POST"); }
    let st = g_alloc(144);
    if syscall(5, rfd, st, 0, 0, 0, 0) < 0 {
        syscall(3, rfd, 0, 0, 0, 0, 0);
        return g_set_err("cannot stat request file");
    }
    let body_len = g_stat_size(st);

    let is_tls = load64(pu + 0);
    let host = load64(pu + 8);
    let port_str = load64(pu + 16);
    let host_hdr = load64(pu + 24);
    let path = load64(pu + 32);

    let timeout = 300000;
    let sess = 0;
    let sfd = -1;
    let poll8 = g_alloc(8);
    let clk16 = g_alloc(16);
    let deadline = gr_now_ms(clk16) + timeout;
    if is_tls {
        sess = tls_connect(host, port_str, timeout);
        if !sess {
            syscall(3, rfd, 0, 0, 0, 0, 0);
            return g_set_err("TLS connection failed");
        }
        let one4 = g_alloc(8); g_put_le32(one4, 1);
        syscall(54, load64(sess + 16), 6, 1, one4, 4, 0);
    } else {
        sfd = tcp_connect(host, port_str, timeout);
        if sfd < 0 {
            syscall(3, rfd, 0, 0, 0, 0, 0);
            return g_set_err("TCP connection failed");
        }
        let one4 = g_alloc(8); g_put_le32(one4, 1);
        syscall(54, sfd, 6, 1, one4, 4, 0);
    }

    let hreq = g_buf_new(1024);
    g_buf_puts(hreq, "POST "); g_buf_puts(hreq, path); g_buf_puts(hreq, " HTTP/1.1\r\nHost: ");
    g_buf_puts(hreq, host_hdr);
    g_buf_puts(hreq, "\r\nUser-Agent: git/2.45.0 (flexgit)\r\nContent-Type: ");
    g_buf_puts(hreq, content_type);
    g_buf_puts(hreq, "\r\nAccept: ");
    g_buf_puts(hreq, accept);
    g_buf_puts(hreq, "\r\nContent-Length: ");
    g_buf_put_i64(hreq, body_len);
    g_buf_puts(hreq, "\r\nConnection: close\r\n");
    if auth_hdr && g_strlen(auth_hdr) > 0 { g_buf_puts(hreq, auth_hdr); }
    g_buf_puts(hreq, "\r\n");

    let wok = gr_stream_write(is_tls, sess, sfd, deadline, g_buf_data(hreq), g_buf_len(hreq));
    g_buf_free(hreq);

    let cbuf = g_raw_alloc(1048576);
    let done_w = 0;
    while wok && !done_w {
        let nr = syscall(0, rfd, cbuf, 1048576, 0, 0, 0);
        if nr == -4 { nr = 0; }
        else if nr < 0 { wok = 0; }
        else if nr == 0 { done_w = 1; }
        else { wok = gr_stream_write(is_tls, sess, sfd, deadline, cbuf, nr); }
    }
    syscall(3, rfd, 0, 0, 0, 0, 0);
    if !wok {
        g_raw_free(cbuf, 1048576);
        if is_tls { tls_close(sess); } else { tcp_close(sfd); }
        return g_set_err("HTTP POST upload failed");
    }

    let rx_8b = g_alloc(8);
    let raw = g_buf_new(4096);
    let hdr_end = -1;
    let rd_ok = 1;
    while rd_ok {
        let n = gr_stream_read(is_tls, sess, sfd, deadline, cbuf, 65536, rx_8b, poll8, clk16);
        if n <= 0 { rd_ok = 0; }
        else {
            g_buf_append(raw, cbuf, n);
            if hdr_end < 0 {
                let d = g_buf_data(raw);
                let l = g_buf_len(raw);
                let k = 0;
                while k + 4 <= l && hdr_end < 0 {
                    if load8(d + k) == 13 && load8(d + k + 1) == 10
                        && load8(d + k + 2) == 13 && load8(d + k + 3) == 10 {
                        hdr_end = k + 4;
                    }
                    k = k + 1;
                }
            }
        }
    }
    g_raw_free(cbuf, 1048576);
    if is_tls { tls_close(sess); } else { tcp_close(sfd); }

    if hdr_end < 0 {
        g_buf_free(raw);
        return g_set_err("invalid HTTP POST response");
    }
    let hdata = g_buf_data(raw);
    let sp = 0;
    while sp < hdr_end && load8(hdata + sp) != 32 { sp = sp + 1; }
    while sp < hdr_end && load8(hdata + sp) == 32 { sp = sp + 1; }
    let status = 0;
    while sp < hdr_end && load8(hdata + sp) >= 48 && load8(hdata + sp) <= 57 {
        status = status * 10 + (load8(hdata + sp) - 48);
        sp = sp + 1;
    }

    let is_chunked = 0;
    let pos = 0;
    while pos < hdr_end {
        let l0 = pos;
        while pos < hdr_end && load8(hdata + pos) != 10 { pos = pos + 1; }
        let ll = pos - l0;
        if pos < hdr_end { pos = pos + 1; }
        if ll > 0 && load8(hdata + l0 + ll - 1) == 13 { ll = ll - 1; }
        let line = g_str_lower(g_strndup(hdata + l0, ll));
        if g_starts_with(line, "transfer-encoding:") && g_strstr(line, "chunked") {
            is_chunked = 1;
        }
    }

    g_buf_clear(out_resp);
    let bptr = hdata + hdr_end;
    let blen = g_buf_len(raw) - hdr_end;
    if is_chunked {
        let p = 0;
        while p < blen {
            let l0 = p;
            while p < blen && load8(bptr + p) != 10 { p = p + 1; }
            let ll = p - l0;
            if p < blen { p = p + 1; }
            if ll > 0 && load8(bptr + l0 + ll - 1) == 13 { ll = ll - 1; }
            let val = 0;
            let k = 0;
            while k < ll {
                let hv = g_hex_val(load8(bptr + l0 + k));
                if hv < 0 { k = ll; } else { val = (val << 4) | hv; k = k + 1; }
            }
            if val == 0 { p = blen; }
            else {
                if p + val > blen { val = blen - p; }
                g_buf_append(out_resp, bptr + p, val);
                p = p + val;
                if p < blen && load8(bptr + p) == 13 { p = p + 1; }
                if p < blen && load8(bptr + p) == 10 { p = p + 1; }
            }
        }
    } else if blen > 0 {
        g_buf_append(out_resp, bptr, blen);
    }
    g_buf_free(raw);
    return status;
}

// Streaming HTTP/1.1 Transfer-Encoding: chunked POST reading body live from src_fd (e.g. pipe2)!
// Eliminates writing huge temporary packfiles to disk & overlaps pack build with server receive-pack!
fn gr_http_post_chunked_fd(url, content_type, accept, auth_hdr, src_fd, out_resp) {
    let pu = g_alloc(40);
    if gr_parse_http_url(url, pu) < 0 { return -1; }

    let is_tls = load64(pu + 0);
    let host = load64(pu + 8);
    let port_str = load64(pu + 16);
    let host_hdr = load64(pu + 24);
    let path = load64(pu + 32);

    let timeout = 300000;
    let sess = 0;
    let sfd = -1;
    let poll8 = g_alloc(8);
    let clk16 = g_alloc(16);
    let deadline = gr_now_ms(clk16) + timeout;
    if is_tls {
        sess = tls_connect(host, port_str, timeout);
        if !sess { return g_set_err("TLS connection failed"); }
        let one4 = g_alloc(8); g_put_le32(one4, 1);
        syscall(54, load64(sess + 16), 6, 1, one4, 4, 0);
    } else {
        sfd = tcp_connect(host, port_str, timeout);
        if sfd < 0 { return g_set_err("TCP connection failed"); }
        let one4 = g_alloc(8); g_put_le32(one4, 1);
        syscall(54, sfd, 6, 1, one4, 4, 0);
    }

    let hreq = g_buf_new(1024);
    g_buf_puts(hreq, "POST "); g_buf_puts(hreq, path); g_buf_puts(hreq, " HTTP/1.1\r\nHost: ");
    g_buf_puts(hreq, host_hdr);
    g_buf_puts(hreq, "\r\nUser-Agent: git/2.45.0 (flexgit)\r\nContent-Type: ");
    g_buf_puts(hreq, content_type);
    g_buf_puts(hreq, "\r\nAccept: ");
    g_buf_puts(hreq, accept);
    g_buf_puts(hreq, "\r\nTransfer-Encoding: chunked\r\nConnection: close\r\n");
    if auth_hdr && g_strlen(auth_hdr) > 0 { g_buf_puts(hreq, auth_hdr); }
    g_buf_puts(hreq, "\r\n");

    let wok = gr_stream_write(is_tls, sess, sfd, deadline, g_buf_data(hreq), g_buf_len(hreq));
    g_buf_free(hreq);

    // Frame buffer: [0..15]=hex header room, [16..262159]=256 KiB payload, [262160..262161]=\r\n
    let fbuf = g_raw_alloc(262208);
    let hex_chars = "0123456789abcdef";
    let done_w = 0;
    while wok && !done_w {
        let nr = syscall(0, src_fd, fbuf + 16, 262144, 0, 0, 0);
        if nr == -4 { nr = 0; }
        else if nr < 0 { wok = 0; }
        else if nr == 0 { done_w = 1; }
        else {
            let p = 14;
            store8(fbuf + 14, 13);
            store8(fbuf + 15, 10);
            let v = nr;
            while v > 0 {
                p = p - 1;
                store8(fbuf + p, load8(hex_chars + (v & 15)));
                v = v >> 4;
            }
            store8(fbuf + 16 + nr, 13);
            store8(fbuf + 16 + nr + 1, 10);
            wok = gr_stream_write(is_tls, sess, sfd, deadline, fbuf + p, (16 - p) + nr + 2);
        }
    }
    if wok {
        wok = gr_stream_write(is_tls, sess, sfd, deadline, "0\r\n\r\n", 5);
    }
    if !wok {
        g_raw_free(fbuf, 262208);
        if is_tls { tls_close(sess); } else { tcp_close(sfd); }
        return g_set_err("HTTP chunked POST upload failed");
    }

    let rx_8b = g_alloc(8);
    let raw = g_buf_new(4096);
    let hdr_end = -1;
    let rd_ok = 1;
    while rd_ok {
        let n = gr_stream_read(is_tls, sess, sfd, deadline, fbuf, 65536, rx_8b, poll8, clk16);
        if n <= 0 { rd_ok = 0; }
        else {
            g_buf_append(raw, fbuf, n);
            if hdr_end < 0 {
                let d = g_buf_data(raw);
                let l = g_buf_len(raw);
                let k = 0;
                while k + 4 <= l && hdr_end < 0 {
                    if load8(d + k) == 13 && load8(d + k + 1) == 10
                        && load8(d + k + 2) == 13 && load8(d + k + 3) == 10 {
                        hdr_end = k + 4;
                    }
                    k = k + 1;
                }
            }
        }
    }
    g_raw_free(fbuf, 262208);
    if is_tls { tls_close(sess); } else { tcp_close(sfd); }

    if hdr_end < 0 { g_buf_free(raw); return g_set_err("invalid HTTP POST response"); }
    let hdata = g_buf_data(raw);
    let sp = 0;
    while sp < hdr_end && load8(hdata + sp) != 32 { sp = sp + 1; }
    while sp < hdr_end && load8(hdata + sp) == 32 { sp = sp + 1; }
    let status = 0;
    while sp < hdr_end && load8(hdata + sp) >= 48 && load8(hdata + sp) <= 57 {
        status = status * 10 + (load8(hdata + sp) - 48);
        sp = sp + 1;
    }

    let is_chunked = 0;
    let pos = 0;
    while pos < hdr_end {
        let l0 = pos;
        while pos < hdr_end && load8(hdata + pos) != 10 { pos = pos + 1; }
        let ll = pos - l0;
        if pos < hdr_end { pos = pos + 1; }
        if ll > 0 && load8(hdata + l0 + ll - 1) == 13 { ll = ll - 1; }
        let line = g_str_lower(g_strndup(hdata + l0, ll));
        if g_starts_with(line, "transfer-encoding:") && g_strstr(line, "chunked") { is_chunked = 1; }
    }

    g_buf_clear(out_resp);
    let bptr = hdata + hdr_end;
    let blen = g_buf_len(raw) - hdr_end;
    if is_chunked {
        let p = 0;
        while p < blen {
            let l0 = p;
            while p < blen && load8(bptr + p) != 10 { p = p + 1; }
            let ll = p - l0;
            if p < blen { p = p + 1; }
            if ll > 0 && load8(bptr + l0 + ll - 1) == 13 { ll = ll - 1; }
            let val = 0;
            let k = 0;
            while k < ll {
                let hv = g_hex_val(load8(bptr + l0 + k));
                if hv < 0 { k = ll; } else { val = (val << 4) | hv; k = k + 1; }
            }
            if val == 0 { p = blen; }
            else {
                if p + val > blen { val = blen - p; }
                g_buf_append(out_resp, bptr + p, val);
                p = p + val;
                if p < blen && load8(bptr + p) == 13 { p = p + 1; }
                if p < blen && load8(bptr + p) == 10 { p = p + 1; }
            }
        }
    } else if blen > 0 {
        g_buf_append(out_resp, bptr, blen);
    }
    g_buf_free(raw);
    return status;
}

// ---- Shallow Boundary File (.git/shallow) Helpers ----

fn gr_read_shallow_oids(repo) {
    let out = g_vec_new(8);
    let spath = g_path_join(git_repo_git_dir(repo), "shallow");
    if !g_exists(spath) { return out; }
    let buf = g_buf_new(512);
    if g_read_file(spath, buf) == 0 {
        let data = g_buf_data(buf);
        let len = g_buf_len(buf);
        let pos = 0;
        let tmp = g_alloc(24);
        while pos < len {
            let s0 = pos;
            while pos < len && load8(data + pos) != 10 && load8(data + pos) != 13 { pos = pos + 1; }
            let ll = pos - s0;
            while pos < len && (load8(data + pos) == 10 || load8(data + pos) == 13) { pos = pos + 1; }
            if ll >= 40 && g_hex_to_oid(data + s0, tmp) {
                g_vec_push(out, g_strndup(data + s0, 40));
            }
        }
    }
    g_buf_free(buf);
    return out;
}

fn gr_vec_has_str(v, s) {
    if !v { return 0; }
    let i = 0;
    while i < g_vec_len(v) {
        if g_streq(g_vec_get(v, i), s) { return 1; }
        i = i + 1;
    }
    return 0;
}

fn gr_write_shallow_file(repo, add_hex_vec, remove_hex_vec) {
    let has_add = (add_hex_vec && g_vec_len(add_hex_vec) > 0);
    let has_rem = (remove_hex_vec && g_vec_len(remove_hex_vec) > 0);
    if !has_add && !has_rem { return 0; }

    let spath = g_path_join(git_repo_git_dir(repo), "shallow");
    let cur = gr_read_shallow_oids(repo);
    let merged = g_vec_new(16);

    let i = 0;
    while i < g_vec_len(cur) {
        let h = g_vec_get(cur, i);
        if !gr_vec_has_str(remove_hex_vec, h) && !gr_vec_has_str(merged, h) {
            g_vec_push(merged, h);
        }
        i = i + 1;
    }
    if has_add {
        i = 0;
        while i < g_vec_len(add_hex_vec) {
            let h = g_vec_get(add_hex_vec, i);
            if !gr_vec_has_str(remove_hex_vec, h) && !gr_vec_has_str(merged, h) {
                g_vec_push(merged, h);
            }
            i = i + 1;
        }
    }
    g_vec_free(cur);

    let rc = 0;
    if g_vec_len(merged) == 0 {
        if g_exists(spath) { g_unlink(spath); }
    } else {
        let out = g_buf_new(256);
        i = 0;
        while i < g_vec_len(merged) {
            g_buf_puts(out, g_vec_get(merged, i));
            g_buf_push(out, 10);
            i = i + 1;
        }
        rc = g_write_file_atomic(spath, g_buf_data(out), g_buf_len(out), 420);
        g_buf_free(out);
    }
    g_vec_free(merged);
    return rc;
}

// ---- Promisor Remote (Partial Clone) On-Demand Lazy Object Fetcher ----

fn git_promisor_invalidate_cache() {
    gp_prom_repo = 0;
    gp_prom_rem = 0;
    return 0;
}

fn git_promisor_remote(repo) {
    if !repo { return 0; }
    if gp_prom_repo == repo { return gp_prom_rem; }
    let cfg = g_path_join(git_repo_git_dir(repo), "config");
    let prem = git_config_get_file(cfg, "extensions", 0, "partialclone");
    gp_prom_repo = repo;
    gp_prom_rem = prem;
    return prem;
}

fn git_promisor_filter(repo, rem_name) {
    if !repo || !rem_name { return 0; }
    let cfg = g_path_join(git_repo_git_dir(repo), "config");
    return git_config_get_file(cfg, "remote", rem_name, "partialclonefilter");
}

fn git_promisor_mark_pack(repo, pack_oid20) {
    if !pack_oid20 || g_oid_is_zero(pack_oid20) { return 0; }
    let pack_dir = g_path_join(git_repo_odb_dir(repo), "pack");
    let phex = g_oid_hex_alloc(pack_oid20);
    let pack_path = g_path_join(pack_dir, g_strjoin3("pack-", phex, ".pack"));
    if !g_exists(pack_path) { return 0; }
    let prom_path = g_path_join(pack_dir, g_strjoin3("pack-", phex, ".promisor"));
    if g_exists(prom_path) { return 0; }
    return g_write_file(prom_path, "", 0, 420);
}

fn gp_promisor_discover_endpoint(raw_url) {
    if gp_prom_url_raw && g_streq(gp_prom_url_raw, raw_url) && gp_prom_url_eff {
        return 0;
    }
    let prep = g_alloc(16);
    gr_http_prepare_url(raw_url, prep);
    let base_url = load64(prep);
    let auth_hdr = load64(prep + 8);
    let disc_url = g_strjoin2(base_url, "/info/refs?service=git-upload-pack");
    let hdrs = g_strjoin2("User-Agent: git/2.45.0 (flexgit)\r\nGit-Protocol: version=2\r\nAccept: */*\r\n", auth_hdr);
    let redirs = 5;
    if g_strlen(auth_hdr) > 0 { redirs = 0; }

    let resp = g_buf_new(4096);
    let final_url_p = g_alloc(8);
    let status = gr_http_exec("GET", disc_url, hdrs, 0, 0, redirs, resp, final_url_p);
    if status < 0 || (status != 200 && status != 304) {
        g_buf_free(resp);
        return -1;
    }
    let is_v2_p = g_alloc(8);
    git_pkt_parse_v2_caps(g_buf_data(resp), g_buf_len(resp), is_v2_p, 0);
    g_buf_free(resp);

    gp_prom_url_raw = g_strdup(raw_url);
    gp_prom_url_eff = gr_base_from_info_refs(load64(final_url_p), base_url);
    gp_prom_auth = auth_hdr;
    gp_prom_is_v2 = load64(is_v2_p);
    return 0;
}

// Fetch a batch of missing OIDs from the configured promisor remote in ONE single network/local pack!
fn git_promisor_fetch_oids(repo, oid_vec) {
    if gp_in_promisor || !oid_vec || g_vec_len(oid_vec) == 0 { return 0; }
    let prem = git_promisor_remote(repo);
    if !prem { return -1; }
    let url = git_remote_get_url(repo, prem);
    if !url { return -1; }

    // Filter to unique locally-missing OIDs (open-addressed hash dedup!)
    let n_in = g_vec_len(oid_vec);
    let ht_cap = 16;
    while ht_cap < n_in * 2 { ht_cap = ht_cap * 2; }
    let ht = g_raw_alloc(ht_cap * 8);
    let mask = ht_cap - 1;
    let missing = g_vec_new(16);
    let odb = git_repo_odb_dir(repo);
    let i = 0;
    while i < n_in {
        let oid = g_vec_get(oid_vec, i);
        if oid && !g_oid_is_zero(oid) {
            if !git_pack_exists(repo, oid) && !g_exists(gp_loose_path(odb, oid)) {
                let h = g_be32(oid) & mask;
                let dup = 0;
                while load64(ht + h * 8) != 0 && !dup {
                    if g_oid_eq(load64(ht + h * 8), oid) { dup = 1; }
                    else { h = (h + 1) & mask; }
                }
                if !dup {
                    store64(ht + h * 8, oid);
                    g_vec_push(missing, oid);
                }
            }
        }
        i = i + 1;
    }
    g_raw_free(ht, ht_cap * 8);

    if g_vec_len(missing) == 0 {
        g_vec_free(missing);
        return 0;
    }

    gp_in_promisor = 1;
    let rc = 0;
    let pack_oid = g_alloc(24);
    g_oid_zero(pack_oid);

    if gr_is_ssh_url(url) {
        let pack_dir = g_path_join(odb, "pack");
        g_mkdir_p(pack_dir, 493);
        let pid = syscall(39, 0, 0, 0, 0, 0, 0);
        let tmp_pack = g_path_join(pack_dir, g_strjoin2("tmp_prom_", g_i64_to_str(pid)));
        rc = gr_ssh_fetch_missing(repo, url, missing, tmp_pack, pack_oid);
        if !rc { rc = git_promisor_mark_pack(repo, pack_oid); }
    } else if !gr_is_http_url(url) {
        // Local promisor repository: pack ONLY the requested missing objects directly!
        let rpath = gr_local_path_from_url(url);
        let rrepo = git_repo_open(rpath);
        if !rrepo {
            rc = g_set_err("cannot open local promisor repository");
        } else {
            let pack_dir = g_path_join(odb, "pack");
            g_mkdir_p(pack_dir, 493);
            let pid = syscall(39, 0, 0, 0, 0, 0, 0);
            let tmp_pack = g_path_join(pack_dir, g_strjoin2("tmp_prom_", g_i64_to_str(pid)));
            let pfd = syscall(2, tmp_pack, 577, 420, 0, 0, 0);
            if pfd < 0 {
                rc = g_set_err("cannot create temp promisor pack");
            } else {
                rc = git_pack_build_to_fd(rrepo, missing, pfd, 0);
                syscall(3, pfd, 0, 0, 0, 0, 0);
                if rc == 0 {
                    rc = git_pack_index_file(repo, tmp_pack, 1, pack_oid);
                }
                if rc < 0 { g_unlink(tmp_pack); }
                else { git_promisor_mark_pack(repo, pack_oid); }
            }
        }
    } else {
        // Smart HTTP(S) promisor fetch: try DIRECT 1-RTT Protocol v2 POST first (skips GET /info/refs,
        // avoids loading OpenSSL in the parent process, and cuts an entire TLS+HTTP round-trip!).
        // Falls back to /info/refs discovery automatically on redirects or Protocol v1 servers.
        let pack_dir = g_path_join(odb, "pack");
        g_mkdir_p(pack_dir, 493);
        let pid = syscall(39, 0, 0, 0, 0, 0, 0);
        let tmp_pack = g_path_join(pack_dir, g_strjoin2("tmp_prom_", g_i64_to_str(pid)));

        let tried_direct = 0;
        let need_fallback = 1;
        if !(gp_prom_url_raw && g_streq(gp_prom_url_raw, url) && gp_prom_url_eff) {
            tried_direct = 1;
            let prep = g_alloc(16);
            gr_http_prepare_url(url, prep);
            let base_url = load64(prep);
            let auth_hdr = load64(prep + 8);
            let req = g_buf_new(4096);
            git_pkt_write_str(req, "command=fetch\n");
            git_pkt_write_str(req, "agent=flexgit/0.1\n");
            git_pkt_delim(req);
            git_pkt_write_str(req, "ofs-delta\n");
            git_pkt_write_str(req, "no-progress\n");
            i = 0;
            while i < g_vec_len(missing) {
                git_pkt_write_str(req, g_strjoin3("want ", g_oid_hex_alloc(g_vec_get(missing, i)), "\n"));
                i = i + 1;
            }
            git_pkt_write_str(req, "done\n");
            git_pkt_flush(req);

            let post_url = g_strjoin2(base_url, "/git-upload-pack");
            rc = gr_http_stream_upload_pack(repo, post_url, auth_hdr, 1,
                g_buf_data(req), g_buf_len(req), tmp_pack, 0, 0, pack_oid);
            g_buf_free(req);
            if rc == 0 {
                gp_prom_url_raw = g_strdup(url);
                gp_prom_url_eff = base_url;
                gp_prom_auth = auth_hdr;
                gp_prom_is_v2 = 1;
                git_promisor_mark_pack(repo, pack_oid);
                need_fallback = 0;
            } else {
                g_unlink(tmp_pack);
                g_clear_err();
            }
        }

        if need_fallback {
            if gp_promisor_discover_endpoint(url) < 0 {
                rc = -1;
            } else {
                let req = g_buf_new(4096);
                if gp_prom_is_v2 {
                    git_pkt_write_str(req, "command=fetch\n");
                    git_pkt_write_str(req, "agent=flexgit/0.1\n");
                    git_pkt_delim(req);
                    git_pkt_write_str(req, "ofs-delta\n");
                    git_pkt_write_str(req, "no-progress\n");
                    i = 0;
                    while i < g_vec_len(missing) {
                        git_pkt_write_str(req, g_strjoin3("want ", g_oid_hex_alloc(g_vec_get(missing, i)), "\n"));
                        i = i + 1;
                    }
                    git_pkt_write_str(req, "done\n");
                    git_pkt_flush(req);
                } else {
                    i = 0;
                    while i < g_vec_len(missing) {
                        let hex = g_oid_hex_alloc(g_vec_get(missing, i));
                        if i == 0 {
                            git_pkt_write_str(req, g_strjoin3("want ", hex, " side-band-64k ofs-delta no-progress agent=flexgit/0.1\n"));
                        } else {
                            git_pkt_write_str(req, g_strjoin3("want ", hex, "\n"));
                        }
                        i = i + 1;
                    }
                    git_pkt_flush(req);
                    git_pkt_write_str(req, "done\n");
                }

                let post_url = g_strjoin2(gp_prom_url_eff, "/git-upload-pack");
                rc = gr_http_stream_upload_pack(repo, post_url, gp_prom_auth, gp_prom_is_v2,
                    g_buf_data(req), g_buf_len(req), tmp_pack, 0, 0, pack_oid);
                g_buf_free(req);
                if rc < 0 { g_unlink(tmp_pack); }
                else { git_promisor_mark_pack(repo, pack_oid); }
            }
        }
    }

    g_vec_free(missing);
    gp_in_promisor = 0;
    return rc;
}

fn git_promisor_fetch_one(repo, oid20) {
    if gp_in_promisor || !git_promisor_remote(repo) { return -1; }
    let v = g_vec_new(2);
    g_vec_push(v, oid20);
    let rc = git_promisor_fetch_oids(repo, v);
    g_vec_free(v);
    return rc;
}
