import "auth/one-use.flex";

requires slot > 0;
requires readable_bytes(slot, 8);
requires writable_bytes(slot, 8);
reads bytes(slot, 8);
modifies bytes(slot, 8);
ensures (result == 1) == old(matches && now >= 0 && load64(slot) > now);
ensures (result == 0) == old(!matches || !load64(slot));
ensures result == 0 || result == 1 || result == -1;
ensures old(matches) || load64(slot) == old(load64(slot));
ensures !old(matches) || load64(slot) == 0;
fn check_challenge(slot, matches, now) {
    return auth_consume_challenge(slot, matches, now);
}

// Once matched, a second attempt cannot succeed even if its clock is
// earlier or its caller supplies a different comparison result.
requires slot > 0;
requires readable_bytes(slot, 8);
requires writable_bytes(slot, 8);
reads bytes(slot, 8);
modifies bytes(slot, 8);
ensures result == 0;
ensures load64(slot) == 0;
fn check_challenge_reuse(slot, now, later, matches) {
    auth_consume_challenge(slot, 1, now);
    return auth_consume_challenge(slot, matches, later);
}
