import "mcp/policy.flex";

reads nothing;
modifies nothing;
ensures (result == 0) == old(version && method && id_kind == -1 && (params_kind == -1 || params_kind == 4));
ensures (result == 1) == old(version && method && (params_kind == -1 || params_kind == 4) &&
    (id_kind == 1 || (id_kind == 2 && id_size >= 0 && id_size <= 1024)));
ensures result == 0 || result == 1 || result == -32600;
fn check_envelope(version, method, id_kind, id_size, params_kind) {
    return mcp_envelope(version, method, id_kind, id_size, params_kind);
}

reads nothing;
modifies nothing;
ensures (result & old(available)) == 0;
ensures (result | (old(available) & old(required))) == old(required);
ensures !result == old((available & required) == required);
fn check_missing_bits(available, required) {
    return mcp_missing_bits(available, required);
}

reads nothing;
modifies nothing;
ensures result == old(available >= 0 && required >= 0 && (open || required) && (available & required) == required);
fn check_allows(available, required, open) {
    return mcp_allows(available, required, open);
}

reads nothing;
modifies nothing;
ensures result == 0 || result == old(selection);
ensures (result & ~old(available)) == 0;
ensures (result != 0) == old(available >= 0 && selection > 0 && (available & selection) == selection);
fn check_selection(available, selection) {
    return mcp_select(available, selection);
}

reads nothing;
modifies nothing;
ensures result == old((!has_min || n >= minimum) && (!has_exclusive || n > exclusive) && (!has_max || n <= maximum));
fn check_range(n, has_min, minimum, has_exclusive, exclusive, has_max, maximum) {
    return mcp_range(n, has_min, minimum, has_exclusive, exclusive, has_max, maximum);
}

reads nothing;
modifies nothing;
ensures result == old(n >= 0 && n >= minimum && (!has_max || n <= maximum));
fn check_length(n, minimum, has_max, maximum) {
    return mcp_length(n, minimum, has_max, maximum);
}

reads nothing;
modifies nothing;
ensures result == old(bit > 0 && (bit & -bit) == bit);
fn check_scope_bit(bit) {
    return mcp_valid_scope_bit(bit);
}

reads nothing;
modifies nothing;
ensures result == 1;
fn check_scope_narrowing(available, keep, required) {
    let narrow = mcp_select(available, keep);
    let before = mcp_allows(available, required, 0);
    let after = mcp_allows(narrow, required, 0);
    assert !after || before;
    return 1;
}
