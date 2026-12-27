import "alphabet.flex";
import "utf8.flex";

// Encode a URI component, with spaces as %20 and literal plus as %2B.
fn enc_url_component(text) {
    if !text { return 0; }
    let n = m_len(text);
    let size = n;
    let i = 0;
    while i < n {
        if !enc_unreserved(load8(text + i)) { size = size + 2; }
        if size > 8388608 { return 0; }
        i = i + 1;
    }
    let out = m_take(size + 1);
    i = 0;
    let j = 0;
    while i < n {
        let c = load8(text + i);
        if enc_unreserved(c) { store8(out + j, c); j = j + 1; }
        else {
            store8(out + j, 37);
            store8(out + j + 1, enc_hex_char(c >> 4));
            store8(out + j + 2, enc_hex_char(c & 15));
            j = j + 3;
        }
        i = i + 1;
    }
    store8(out + j, 0);
    return out;
}

// Pass form = 1 for application/x-www-form-urlencoded. Decode exactly n
// bytes, rejecting malformed escapes, NUL and non-text control characters.
fn enc_url_decode(p, n, form) {
    if !p || n < 0 || n > 8388608 { return 0; }
    let out = m_take(n + 1);
    let i = 0;
    let j = 0;
    while i < n {
        let c = load8(p + i);
        if c == 43 && form { c = 32; }
        else if c == 37 {
            if i + 2 >= n { return 0; }
            let a = enc_hex_value(load8(p + i + 1));
            let b = enc_hex_value(load8(p + i + 2));
            if a < 0 || b < 0 { return 0; }
            c = a * 16 + b;
            i = i + 2;
        }
        if (c < 32 && c != 9 && c != 10 && c != 13) || c == 127 { return 0; }
        store8(out + j, c);
        j = j + 1;
        i = i + 1;
    }
    store8(out + j, 0);
    if !enc_utf8(out) { return 0; }
    return out;
}
