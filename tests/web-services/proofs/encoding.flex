import "encoding/alphabet.flex";

reads nothing;
modifies nothing;
ensures result == old((c >= 65 && c <= 90) || (c >= 97 && c <= 122) || (c >= 48 && c <= 57) ||
    c == 45 || c == 95 || c == 46 || c == 126);
fn check_unreserved(c) {
    return enc_unreserved(c);
}

reads nothing;
modifies nothing;
ensures result >= -1 && result < 64;
ensures (result >= 0) == old((c >= 65 && c <= 90) || (c >= 97 && c <= 122) ||
    (c >= 48 && c <= 57) || c == 45 || c == 95);
fn check_base64_value(c) {
    let v = enc_base64_value(c);
    return v;
}

reads nothing;
modifies nothing;
ensures (result == -1) == old(i < 0 || i > 63);
ensures result == -1 || (result >= 45 && result <= 122);
fn check_base64_char(i) {
    let c = enc_base64_char(i);
    return c;
}

reads nothing;
modifies nothing;
ensures result >= -1 && result <= 15;
ensures (result >= 0) == old((c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102));
fn check_hex_value(c) {
    let value = enc_hex_value(c);
    if value >= 0 {
        let canonical = enc_hex_char(value);
        if c >= 97 { assert canonical == c - 32; }
        else { assert canonical == c; }
    }
    return value;
}

reads nothing;
modifies nothing;
ensures (result == -1) == old(i < 0 || i >= 16);
fn check_hex_char(i) {
    let c = enc_hex_char(i);
    return c;
}

reads nothing;
modifies nothing;
ensures (result >= 0) == old(n >= 0 && n <= 6291456);
ensures result == -1 || (result >= 0 && result <= 8388608);
fn check_base64_length(n) {
    let size = enc_base64_length(n);
    return size;
}

reads nothing;
modifies nothing;
ensures (result >= 0) == old(n >= 0 && n <= 8388608 && n % 4 != 1);
ensures result == -1 || (result >= 0 && result <= 6291456);
fn check_decoded_length(n) {
    return enc_decoded_length(n);
}

// These word projections enumerate the entire byte, sextet and nibble
// domains symbolically. The roots above handle out-of-domain rejections.
reads nothing;
modifies nothing;
ensures result == 1;
fn check_alphabet_inverse(word) {
    let c = word & 255;
    let v = enc_base64_value(c);
    if v >= 0 {
        let back = enc_base64_char(v);
        assert back == c;
    }
    let sextet = word & 63;
    let encoded = enc_base64_char(sextet);
    let restored = enc_base64_value(encoded);
    assert restored == sextet;
    let nibble = word & 15;
    let hex = enc_hex_char(nibble);
    let decoded = enc_hex_value(hex);
    assert decoded == nibble;
    return 1;
}
