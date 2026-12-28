// One SSH transport and a single non-PTY exec channel per Git operation.
// The repository cannot select a client program, identity or trust file.
import "ssh-url.flex";
import "../ssh/route.flex";
import "../ssh/identity-agent.flex";

fn gr_ssh_local_user() {
    let user = g_getenv("USER");
    if g_strlen(user) { return user; }
    user = g_getenv("LOGNAME");
    if g_strlen(user) { return user; }
    // A minimal environment may have HOME alone. Resolve the effective
    // user locally without loading an NSS module or invoking a program.
    let uid = syscall(107, 0, 0, 0, 0, 0, 0);
    let buf = g_buf_new(4096);
    if g_read_file("/etc/passwd", buf) == 0 {
        let line = g_buf_data(buf);
        while load8(line) && !g_strlen(user) {
            let next = g_strchr(line, 10);
            if next { store8(next, 0); next = next + 1; }
            else { next = line + g_strlen(line); }
            let name = g_strchr(line, 58);
            if name {
                let id = g_strchr(name + 1, 58);
                if id {
                    let end = g_strchr(id + 1, 58);
                    if end && end - id <= 11 && scfg_uint(id + 1, end - id - 1, 2147483647) == uid {
                        user = g_strndup(line, name - line);
                    }
                }
            }
            line = next;
        }
    }
    g_buf_free(buf);
    return user;
}

fn gr_ssh_config(endpoint, home, local_user, file) {
    let known = g_getenv("FLEXGIT_SSH_KNOWN_HOSTS");
    let identity = g_getenv("FLEXGIT_SSH_IDENTITY");
    if file && !g_streq(file, "none") && !g_starts_with(file, "~/") && load8(file) != 47 { return 0; }
    let c = ssh_config_new(home, local_user);
    if !c { return 0; }
    let user = load64(endpoint + 8);
    let port = load64(endpoint + 16);
    if !ssh_config_set(c, "StrictHostKeyChecking", "yes")
        || (user && !ssh_config_set(c, "User", user))
        || (port && !ssh_config_set(c, "Port", port))
        || (known && !ssh_config_set(c, "UserKnownHostsFile", known))
        || (identity && !ssh_config_set(c, "IdentityFile", identity))
        || !ssh_config_resolve(c, load64(endpoint), file) { return ssh_config_free(c); }
    return c;
}

// Relative paths would change the trust source under flexgit -C. Apply
// the same restriction to each independently configured jump host.
fn gr_ssh_paths(c) {
    if !ssh_config_known(c) || load8(ssh_config_known(c)) != 47 { return 0; }
    let i = 0;
    while ssh_config_identity(c, i) {
        if load8(ssh_config_identity(c, i)) != 47 { return 0; }
        i = i + 1;
    }
    i = 0;
    while ssh_config_certificate(c, i) {
        if load8(ssh_config_certificate(c, i)) != 47 { return 0; }
        i = i + 1;
    }
    return 1;
}

fn gr_ssh_login(s, c, agent) {
    if !s { return g_set_err("SSH connection or key exchange failed"); }
    if !ssh_verify_host(s, ssh_config_known(c)) {
        return g_set_err(g_strjoin2("SSH host key verification failed for ", ssh_config_host(c)));
    }
    if agent {
        let path = ssh_config_agent(c);
        if !path || g_streq(path, "SSH_AUTH_SOCK") { path = g_getenv("SSH_AUTH_SOCK"); }
        if !path || load8(path) != 47 || !ssh_auth_config_agent(s, c, path) {
            return g_set_err("SSH agent authentication failed");
        }
    } else if !ssh_auth_config(s, c) {
        return g_set_err("SSH public-key authentication failed");
    }
    return 0;
}

// [0] borrowed destination session, [8] read stream tag, [16] route owner,
// [24] diagnostic bytes written, [32] captured capabilities, [40/48]
// read-ahead cursor and end, [56] destination config, [64] shallow source
// boundaries, [72..] one Git pkt-line and one SSH data packet.
fn gr_ssh_size() { return 72 + 65536 + 32768; }
fn gr_ssh_data(w) { return w + 72; }
fn gr_ssh_free(w) {
    if w {
        if load64(w + 16) { ssh_route_free(load64(w + 16)); }
        ssh_config_free(load64(w + 56));
        g_vec_free(load64(w + 64));
        g_raw_free(w, gr_ssh_size());
    }
    return 0;
}

fn gr_ssh_start(w, endpoint, command) {
    let home = g_getenv("HOME");
    let local_user = gr_ssh_local_user();
    let file = g_getenv("FLEXGIT_SSH_CONFIG");
    let auth = g_getenv("FLEXGIT_SSH_AUTH");
    if auth && !g_streq(auth, "key") && !g_streq(auth, "agent") {
        return g_set_err("FLEXGIT_SSH_AUTH must be key or agent");
    }
    let c = gr_ssh_config(endpoint, home, local_user, file);
    if !c { return g_set_err("invalid SSH configuration or local account"); }
    store64(w + 56, c);
    let route = ssh_route_new(c, home, local_user, file);
    if !route { return g_set_err("invalid SSH route"); }
    store64(w + 16, route);
    let i = 0;
    while i <= ssh_route_count(route) {
        if !gr_ssh_paths(ssh_route_config(route, i)) { return g_set_err("SSH trust and identity paths must be absolute"); }
        i = i + 1;
    }
    let s = ssh_route_open(route);
    i = 0;
    while i < ssh_route_count(route) {
        if gr_ssh_login(s, ssh_route_config(route, i), 0) < 0 { return -1; }
        s = ssh_route_next(route);
        i = i + 1;
    }
    if gr_ssh_login(s, c, g_streq(auth, "agent")) < 0 { return -1; }
    store64(w, s);
    if !ssh_channel_exec(s, command) { return g_set_err("SSH server refused Git service"); }
    return 0;
}

fn gr_ssh_open(url, receive) {
    let endpoint = gr_ssh_url(url);
    if !endpoint { g_set_err("invalid SSH repository URL"); return 0; }
    let command = gr_ssh_command(load64(endpoint + 24), receive);
    if !command { g_set_err("invalid or oversized SSH repository path"); return 0; }
    let w = g_raw_alloc(gr_ssh_size());
    if !w { g_set_err("cannot allocate SSH stream"); }
    else if gr_ssh_start(w, endpoint, command) < 0 { w = gr_ssh_free(w); }
    return w;
}

// Drain remote stderr and Git progress separately from the protocol.
// Never relay terminal escapes, even from a trusted host's repository hooks.
fn gr_ssh_diagnostic(w, p, n) {
    let used = load64(w + 24);
    if n > 8192 - used { n = 8192 - used; }
    if n <= 0 { return 0; }
    let i = 0;
    while i < n {
        let b = load8(p + i);
        if b != 10 && (b < 32 || b > 126) { store8(p + i, 63); }
        i = i + 1;
    }
    store64(w + 24, used + n);
    return g_write_all(2, p, n);
}

// Clamp a read to the unread part of one SSH packet. The caller advances
// the cursor by exactly this much, including on a split pkt-line header.
fn gr_ssh_read_count(at, end, size) {
    if size < 1 || at < 0 || at >= end || end > 32768 { return -1; }
    if size > end - at { return end - at; }
    return size;
}

fn gr_ssh_read(w, dst, n) {
    let buf = gr_ssh_data(w) + 65536;
    while load64(w + 40) == load64(w + 48) {
        let got = ssh_channel_read(load64(w), buf, 32768, w + 8);
        if got < 0 { return g_set_err("SSH Git channel read failed"); }
        if !got { return 0; }
        if load64(w + 8) { gr_ssh_diagnostic(w, buf, got); }
        else {
            store64(w + 40, 0);
            store64(w + 48, got);
        }
    }
    let at = load64(w + 40);
    n = gr_ssh_read_count(at, load64(w + 48), n);
    if n < 0 { return g_set_err("invalid SSH Git buffer extent"); }
    g_memcpy(dst, buf + at, n);
    store64(w + 40, at + n);
    return n;
}

fn gr_ssh_exact(w, dst, n) {
    while n > 0 {
        let got = gr_ssh_read(w, dst, n);
        if got < 0 { return -1; }
        if !got { return g_set_err("truncated Git response over SSH"); }
        dst = dst + got;
        n = n - got;
    }
    return 0;
}

// A service or hook can fill the SSH stderr window before it reads the
// request. Keep returning credit for that stream while waiting to send.
// The Git request must be complete before its response can be accepted.
fn gr_ssh_write(w, p, len) {
    let s = load64(w);
    if load64(w + 40) != load64(w + 48) { return g_set_err("premature SSH Git response"); }
    let scratch = gr_ssh_data(w) + 65536;
    while len > 0 {
        let n = ssh_channel_try_write(s, p, len);
        if n < 0 { return g_set_err("SSH Git channel write failed"); }
        if n {
            p = p + n;
            len = len - n;
        } else {
            if !ssh_channel_pump(s) { return g_set_err("SSH Git channel interrupted"); }
            while ssh_channel_pending(s) > 0 {
                let got = ssh_channel_take(s, scratch, 32768, w + 8);
                if got <= 0 || !load64(w + 8) { return g_set_err("premature SSH Git response"); }
                gr_ssh_diagnostic(w, scratch, got);
            }
        }
    }
    return 0;
}

fn gr_ssh_eof(w) {
    if !ssh_channel_send_eof(load64(w)) { return g_set_err("cannot end SSH Git request"); }
    return 0;
}

// EOF can precede exit-status. Wait for CLOSE, then inspect the status
// retained by the transport. A signal or a missing status yields -1.
fn gr_ssh_finish(w) {
    let s = load64(w);
    let n = gr_ssh_read(w, gr_ssh_data(w), 65536);
    if n < 0 { return -1; }
    if n { return g_set_err("unexpected trailing data from SSH Git service"); }
    if !ssh_channel_finish(s) { return g_set_err("incomplete SSH Git channel close"); }
    let status = ssh_exit_status(s);
    if status < 0 { return g_set_err("SSH Git service did not report an exit status"); }
    if status != 0 { return g_set_err(g_strjoin2("SSH Git service exited with status ", g_i64_to_str(status))); }
    let ok = ssh_route_free(load64(w + 16));
    store64(w, 0);
    store64(w + 16, 0);
    if !ok { return g_set_err("SSH Git route cleanup failed"); }
    return 0;
}

fn gr_ssh_flush(w) {
    if gr_ssh_write(w, "0000", 4) < 0 || gr_ssh_eof(w) < 0 { return -1; }
    return gr_ssh_finish(w);
}
