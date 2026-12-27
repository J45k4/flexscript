// JSON-RPC requests use integer or short string IDs. Missing IDs are
// notifications and never run a handler. Kind -1 means the field is absent.
fn mcp_envelope(version, method, id_kind, id_size, params_kind) {
    if !version || !method || (params_kind != -1 && params_kind != 4) { return -32600; }
    if id_kind == -1 { return 0; }
    if id_kind == 1 || (id_kind == 2 && id_size >= 0 && id_size <= 1024) { return 1; }
    return -32600;
}

fn mcp_missing_bits(available, required) { return required & ~available; }

// Negative masks signal an unrecognized scope or tool. A zero requirement
// is permitted only for an explicitly open registration.
fn mcp_allows(available, required, open) {
    if available < 0 || required < 0 || (!required && !open) { return 0; }
    return !mcp_missing_bits(available, required);
}

fn mcp_select(available, selection) {
    if !mcp_allows(available, selection, 0) { return 0; }
    return selection;
}

fn mcp_range(n, has_min, minimum, has_exclusive, exclusive, has_max, maximum) {
    if has_min && n < minimum { return 0; }
    if has_exclusive && n <= exclusive { return 0; }
    return !has_max || n <= maximum;
}

fn mcp_length(n, minimum, has_max, maximum) {
    return n >= 0 && n >= minimum && (!has_max || n <= maximum);
}

fn mcp_valid_scope_bit(bit) {
    return bit > 0 && !(bit & (bit - 1));
}
