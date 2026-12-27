// Registry entries hold tool, scheme count, open flag, handler tag,
// then one scope mask per alternative. Entries are immutable after setup.
import "policy.flex";

fn mcp_scheme_count(entry) { if !entry { return 0; } return load64(entry + 8); }
fn mcp_scheme_bits(entry, i) {
    if i < 0 || i >= mcp_scheme_count(entry) { return -1; }
    return load64(entry + 32 + i * 8);
}
fn mcp_required_bits(entry) { return mcp_scheme_bits(entry, 0); }
// Scopes in one scheme are conjunctive. Schemes are alternatives.
// A host with audience-dependent access can select a particular scheme.
fn mcp_authorized_for(entry, available, i) {
    if !entry { return 0; }
    return mcp_allows(available, mcp_scheme_bits(entry, i), load64(entry + 16));
}

// Return the first qualifying index or count if no scheme permits access.
// The observer can select any earlier index when proving the prefix.
//% requires count >= 0 && count <= 64;
//% requires readable_bytes(masks, count * 8);
//% reads mcp_observer, bytes(masks, count * 8);
//% modifies nothing;
//% ensures result >= 0 && result <= old(count);
//% ensures result == old(count) || old(available) >= 0;
//% ensures result == old(count) || mcp_satisfied(available, load64(masks + result * 8), open);
//% ensures mcp_observer < 0 || mcp_observer >= result || !mcp_satisfied(available, load64(masks + mcp_observer * 8), open);
fn mcp_first_allowed(masks, count, available, open) {
    let i = 0;
    //% invariant i >= 0 && i <= count;
    //% invariant mcp_observer < 0 || mcp_observer >= i || !mcp_satisfied(available, load64(masks + mcp_observer * 8), open);
    //% decreases count - i;
    while i < count {
        if mcp_allows(available, load64(masks + i * 8), open) { return i; }
        i = i + 1;
    }
    return count;
}

// A host can record which complete alternative allowed a call. Return
// its zero-based position or -1 if no declared scheme is acceptable.
fn mcp_granted_scheme(entry, available) {
    let count = mcp_scheme_count(entry);
    if count < 1 || count > 64 { return -1; }
    let choice = mcp_first_allowed(entry + 32, count, available, load64(entry + 16));
    if choice == count { return -1; }
    return choice;
}

fn mcp_authorized(entry, available) {
    return mcp_granted_scheme(entry, available) >= 0;
}
