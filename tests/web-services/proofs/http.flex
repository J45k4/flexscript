import "http/server-policy.flex";

reads nothing;
modifies nothing;
ensures (result == 413) == old(header >= 4 && header <= 8192 && received >= header && body >= 0 &&
    (limit < 0 || limit > 1073741824 || body > limit));
ensures (result == 200) == old(header >= 4 && header <= 8192 && body >= 0 && body <= limit &&
    limit >= 0 && limit <= 1073741824 && received >= header && received == header + body);
ensures (result == 0) == old(header >= 4 && header <= 8192 && body >= 0 && body <= limit &&
    limit >= 0 && limit <= 1073741824 && received >= header && received != header + body && received < header + body);
ensures result == 400 || result == 413 || result == 0 || result == 200;
ensures (result != 0 && result != 200) || old(header + body <= 1073750016 && header + body >= 4);
fn check_body_status(header, body, received, limit) {
    return http_body_status(header, body, received, limit);
}

reads nothing;
modifies nothing;
ensures result == old(used >= 0 && used <= budget && size > 16384 && size <= budget - used);
ensures !result || old(budget > 16384);
fn check_reserve(used, size, budget) {
    return http_can_reserve(used, size, budget);
}

reads nothing;
modifies nothing;
ensures result == old(!head && code > 199 && code != 204 && code != 304);
fn check_response_body(head, code) {
    return http_sends_body(head, code);
}

reads nothing;
modifies nothing;
ensures result == old(c > 32 && c < 127 && c != 35);
fn check_target_byte(c) {
    return http_valid_target_byte(c);
}

reads nothing;
modifies nothing;
ensures result == old(c == 9 || (c >= 32 && c < 127) || (c >= 128 && c < 256));
fn check_header_byte(c) {
    return http_valid_header_byte(c);
}

reads nothing;
modifies nothing;
ensures old(c < 65 || c > 90) || result == old(c + 32);
ensures old(c >= 65 && c <= 90) || result == old(c);
ensures result < 65 || result > 90;
fn check_lowercase(c) {
    return http_ascii_lower(c);
}

// A header name consists of printable ASCII excluding separators.
reads nothing;
modifies nothing;
ensures result == old(c > 32 && c < 127 && c != 34 && c != 40 && c != 41 && c != 44 && c != 47 &&
    !(c >= 58 && c <= 64) && c != 91 && c != 92 && c != 93 && c != 123 && c != 125);
fn check_token_byte(c) {
    return http_token_byte(c);
}

reads nothing;
modifies nothing;
ensures (result < 0) == old(seen < 0 || seen >= 4 || transfer || (host && length) ||
    (host && (seen & 1)) || (length && (seen & 2)));
ensures result == -1 || (result >= 0 && result <= 3);
ensures result < 0 || ((result & 1) != 0) == old(host || (seen & 1));
ensures result < 0 || ((result & 2) != 0) == old(length || (seen & 2));
fn check_framing(seen, host, length, transfer) {
    return http_framing(seen, host, length, transfer);
}

// An unrelated field between the two occurrences cannot erase the
// remembered field. Invalid framing remains invalid under further input.
requires host || length;
reads nothing;
modifies nothing;
ensures result == -1;
fn check_repeated_field(host, length, other_host, other_length, transfer) {
    let first = http_framing(0, host, length, 0);
    let next = http_framing(first, other_host, other_length, transfer);
    return http_framing(next, host, length, 0);
}
