import "../json/nodes.flex";
import "policy.flex";

// Assign bits in declaration order. Preserve the sign bit for invalid masks.
fn mcp_scope_index(words) {
    let index = j_object();
    let item = j_first(j_split(words, 32));
    let bit = 1;
    while item {
        let name = j_value(item);
        if !m_len(name) || j_get(index, name) || bit <= 0 { return 0; }
        let i = 0;
        while load8(name + i) {
            let c = load8(name + i);
            if c < 33 || c > 126 || c == 34 || c == 92 { return 0; }
            i = i + 1;
        }
        j_add(index, name, j_number(bit));
        bit = bit << 1;
        item = j_next(item);
    }
    return index;
}

fn mcp_scope_mask(index, text) {
    if !index { return -1; }
    let bits = 0;
    let item = j_first(j_split(text, 32));
    while item {
        let name = j_value(item);
        if m_len(name) {
            let bit = j_integer(index, name);
            if !mcp_valid_scope_bit(bit) { return -1; }
            bits = bits | bit;
        }
        item = j_next(item);
    }
    return bits;
}

// Preserve the caller's ordering and emit each approved word once.
fn mcp_scope_names(index, text, bits) {
    if !index || bits < 0 { return ""; }
    let out = m_buffer();
    let item = j_first(j_split(text, 32));
    while item && bits {
        let name = j_value(item);
        let bit = j_integer(index, name);
        if bits & bit {
            if load64(out + 8) { m_text(out, " "); }
            m_text(out, name);
            bits = bits & ~bit;
        }
        item = j_next(item);
    }
    return m_data(out);
}
