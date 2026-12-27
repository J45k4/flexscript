import "sync-decisions.flex";

// One active generation per database. A restart preserves the generation.
// Only explicit rotation retires it. No miss in a retired session can write.
// 1 stages a new write, 0 replays a committed receipt, -1 rejects a conflict.
fn mono_sync_action(current, recorded, identical) {
    if !current { return -1; }
    if !recorded { return 1; }
    if !identical { return -1; }
    return 0;
}

fn mono_sync_owner(actor, owner, same_client) {
    return actor > 0 && actor == owner && same_client;
}

// A deletion may expose only the deleted identifier. A cached row must
// pass the application's visibility predicate for both versions.
fn mono_sync_readable(deletion, snapshot, current) {
    return deletion == 1 || (snapshot == 1 && current == 1);
}

fn mono_sync_version(supplied, matches, based, related) {
    if based && (!related || !supplied) { return 0; }
    return !supplied || matches;
}

// A full generation cannot evict an individual receipt. Reserve the entire
// largest slot before mutation. The accounting includes 256 metadata bytes.
fn mono_sync_room(count, used) {
    return count >= 0 && count < 10000 && used >= 0 && used <= 33292288;
}

fn mono_sync_charge(count, used, size) {
    if !mono_sync_room(count, used) || size <= 0 || size > 261888 { return -1; }
    return used + size + 256;
}

// Operation and receipt must commit together. Reject stale or reused
// tickets even if the caller is still in the same write transaction.
fn mono_sync_can_stage(decision, same_epoch, before, current, charged) {
    return decision == 1 && same_epoch && before == current && charged >= 0;
}

fn mono_sync_local(local) { return local >= -2147483647 && local < 0; }

// The four immutable words precede the saved row and decision. The write
// capability is consumed at most once without modifying the fingerprint.
fn mono_sync_bind(ticket, operation, local, resource, fingerprint) {
    store64(ticket + 48, operation);
    store64(ticket + 56, local);
    store64(ticket + 64, resource);
    store64(ticket + 72, fingerprint);
    return ticket;
}

fn mono_sync_claim(ticket, same_epoch, before, current, charged) {
    if !mono_sync_can_stage(load64(ticket + 88), same_epoch, before, current, charged) { return 0; }
    store64(ticket + 88, 0);
    return 1;
}

// A wall clock can repeat or move backwards. For nonnegative versions
// choose the least value at or above the proposal that advances the row.
// At the ceiling, signal a conflict instead of wrapping or reusing a token.
fn mono_sync_advance(previous, proposed, ceiling) {
    if proposed < 0 || proposed > ceiling || previous >= ceiling { return -1; }
    if previous >= proposed { return previous + 1; }
    return proposed;
}
