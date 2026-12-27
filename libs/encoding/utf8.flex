import "../ui/support.flex";

// Validate a NUL-terminated string. Reject overlong encodings, isolated
// continuation bytes, UTF-16 surrogates and points above U+10FFFF.
fn enc_utf8(s) {
    if !s { return 0; }
    let i = 0;
    let size = m_len(s);
    while i < size {
        let c = load8(s + i);
        let n = 1;
        let value = c;
        let min = 0;
        if c >= 128 {
            if c >= 194 && c <= 223 { n = 2; value = c & 31; min = 128; }
            else if c >= 224 && c <= 239 { n = 3; value = c & 15; min = 2048; }
            else if c >= 240 && c <= 244 { n = 4; value = c & 7; min = 65536; }
            else { return 0; }
            if i + n > size { return 0; }
            let k = 1;
            while k < n {
                let next = load8(s + i + k);
                if next < 128 || next > 191 { return 0; }
                value = (value << 6) | (next & 63);
                k = k + 1;
            }
            if value < min || value > 1114111 || (value >= 55296 && value <= 57343) { return 0; }
        }
        i = i + n;
    }
    return 1;
}
