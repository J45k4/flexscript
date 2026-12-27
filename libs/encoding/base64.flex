import "alphabet.flex";
import "../ui/support.flex";

fn enc_base64url(data, n) {
    let count = enc_base64_length(n);
    if count < 0 || (n && !data) { return 0; }
    let out = m_take(count + 1);
    let value = 0;
    let bits = 0;
    let used = 0;
    let i = 0;
    while i < n {
        value = (value << 8) | load8(data + i);
        bits = bits + 8;
        while bits >= 6 {
            bits = bits - 6;
            store8(out + used, enc_base64_char(value >> bits));
            used = used + 1;
            value = value & ((1 << bits) - 1);
        }
        i = i + 1;
    }
    if bits { store8(out + used, enc_base64_char(value << (6 - bits))); }
    store8(out + count, 0);
    return out;
}

// Only the decoder validates the alphabet and unused trailing bits.
// A successful buffer can contain zero bytes, so use the explicit size.
fn enc_base64url_size(text) { return enc_decoded_length(m_len(text)); }
fn enc_base64url_decode(text) {
    if !text { return 0; }
    let n = m_len(text);
    let size = enc_decoded_length(n);
    if size < 0 { return 0; }
    let raw = m_take(size + 1);
    let value = 0;
    let bits = 0;
    let count = 0;
    let i = 0;
    while i < n {
        let k = enc_base64_value(load8(text + i));
        if k < 0 { return 0; }
        value = (value << 6) | k;
        bits = bits + 6;
        if bits >= 8 {
            bits = bits - 8;
            store8(raw + count, value >> bits);
            count = count + 1;
            value = value & ((1 << bits) - 1);
        }
        i = i + 1;
    }
    if value { return 0; }
    store8(raw + count, 0);
    return raw;
}
