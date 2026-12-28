// Protocol v0 packet lengths, ref names and exact report-status matching.
import "ssh-channel.flex";

// 0 means flush, a positive result is a payload length. Neither delim
// nor response-end nor an empty data packet is valid in these exchanges.
fn gr_ssh_payload(p) {
    let a = g_hex_val(load8(p));
    let b = g_hex_val(load8(p + 1));
    let c = g_hex_val(load8(p + 2));
    let d = g_hex_val(load8(p + 3));
    if a < 0 || b < 0 || c < 0 || d < 0 { return -1; }
    let n = (a << 12) | (b << 8) | (c << 4) | d;
    if !n { return 0; }
    if n < 5 || n > 65520 { return -1; }
    return n - 4;
}

// Apply Git ref component rules before using any network-supplied name
// in a local path, config subsection or update request.
fn gr_ssh_ref_byte(b, prev) {
    if b <= 32 || b >= 256 || b == 127 || b == 126 || b == 94 || b == 58
        || b == 63 || b == 42 || b == 91 || b == 92 { return 0; }
    if prev == 47 && (b == 46 || b == 47) { return 0; }
    if (prev == 46 && b == 46) || (prev == 64 && b == 123) { return 0; }
    return 1;
}

fn gr_ssh_refname(name) {
    if !g_starts_with(name, "refs/") { return 0; }
    let n = g_strlen(name);
    if n < 6 || n > 4095 || load8(name + n - 1) == 46 { return 0; }
    let i = 5;
    let start = i;
    while i <= n {
        let b = load8(name + i);
        if i < n && !gr_ssh_ref_byte(b, load8(name + i - 1)) { return 0; }
        if !b || b == 47 {
            if i == start || (i - start >= 5 && g_memcmp(name + i - 5, ".lock", 5) == 0) { return 0; }
            start = i + 1;
        }
        i = i + 1;
    }
    return 1;
}

fn gr_ssh_ok_ref(p, n, dst, size) {
    return size >= 6 && size <= 4095 && n == size + 3
        && load8(p) == 111 && load8(p + 1) == 107 && load8(p + 2) == 32
        && crypto_equal(p + 3, dst, size);
}
