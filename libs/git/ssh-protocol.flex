// Git protocol v0 over a stateful SSH exec channel. SSH servers may
// optionally prefix the same exchange with the v1 version announcement.
import "ssh-wire.flex";
import "pktline.flex";

fn gr_ssh_packet(w) {
    let p = gr_ssh_data(w);
    if gr_ssh_exact(w, p, 4) < 0 { return -1; }
    let n = gr_ssh_payload(p);
    if n < 0 { return g_set_err("invalid SSH Git packet length"); }
    if gr_ssh_exact(w, p, n) < 0 { return -1; }
    store8(p + n, 0);
    if n >= 4 && g_memcmp(p, "ERR ", 4) == 0 {
        gr_ssh_diagnostic(w, p + 4, n - 4);
        return g_set_err("remote Git service reported an error");
    }
    return n;
}

fn gr_ssh_line(w) {
    let n = gr_ssh_packet(w);
    let p = gr_ssh_data(w);
    if n > 0 && load8(p + n - 1) == 10 {
        n = n - 1;
        store8(p + n, 0);
        if !n { return g_set_err("empty SSH Git control line"); }
    }
    return n;
}

fn gr_ssh_ref_line(w, n, first, refs, sym_p) {
    let p = gr_ssh_data(w);
    // A shallow source advertises its own grafts after the regular refs.
    // Keep these out of ls-remote and out of the list of wanted objects.
    if !first && n == 48 && g_memcmp(p, "shallow ", 8) == 0 {
        let boundary = g_alloc(24);
        if !g_hex_to_oid(p + 8, boundary) || g_oid_is_zero(boundary) {
            return g_set_err("invalid SSH Git shallow boundary");
        }
        if !load64(w + 64) { store64(w + 64, g_vec_new(8)); }
        if !g_vec_push(load64(w + 64), boundary) { return g_set_err("cannot store SSH Git shallow boundary"); }
        return 0;
    }
    if load64(w + 64) { return g_set_err("unexpected ref after SSH Git shallow boundary"); }
    if n < 42 || load8(p + 40) != 32 { return g_set_err("invalid SSH Git ref advertisement"); }
    let oid = g_alloc(24);
    if !g_hex_to_oid(p, oid) { return g_set_err("invalid advertised Git object ID"); }
    let name = p + 41;
    let len = g_strlen(name);
    if len + 41 < n {
        let caps = name + len + 1;
        if !first || !scfg_clean(caps, n - 42 - len) { return g_set_err("invalid Git capability list"); }
        caps = g_strdup(caps);
        store64(w + 32, caps);
        if git_caps_has(caps, "object-format") && !git_caps_has(caps, "object-format=sha1") {
            return g_set_err("unsupported Git object format over SSH");
        }
        let sym = git_caps_extract_symref_head(caps);
        if sym && !gr_ssh_refname(sym) { return g_set_err("invalid advertised HEAD symref"); }
        if sym_p { store64(sym_p, sym); }
    }
    if first && g_oid_is_zero(oid) && g_streq(name, "capabilities^{}") { return 0; }
    if g_oid_is_zero(oid) { return g_set_err("zero object ID in Git advertisement"); }
    if g_streq(name, ".have") { return 0; }
    let base = name;
    if g_ends_with(name, "^{}") { base = g_strndup(name, len - 3); }
    if !g_streq(name, "HEAD") && !gr_ssh_refname(base) { return g_set_err("invalid advertised Git ref name"); }
    let r = g_alloc(24);
    store64(r, g_strdup(name));
    store64(r + 8, oid);
    store64(r + 16, 0);
    if !g_vec_push(refs, r) { return g_set_err("too many advertised Git refs"); }
    return 0;
}

// Duplicate names would make fetch selection or the expected old value
// in a push ambiguous. Sort a copy only when the server order requires it.
fn gr_ssh_unique_refs(refs, start) {
    let end = g_vec_len(refs);
    let i = start + 1;
    while i < end && g_strcmp(load64(g_vec_get(refs, i - 1)), load64(g_vec_get(refs, i))) < 0 { i = i + 1; }
    if i >= end { return 1; }
    let n = end - start;
    let copy = g_raw_alloc(n * 16);
    if !copy { return 0; }
    g_memcpy(copy, load64(refs) + start * 8, n * 8);
    gr_sort_refs_range(copy, 0, n, copy + n * 8);
    i = 1;
    let prev = load64(copy);
    while i < n {
        let next = load64(copy + i * 8);
        if g_streq(load64(prev), load64(next)) { g_raw_free(copy, n * 16); return 0; }
        prev = next;
        i = i + 1;
    }
    g_raw_free(copy, n * 16);
    return 1;
}

fn gr_ssh_advertise(w, refs, sym_p) {
    if sym_p { store64(sym_p, 0); }
    let start = g_vec_len(refs);
    let first = 1;
    let total = 0;
    let n = gr_ssh_line(w);
    if n == 9 && g_memcmp(gr_ssh_data(w), "version 1", 9) == 0 { n = gr_ssh_line(w); }
    while n > 0 {
        total = total + n + 4;
        if total > 67108864 { return g_set_err("SSH Git ref advertisement exceeds 64 MiB"); }
        if gr_ssh_ref_line(w, n, first, refs, sym_p) < 0 { return -1; }
        first = 0;
        n = gr_ssh_line(w);
    }
    if !n && !gr_ssh_unique_refs(refs, start) { return g_set_err("ambiguous SSH Git ref advertisement"); }
    return n;
}

fn gr_ssh_discover(url, receive, refs, sym_p) {
    let w = gr_ssh_open(url, receive);
    if !w { return 0; }
    if gr_ssh_advertise(w, refs, sym_p) < 0 { return gr_ssh_free(w); }
    return w;
}

fn gr_ssh_ls_remote(url, refs, sym_p) {
    let start = g_vec_len(refs);
    let w = gr_ssh_discover(url, 0, refs, sym_p);
    let rc = -1;
    if w { rc = gr_ssh_flush(w); }
    gr_ssh_free(w);
    if rc < 0 {
        store64(refs + 8, start);
        if sym_p { store64(sym_p, 0); }
    }
    return rc;
}

// report-status v1, one command and no nested sideband. Require exactly
// "unpack ok", "ok <requested ref>" and a flush, followed by SSH success.
fn gr_ssh_status(w, dst) {
    let p = gr_ssh_data(w);
    let n = gr_ssh_line(w);
    if n < 0 { return -1; }
    if n != 9 || g_memcmp(p, "unpack ok", 9) != 0 { return g_set_err("missing or failed SSH Git unpack status"); }
    n = gr_ssh_line(w);
    if n < 0 { return -1; }
    if n >= 3 && g_memcmp(p, "ng ", 3) == 0 {
        gr_ssh_diagnostic(w, p, n);
        g_eprintln("");
        return g_set_err("remote rejected push");
    }
    if !gr_ssh_ok_ref(p, n, dst, g_strlen(dst)) {
        return g_set_err("missing or mismatched SSH Git push status");
    }
    if gr_ssh_packet(w) != 0 { return g_set_err("missing flush after SSH Git push status"); }
    return gr_ssh_finish(w);
}
