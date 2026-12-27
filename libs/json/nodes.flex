// Public traversal and update helpers for json/tree.flex. j_put preserves
// the key and sibling links when replacing an existing object member.
import "tree.flex";
import "../encoding/utf8.flex";

fn j_first(node) { if !node { return 0; } return load64(node + 16); }
fn j_next(node) { if !node { return 0; } return load64(node + 24); }
fn j_key(node) { if !node { return 0; } return load64(node + 32); }
fn j_boolean(value) { return j_new(5, !!value); }
fn j_nothing() { return j_new(0, 0); }
fn j_put(row, name, value) {
    if j_kind(row) != 4 || !name || !value { return 0; }
    let old = j_get(row, name);
    if !old { return j_add(row, name, value); }
    store64(old, j_kind(value));
    store64(old + 8, j_value(value));
    store64(old + 16, j_first(value));
    store64(old + 40, load64(value + 40));
    return old;
}

fn j_split(text, delimiter) {
    let result = j_array();
    while text && load8(text) {
        let n = 0;
        while load8(text + n) && load8(text + n) != delimiter { n = n + 1; }
        j_add(result, 0, j_text(m_slice(text, n)));
        text = text + n;
        if load8(text) { text = text + 1; }
    }
    return result;
}

fn j_count(node) {
    let count = 0;
    let child = j_first(node);
    while child { count = count + 1; child = j_next(child); }
    return count;
}

// A fresh sibling with shared read-only children. Source storage must
// outlive the reference. Appending to either child list is unsupported.
fn j_reference(value) {
    if !value { return 0; }
    let copy = j_new(j_kind(value), j_value(value));
    store64(copy + 16, j_first(value));
    store64(copy + 40, load64(value + 40));
    return copy;
}

fn j_includes(list, value) {
    let entry = j_first(list);
    while entry {
        if j_kind(entry) == 2 && m_eq(j_value(entry), value) { return 1; }
        entry = j_next(entry);
    }
    return 0;
}

// JSON from a bounded byte span. Reject embedded NULs before passing a
// string to the parser, including a valid JSON prefix followed by garbage.
fn j_parse_bytes(bytes, size) {
    if !bytes || size <= 0 || size > 8388608 { return 0; }
    let text = m_slice(bytes, size);
    if m_len(text) != size || !enc_utf8(text) { return 0; }
    return j_parse(text);
}
