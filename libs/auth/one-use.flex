import "policy.flex";

// The first word is the expiry. An empty slot or a mismatched binding
// leaves it alone. A match always consumes it, even on an expired request.
// 0 keeps searching, 1 accepts, -1 rejects a matched, expired challenge.
fn auth_consume_challenge(slot, matches, now) {
    if !slot || !matches { return 0; }
    let expires = load64(slot);
    if !expires { return 0; }
    store64(slot, 0);
    if !auth_live(now, expires) { return -1; }
    return 1;
}
