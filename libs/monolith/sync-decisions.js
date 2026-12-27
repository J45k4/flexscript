// Shared integer decisions. The browser copy is this file with "fn"
// replaced by "export function". Keep arguments to flags and safe integers.
// Use explicit numeric results in both runtimes. See scripts/verify-web.sh.

// Modes 1 and 2 enable optimistic display and offline admission respectively.
// A write accepted while online remains recoverable if the connection drops.
export function mono_sync_accept(mode, online) {
    if (mode < 1 || mode > 3) { return 0; }
    if (online || mode >= 2) { return 1; }
    return 0;
}

// A rejected write stays available for review. Its group cannot build on
// data the server refused. Unrelated groups may still make progress.
export function mono_sync_visible(mode, blocked, failed, missing) {
    if (blocked || failed || missing) { return 0; }
    if (mode == 1 || mode == 3) { return 1; }
    return 0;
}

export function mono_sync_ready(blocked, failed, unresolved) {
    if (blocked || failed || unresolved) { return 0; }
    return 1;
}

// Compare all four fields of a saved envelope before release or reply.
export function mono_sync_identity(account, client, actor, operation) {
    if (!account || !client || !actor || !operation) { return 0; }
    return 1;
}

// 0 waits, 1 freezes a first attempt, 2 resends the original envelope.
export function mono_sync_attempt(active, saved, session) {
    if (!active) { return 0; }
    if (saved) { return 2; }
    if (session) { return 1; }
    return 0;
}

// Only the matching attempted write may advance the confirmed snapshot.
// A transport error leaves it outstanding. A rejection marks it for review.
export function mono_sync_ack(active, attempted, matching, status, result) {
    if (!active || !attempted || !matching || status >= 500) { return 0; }
    if (status == 200 && result) { return 1; }
    return -1;
}

export function mono_sync_reference(attempted, sameResource, value, local, actual) {
    if (attempted || !sameResource || local >= 0 || value != local || actual <= 0) { return value; }
    return actual;
}

export function mono_sync_link(attempted, sameResource, sameOperation) {
    if (attempted || !sameResource || !sameOperation) { return 0; }
    return 1;
}

// A write can also update another record. Only move an unsent edit of
// that exact row from the version it observed. Explicit links take priority.
export function mono_sync_rebase(attempted, sameResource, based, target, changed, matches) {
    if (attempted || !sameResource || based || !matches) { return 0; }
    if (target <= 0 || target != changed) { return 0; }
    return 1;
}

// A delayed refresh cannot replace a queued edit or another account.
export function mono_sync_refresh(active, sameAccount, sameRevision, pending) {
    if (!active || !sameAccount || !sameRevision || pending != 0) { return 0; }
    return 1;
}

// A fresh login page (0) may sign out the current device. An activated
// tab (1) can only sign out its own activation. A retired tab (-1) cannot
// clear any account, including a later activation of its original one.
export function mono_sync_release(phase, sameAccount, sameEpoch) {
    if (phase == 0) { return 1; }
    if (phase != 1 || !sameAccount || !sameEpoch) { return 0; }
    return 1;
}
