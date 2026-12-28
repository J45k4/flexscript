// Git SSH destinations. Keep local paths with a slash before the first
// colon local. A colon in a bracketed IPv6 address is never a separator.
import "core.flex";
import "../ssh/config.flex";

fn gr_ssh_scheme(url) {
    if g_starts_with(url, "ssh://") { return 6; }
    if g_starts_with(url, "git+ssh://") || g_starts_with(url, "ssh+git://") { return 10; }
    return 0;
}

fn gr_is_ssh_url(url) {
    if gr_ssh_scheme(url) { return 1; }
    let colon = g_strchr(url, 58);
    if !colon || g_starts_with(colon, "://") { return 0; }
    let slash = g_strchr(url, 47);
    return !slash || slash > colon;
}

// Percent escapes apply to URI components only. Reject control characters
// both before and after decoding, including escaped NUL and line breaks.
fn gr_ssh_unescape(p, remaining) {
    if remaining < 2 { return -1; }
    let hi = g_hex_val(load8(p));
    let lo = g_hex_val(load8(p + 1));
    if hi < 0 || lo < 0 { return -1; }
    return 16 * hi + lo;
}

fn gr_ssh_decode(p, n, uri) {
    if n < 1 || n > 98304 { return 0; }
    let out = g_alloc(n + 1);
    let at = 0;
    let i = 0;
    while i < n {
        let b = load8(p + i);
        i = i + 1;
        if uri && b == 37 {
            b = gr_ssh_unescape(p + i, n - i);
            i = i + 2;
        }
        if b < 32 || b == 127 { return 0; }
        store8(out + at, b);
        at = at + 1;
    }
    store8(out + at, 0);
    return out;
}

// [0] host alias, [8] optional user, [16] optional decimal port, [24] path.
fn gr_ssh_authority(p, n, uri, out) {
    if n < 1 || n > 1030 { return 0; }
    let i = 0;
    while i < n && load8(p + i) != 64 { i = i + 1; }
    if i < n {
        let user = gr_ssh_decode(p, i, uri);
        if !user || load8(user) == 45 || !scfg_user(user, g_strlen(user)) { return 0; }
        store64(out + 8, user);
        p = p + i + 1;
        n = n - i - 1;
    }
    if n < 1 { return 0; }
    let ip = g_alloc(16);
    i = 0;
    if load8(p) == 91 {
        while i < n && load8(p + i) != 93 { i = i + 1; }
        if i >= n || !scfg_bracketed(p, i + 1, ip) { return 0; }
        store64(out, g_strndup(p + 1, i - 1));
        i = i + 1;
    } else {
        while i < n && load8(p + i) != 58 { i = i + 1; }
        if !scfg_name(p, i, ip) { return 0; }
        store64(out, g_strndup(p, i));
    }
    if i < n {
        if !uri || load8(p + i) != 58 || scfg_uint(p + i + 1, n - i - 1, 65535) < 1 { return 0; }
        store64(out + 16, g_strndup(p + i + 1, n - i - 1));
    }
    return 1;
}

fn gr_ssh_url(url) {
    if !gr_is_ssh_url(url) { return 0; }
    let uri = gr_ssh_scheme(url);
    let p = url + uri;
    let split = g_strchr(p, 47);
    if !uri {
        let host = p;
        let at = g_strchr(p, 64);
        let first = g_strchr(p, 58);
        if at && at < first { host = at + 1; }
        if load8(host) == 91 {
            let end = g_strchr(host, 93);
            if !end || load8(end + 1) != 58 { return 0; }
            split = end + 1;
        } else { split = first; }
    }
    let out = g_alloc(32);
    g_memset(out, 0, 32);
    if !split || !gr_ssh_authority(p, split - p, uri, out) { return 0; }
    if !uri { split = split + 1; }
    let path = gr_ssh_decode(split, g_strlen(split), uri);
    if !path { return 0; }
    if uri && g_starts_with(path, "/~") { path = path + 1; }
    if load8(path) == 45 || g_strlen(path) > 32768 { return 0; }
    store64(out + 24, path);
    return out;
}

// Match Git's sq_quote_buf including its csh-compatible treatment of '!'.
// The caller is inside a single-quoted word. Close it, emit a backslash
// escape outside quotes, and reopen it for the next byte. Reserve a final
// quote in the SSH exec string and a separate local terminator.
fn gr_ssh_quote_byte(dst, used, b) {
    if used < 0 || used >= 32767 || b < 32 || b > 255 || b == 127 { return -1; }
    if b == 39 || b == 33 {
        if used > 32763 { return -1; }
        store8(dst, 39);
        store8(dst + 1, 92);
        store8(dst + 2, b);
        store8(dst + 3, 39);
        return used + 4;
    }
    store8(dst, b);
    return used + 1;
}

fn gr_ssh_command(path, receive) {
    let n = g_strlen(path);
    if n < 1 || n > 32768 || load8(path) == 45 { return 0; }
    let prefix = "git-upload-pack '";
    if receive { prefix = "git-receive-pack '"; }
    let used = g_strlen(prefix);
    let cap = used + 4 * n + 2;
    if cap > 32769 { cap = 32769; }
    let cmd = g_alloc(cap);
    g_memcpy(cmd, prefix, used);
    let i = 0;
    while i < n {
        used = gr_ssh_quote_byte(cmd + used, used, load8(path + i));
        if used < 0 { return 0; }
        i = i + 1;
    }
    store8(cmd + used, 39);
    store8(cmd + used + 1, 0);
    return cmd;
}
