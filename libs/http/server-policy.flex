// Decisions shared by the nonblocking server, the tests and the verifier.
// Bit 0 records Host and bit 1 records Content-Length. Require a single
// framing method. This server accepts fixed lengths only.
fn http_framing(seen, host, length, transfer) {
    if seen < 0 || seen > 3 || transfer || (host && length) { return -1; }
    if host {
        if seen & 1 { return -1; }
        return seen | 1;
    }
    if length {
        if seen & 2 { return -1; }
        return seen | 2;
    }
    return seen;
}

// Zero means more data, 200 means a complete message, other values are errors.
fn http_body_status(header, body, received, limit) {
    if header < 4 || header > 8192 || received < header || body < 0 { return 400; }
    if limit < 0 || limit > 1073741824 || body > limit { return 413; }
    if received == header + body { return 200; }
    if received < header + body { return 0; }
    return 400;
}

// Only buffers larger than the fixed 16 KiB receive slot use this budget.
fn http_can_reserve(used, size, budget) {
    if used < 0 || used > budget || size <= 16384 { return 0; }
    return size <= budget - used;
}

fn http_sends_body(head, code) {
    return !head && code >= 200 && code != 204 && code != 304;
}

fn http_valid_target_byte(c) { return c >= 33 && c <= 126 && c != 35; }
fn http_valid_header_byte(c) { return c == 9 || (c >= 32 && c <= 255 && c != 127); }
fn http_ascii_lower(c) { if c >= 65 && c <= 90 { return c + 32; } return c; }

fn http_token_byte(c) {
    if (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) { return 1; }
    return c == 33 || (c >= 35 && c <= 39) || c == 42 || c == 43 || c == 45 || c == 46 ||
        c == 94 || c == 95 || c == 96 || c == 124 || c == 126;
}
