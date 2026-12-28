// Git upload-pack and receive-pack streams. The Git pack implementation
// owns compression, checksums, thin-pack resolution and index generation.
import "ssh-protocol.flex";

fn gr_ssh_shallow(w, add, remove) {
    let p = gr_ssh_data(w);
    let n = gr_ssh_line(w);
    let count = 0;
    while n > 0 {
        count = count + 1;
        if count > 1048576 { return g_set_err("too many SSH Git shallow boundaries"); }
        let out = 0;
        if n == 48 && g_memcmp(p, "shallow ", 8) == 0 { out = add; }
        if n == 50 && g_memcmp(p, "unshallow ", 10) == 0 { out = remove; }
        if !out || !g_is_hex40(p + n - 40) { return g_set_err("invalid SSH Git shallow reply"); }
        if !g_vec_push(out, g_strndup(p + n - 40, 40)) { return g_set_err("cannot store shallow boundary"); }
        n = gr_ssh_line(w);
    }
    return n;
}

fn gr_ssh_ack(w, haves) {
    let p = gr_ssh_data(w);
    let oid = g_alloc(24);
    let count = 0;
    while count <= g_vec_len(haves) {
        let n = gr_ssh_line(w);
        if n < 0 { return -1; }
        if !count && n == 3 && g_memcmp(p, "NAK", 3) == 0 { return 0; }
        // Detailed mode may send "ready" for an unshared local tip once
        // earlier haves already supply enough common history. Both forms
        // are intermediate. The bare ACK after "done" ends negotiation.
        let more = g_vec_len(haves) > 1 && ((n == 51 && g_memcmp(p + 44, " common", 7) == 0)
            || (n == 50 && g_memcmp(p + 44, " ready", 6) == 0));
        if (!more && n != 44) || g_memcmp(p, "ACK ", 4) != 0 || !g_hex_to_oid(p + 4, oid) {
            return g_set_err("invalid SSH Git negotiation reply");
        }
        let i = 0;
        while i < g_vec_len(haves) && !g_oid_eq(g_vec_get(haves, i), oid) { i = i + 1; }
        if i == g_vec_len(haves) { return g_set_err("SSH Git acknowledged an unknown object"); }
        if !more { return 0; }
        count = count + 1;
    }
    return g_set_err("too many SSH Git acknowledgements");
}

fn gr_ssh_pack_body(w, ps) {
    let p = gr_ssh_data(w);
    let caps = load64(w + 32);
    let sideband = git_caps_has(caps, "side-band-64k") || git_caps_has(caps, "side-band");
    let received = 0;
    while 1 {
        let n = 0;
        if sideband { n = gr_ssh_packet(w); }
        else { n = gr_ssh_read(w, p, 65536); }
        if n < 0 { return -1; }
        if !n {
            if !received { return g_set_err("missing SSH Git packfile"); }
            return gr_ssh_finish(w);
        }
        let band = 1;
        let data = p;
        if sideband {
            band = load8(p);
            data = p + 1;
            n = n - 1;
        }
        if band == 1 {
            if n { received = 1; }
            if git_pack_stream_feed(ps, data, n) < 0 { return -1; }
        } else if band == 2 || band == 3 {
            gr_ssh_diagnostic(w, data, n);
            if band == 3 { return g_set_err("remote SSH Git pack generation failed"); }
        } else { return g_set_err(g_strjoin2("invalid SSH Git sideband ", g_i64_to_str(band))); }
    }
    return -1;
}

fn gr_ssh_upload(w, repo, req, split, haves, wants, tmp_pack, add, remove, pack_oid) {
    let data = g_buf_data(req);
    if gr_ssh_write(w, data, split) < 0 { return -1; }
    if add && gr_ssh_shallow(w, add, remove) < 0 { return -1; }
    if gr_ssh_write(w, data + split, g_buf_len(req) - split) < 0 || gr_ssh_eof(w) < 0
        || gr_ssh_ack(w, haves) < 0 { return -1; }
    // O_WRONLY | O_CREAT | O_EXCL. Never follow or remove a pre-existing
    // entry if the temporary name is already in use.
    let fd = syscall(2, tmp_pack, 193, 420, 0, 0, 0);
    let ps = gp_stream_from_fd(repo, tmp_pack, fd);
    if !ps { return -1; }
    // Neither a valid pack followed by a failed service nor an early
    // channel close can install the temporary file.
    if gr_ssh_pack_body(w, ps) < 0 { git_pack_stream_abort(ps); return -1; }
    if git_pack_stream_finish(ps, pack_oid) < 0 { return -1; }
    let i = 0;
    while i < g_vec_len(wants) {
        let oid = g_vec_get(wants, i);
        if !git_pack_exists(repo, oid) && !g_exists(gp_loose_path(git_repo_odb_dir(repo), oid)) {
            return g_set_err("SSH Git pack omitted a requested object");
        }
        i = i + 1;
    }
    return 0;
}

// Missing promisor objects use the same transport with no filter and no
// haves. Advertising a commit as a have could exclude its missing blobs.
fn gr_ssh_fetch_missing(repo, url, missing, tmp_pack, pack_oid) {
    let refs = g_vec_new(32);
    let w = gr_ssh_discover(url, 0, refs, 0);
    g_vec_free(refs);
    if !w { return -1; }
    let empty = g_vec_new(4);
    let req = g_buf_new(4096);
    let split = git_pkt_fetch_v0(req, load64(w + 32), missing, empty, empty, 0, 0, 0, 0, 0);
    let rc = gr_ssh_upload(w, repo, req, split, empty, missing, tmp_pack, 0, 0, pack_oid);
    g_buf_free(req);
    g_vec_free(empty);
    gr_ssh_free(w);
    return rc;
}

// Only the native pack writer runs in the child. No executable is
// launched and the parent retains exclusive ownership of the SSH socket.
fn gr_ssh_send_pack(w, repo, objs) {
    let pipe = g_alloc(8);
    if syscall(293, pipe, 0, 0, 0, 0, 0) < 0 { return g_set_err("cannot create SSH push pipe"); }
    let rd = g_le32(pipe);
    let wr = g_le32(pipe + 4);
    let pid = syscall(57, 0, 0, 0, 0, 0, 0);
    if !pid {
        syscall(3, rd, 0, 0, 0, 0, 0);
        syscall(3, ssh_fd(load64(w)), 0, 0, 0, 0, 0);
        let failed = git_pack_build_to_fd(repo, objs, wr, 0) < 0;
        syscall(3, wr, 0, 0, 0, 0, 0);
        syscall(60, failed, 0, 0, 0, 0, 0);
    }
    syscall(3, wr, 0, 0, 0, 0, 0);
    if pid < 0 {
        syscall(3, rd, 0, 0, 0, 0, 0);
        return g_set_err("cannot start SSH push pack builder");
    }
    let buf = gr_ssh_data(w);
    let rc = 0;
    let done = 0;
    while !done && !rc {
        let n = syscall(0, rd, buf, 65536, 0, 0, 0);
        if n > 0 { rc = gr_ssh_write(w, buf, n); }
        else if !n { done = 1; }
        else if n != -4 { rc = g_set_err("SSH push pack pipe read failed"); }
    }
    syscall(3, rd, 0, 0, 0, 0, 0);
    let status = g_alloc(8);
    let child = syscall(61, pid, status, 0, 0, 0, 0);
    while child == -4 { child = syscall(61, pid, status, 0, 0, 0, 0); }
    if rc < 0 { return rc; }
    if child != pid || g_le32(status) { return g_set_err("SSH push pack builder failed"); }
    return 0;
}

fn gr_ssh_receive(w, repo, req, objs, dst) {
    if gr_ssh_write(w, g_buf_data(req), g_buf_len(req)) < 0 { return -1; }
    if objs && gr_ssh_send_pack(w, repo, objs) < 0 { return -1; }
    if gr_ssh_eof(w) < 0 { return -1; }
    return gr_ssh_status(w, dst);
}
