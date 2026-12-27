// Pure byte and size operations. Unpadded URL-safe Base64 only.
fn enc_unreserved(c) {
    return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) || c == 45 || c == 46 || c == 95 || c == 126;
}

fn enc_base64_value(c) {
    if c >= 65 && c <= 90 { return c - 65; }
    if c >= 97 && c <= 122 { return c - 71; }
    if c >= 48 && c <= 57 { return c + 4; }
    if c == 45 { return 62; }
    if c == 95 { return 63; }
    return -1;
}

fn enc_base64_char(value) {
    if value < 0 || value >= 64 { return -1; }
    if value < 26 { return value + 65; }
    if value < 52 { return value + 71; }
    if value < 62 { return value - 4; }
    if value == 62 { return 45; }
    return 95;
}

fn enc_hex_value(c) {
    if c >= 48 && c <= 57 { return c - 48; }
    if c >= 65 && c <= 70 { return c - 55; }
    if c >= 97 && c <= 102 { return c - 87; }
    return -1;
}

fn enc_hex_char(value) {
    if value < 0 || value > 15 { return -1; }
    if value < 10 { return value + 48; }
    return value + 55;
}

fn enc_base64_length(n) {
    if n < 0 || n > 6291456 { return -1; }
    return (n * 4 + 2) / 3;
}

fn enc_decoded_length(n) {
    if n < 0 || n > 8388608 || n % 4 == 1 { return -1; }
    return n * 3 / 4;
}
