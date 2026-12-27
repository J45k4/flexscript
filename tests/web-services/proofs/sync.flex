import "monolith/sync-policy.flex";

// Offline admission and optimistic display are independent options.
reads nothing;
modifies nothing;
ensures result == old(mode == 2 || mode == 3 || (mode == 1 && online));
fn check_sync_accept(mode, online) {
    return mono_sync_accept(mode, online);
}

reads nothing;
modifies nothing;
ensures result == old((mode == 1 || mode == 3) && !blocked && !failed && !missing);
fn check_sync_visible(mode, blocked, failed, missing) {
    return mono_sync_visible(mode, blocked, failed, missing);
}

reads nothing;
modifies nothing;
ensures result == old(!blocked && !failed && !unresolved);
fn check_sync_ready(blocked, failed, unresolved) {
    return mono_sync_ready(blocked, failed, unresolved);
}

reads nothing;
modifies nothing;
ensures result == old(phase == 0 || (phase == 1 && account && epoch));
fn check_sync_release(phase, account, epoch) {
    return mono_sync_release(phase, account, epoch);
}

reads nothing;
modifies nothing;
ensures result == old(account && client && actor && operation);
fn check_sync_identity(account, client, actor, operation) {
    return mono_sync_identity(account, client, actor, operation);
}

// Changing just one binding invalidates both delivery of the saved
// request and acknowledgement of an otherwise valid success response.
reads nothing;
modifies nothing;
ensures (result == 2) == old(account && client && actor && operation);
ensures result == 0 || result == 2;
fn check_sync_resend(account, client, actor, operation, session) {
    let owned = mono_sync_identity(account, client, actor, operation);
    let send = mono_sync_attempt(owned, 1, session);
    let ack = mono_sync_ack(owned, 1, 1, 200, 1);
    assert (send == 2) == (ack == 1);
    return send;
}

reads nothing;
modifies nothing;
ensures (result == 2) == old(active && saved);
ensures (result == 1) == old(active && !saved && session);
ensures (result == 0) == old(!active || (!saved && !session));
fn check_sync_attempt(active, saved, session) {
    return mono_sync_attempt(active, saved, session);
}

// No unknown reply, missing request or stale activation can advance the
// confirmed snapshot. An error never acknowledges or discards an entry.
reads nothing;
modifies nothing;
ensures (result == 1) == old(active && attempted && matching && status == 200 && row);
ensures (result == 0) == old(!active || !attempted || !matching || status >= 500);
ensures result == 0 || result == 1 || result == -1;
fn check_sync_ack(active, attempted, matching, status, row) {
    return mono_sync_ack(active, attempted, matching, status, row);
}

reads nothing;
modifies nothing;
ensures result == old(value) || result == old(actual);
ensures (result != old(value)) == old(!attempted && same && local < 0 && value == local && actual > 0);
fn check_sync_reference(attempted, same, value, local, actual) {
    return mono_sync_reference(attempted, same, value, local, actual);
}

reads nothing;
modifies nothing;
ensures result == old(!attempted && same && matches);
fn check_sync_link(attempted, same, matches) {
    return mono_sync_link(attempted, same, matches);
}

// A secondary revision can only advance an unsent, directly versioned
// edit of the same record. A different dependency supplies its own version.
reads nothing;
modifies nothing;
ensures result == old(!attempted && same && !based && target > 0 && target == changed && matches);
fn check_sync_rebase(attempted, same, based, target, changed, matches) {
    return mono_sync_rebase(attempted, same, based, target, changed, matches);
}

reads nothing;
modifies nothing;
ensures result == old(active && account && revision && pending == 0);
fn check_sync_refresh(active, account, revision, pending) {
    return mono_sync_refresh(active, account, revision, pending);
}

// Once attempted, neither an ID mapping nor a version acknowledgement
// may rewrite the pending payload, even when reconnecting with no session.
reads nothing;
modifies nothing;
ensures result == old(value);
fn check_frozen_attempt(same, value, local, actual, matching, session) {
    let repeat = mono_sync_attempt(1, 1, session);
    assert repeat == 2;
    let sent = repeat == 2;
    let link = mono_sync_link(sent, same, matching);
    assert !link;
    let rebase = mono_sync_rebase(sent, same, 0, value, actual, matching);
    assert !rebase;
    return mono_sync_reference(sent, same, value, local, actual);
}

// A denial suppresses the failed projection and its dependents, while an
// independent group remains available for both display and delivery.
reads nothing;
modifies nothing;
ensures result == 1;
fn check_rejection(status, row) {
    let decision = mono_sync_ack(1, 1, 1, status, row);
    if decision < 0 {
        let rejected = mono_sync_visible(3, 0, 1, 0);
        let dependent = mono_sync_visible(3, 1, 0, 0);
        let unrelated_group = mono_sync_visible(3, 0, 0, 1);
        let paused = mono_sync_ready(1, 0, 0);
        let independent = mono_sync_visible(3, 0, 0, 0);
        let ready = mono_sync_ready(0, 0, 0);
        assert !rejected && !dependent && !unrelated_group && !paused && independent && ready;
    }
    return 1;
}

reads nothing;
modifies nothing;
ensures (result == 1) == old(current && !recorded);
ensures (result == 0) == old(current && recorded && identical);
ensures (result == -1) == old(!current || (recorded && !identical));
fn check_sync_action(current, recorded, identical) {
    return mono_sync_action(current, recorded, identical);
}

reads nothing;
modifies nothing;
ensures result == old(owner > 0 && actor == owner && same);
fn check_sync_owner(actor, owner, same) {
    return mono_sync_owner(actor, owner, same);
}

reads nothing;
modifies nothing;
ensures result == old(deleted == 1 || (snapshot == 1 && current == 1));
fn check_sync_readable(deleted, snapshot, current) {
    return mono_sync_readable(deleted, snapshot, current);
}

reads nothing;
modifies nothing;
ensures result == old((!based && !supplied) || (supplied && matches && (!based || related)));
fn check_sync_version(supplied, matches, based, related) {
    return mono_sync_version(supplied, matches, based, related);
}

reads nothing;
modifies nothing;
ensures result == old(count >= 0 && count < 10000 && used >= 0 && used <= 33292288);
ensures !result || (old(count + 1) <= 10000 && old(used + 262144) <= 33554432);
fn check_sync_room(count, used) {
    return mono_sync_room(count, used);
}

reads nothing;
modifies nothing;
ensures (result != -1) == old(count >= 0 && count < 10000 && used >= 0 && used <= 33292288 && size >= 1 && size <= 261888);
ensures result == -1 || (result == old(used + 256 + size) && result > old(used) && result <= 33554432);
fn check_sync_charge(count, used, size) {
    return mono_sync_charge(count, used, size);
}

reads nothing;
modifies nothing;
ensures result == old(decision == 1 && same && before == current && charged >= 0);
fn check_sync_can_stage(decision, same, before, current, charged) {
    return mono_sync_can_stage(decision, same, before, current, charged);
}

reads nothing;
modifies nothing;
ensures result == old(local > -2147483648 && local <= -1);
fn check_sync_local(local) {
    return mono_sync_local(local);
}

// Field-level frame checks on the actual ticket writes. Both operations
// are verified over arbitrary surrounding words and request identities.
requires ticket > 0;
requires readable_bytes(ticket, 96);
requires writable_bytes(ticket, 96);
reads bytes(ticket, 96);
modifies bytes(ticket + 48, 32);
ensures result == old(ticket);
ensures load64(ticket + 48) == old(operation);
ensures load64(ticket + 56) == old(local);
ensures load64(ticket + 64) == old(resource);
ensures load64(ticket + 72) == old(fingerprint);
fn check_sync_bind(ticket, operation, local, resource, fingerprint) {
    return mono_sync_bind(ticket, operation, local, resource, fingerprint);
}

requires ticket > 0;
requires readable_bytes(ticket, 96);
requires writable_bytes(ticket, 96);
reads bytes(ticket, 96);
modifies bytes(ticket + 88, 8);
ensures result == old(load64(ticket + 88) == 1 && same && before == current && charged >= 0);
ensures !result || load64(ticket + 88) == 0;
ensures result || load64(ticket + 88) == old(load64(ticket + 88));
ensures load64(ticket + 72) == old(load64(ticket + 72));
fn check_sync_claim(ticket, same, before, current, charged) {
    let first = mono_sync_claim(ticket, same, before, current, charged);
    if first {
        let second = mono_sync_claim(ticket, 1, current, current, 0);
        assert !second;
    }
    return first;
}

// Given one atomic commit, a later delivery of that ID can never execute
// it again, including after a restart that reloads the durable receipt.
reads nothing;
modifies nothing;
ensures result == 1;
fn check_sync_replay(active, actor, owner, client, resource, payload, visible, current) {
    let bound = mono_sync_owner(actor, owner, client) && resource;
    let action = mono_sync_action(active, 1, bound && payload);
    assert action != 1;
    if !action {
        assert actor == owner && actor > 0 && client && resource && payload;
        let show = mono_sync_readable(0, visible, current);
        assert !show || (visible == 1 && current == 1);
    }
    return 1;
}

reads nothing;
modifies nothing;
ensures (result == -1) == old(proposed < 0 || proposed > ceiling || previous >= ceiling);
ensures result == -1 || result > old(previous);
ensures result == -1 || result >= old(proposed);
ensures result == -1 || old(previous >= proposed) || result == old(proposed);
ensures result == -1 || old(previous < proposed) || result == old(previous + 1);
fn check_sync_advance(previous, proposed, ceiling) {
    return mono_sync_advance(previous, proposed, ceiling);
}

// Direct check at the final supported ISO millisecond. For arbitrary
// ceilings check_sync_advance proves the exact selector and guards. The
// integer model checks its upper bound over the full signed word domain.
requires previous >= 0 && previous < 253402300799999;
requires proposed >= 0 && proposed <= 253402300799999;
reads nothing;
modifies nothing;
ensures result > old(previous);
ensures result >= old(proposed);
ensures result <= 253402300799999;
fn check_sync_successor(previous, proposed) {
    return mono_sync_advance(previous, proposed, 253402300799999);
}

// Once a writer wins a version race, a second edit using the original
// token must be stale, including with a repeated or regressing clock.
requires previous >= 0 && previous < 253402300799999;
requires proposed >= 0 && proposed <= 253402300799999;
reads nothing;
modifies nothing;
ensures result == 0;
fn check_sync_stale(previous, proposed) {
    let written = mono_sync_advance(previous, proposed, 253402300799999);
    assert written > previous;
    return mono_sync_version(1, written == previous, 1, 1);
}
