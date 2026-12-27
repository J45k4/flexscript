import "mcp/access.flex";

global mcp_observer = 0;

spec fn mcp_satisfied(granted, needed, open) {
    return granted >= 0 && needed >= 0 && (needed || open) && (granted & needed) == needed;
}

// Name the arbitrary mask at index i for the solver. Its value is
// unrestricted. A failed selection cannot fall back to another scheme,
// even when the tool is open.
requires entry > 0;
requires n > 0 && n <= 64;
requires i >= 0 && i < n;
requires readable_bytes(entry + 8, 8);
requires readable_bytes(entry + 16, 8);
requires readable_bytes(entry + 32 + i * 8, 8);
requires load64(entry + 8) == n;
requires mask == load64(entry + 32 + i * 8);
reads bytes(entry + 8, 8), bytes(entry + 16, 8), bytes(entry + 32 + i * 8, 8);
modifies nothing;
ensures result == old(available >= 0 && mask >= 0 && (mask || load64(entry + 16)) && !(mask & ~available));
fn check_scheme(mask, available, entry, i, n) {
    return mcp_authorized_for(entry, available, i);
}

requires entry > 0;
requires readable_bytes(entry, 32);
requires i < 0 || i >= load64(entry + 8);
reads bytes(entry, 32);
modifies nothing;
ensures result == 0;
fn check_unknown_scheme(entry, available, i) {
    return mcp_authorized_for(entry, available, i);
}

requires entry > 0;
requires n > 0 && n <= 64;
requires readable_bytes(entry, 32 + n * 8);
requires load64(entry + 8) == n;
reads bytes(entry, 32 + n * 8);
modifies nothing;
ensures result == old(load64(entry + 32));
fn check_primary_scheme(entry, n) {
    return mcp_required_bits(entry);
}

// The scan proves the qualifying witness and all preceding failures.
// This wrapper proves the registry passes the bounded array to that scan.
requires entry > 0;
requires n > 0 && n <= 64;
requires readable_bytes(entry + 8, 8);
requires readable_bytes(entry + 16, 8);
requires readable_bytes(entry + 32, n * 8);
requires load64(entry + 8) == n;
reads mcp_observer, bytes(entry + 8, 8), bytes(entry + 16, 8), bytes(entry + 32, n * 8);
modifies nothing;
ensures result == 0 || result == 1;
ensures !result || old(available >= 0);
ensures result || mcp_observer < 0 || mcp_observer >= old(n) ||
    !mcp_satisfied(available, load64(entry + 32 + mcp_observer * 8), load64(entry + 16));
fn check_alternatives(entry, n, available) {
    return mcp_authorized(entry, available);
}

// Unknown tools and invalid scheme counts must fail before reading flags
// or masks. This proof supplies only the count word of a non-null entry.
requires !entry || readable_bytes(entry + 8, 8);
requires !entry || load64(entry + 8) <= 0 || load64(entry + 8) > 64;
reads mcp_observer, bytes(entry + 8, 8);
modifies nothing;
ensures result == 0;
fn check_missing_tool(entry, available) {
    return mcp_authorized(entry, available);
}

// The returned index identifies a real qualifying scheme.
requires entry > 0;
requires n > 0 && n <= 64;
requires readable_bytes(entry + 8, 8);
requires readable_bytes(entry + 16, 8);
requires readable_bytes(entry + 32, n * 8);
requires load64(entry + 8) == n;
reads mcp_observer, bytes(entry + 8, 8), bytes(entry + 16, 8), bytes(entry + 32, n * 8);
modifies nothing;
ensures result >= -1 && result < old(n);
ensures result == -1 || mcp_satisfied(available, load64(entry + 32 + result * 8), load64(entry + 16));
fn check_granted_scheme(entry, n, available) {
    return mcp_granted_scheme(entry, available);
}
