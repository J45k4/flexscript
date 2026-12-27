// Optional Monolith sync. The app supplies its own authentication, allowed
// resources, validation, row projection and transaction. The FlexDB adapter
// is a separate import for applications using the built-in durable ledger.
import "sync-policy.flex";
import "../auth/crypto.flex";
import "../json/nodes.flex";

fn mono_sync_optimistic() { return 1; }
fn mono_sync_offline() { return 2; }

fn mono_sync_registry() { return j_object(); }

fn mono_sync_register(registry, name, mode) {
    if j_kind(registry) != 4 || !m_len(name) || m_len(name) > 64 || j_get(registry, name) { return 0; }
    if !mono_sync_accept(mode, 1) { return 0; }
    return j_add(registry, name, j_number(mode));
}

fn mono_sync_mode(registry, name) {
    if !name { return 0; }
    return j_integer(registry, name);
}

fn mono_sync_uuid() {
    let h = auth_digest(auth_token());
    let out = m_take(37);
    let i = 0;
    let at = 0;
    while i < 36 {
        if i == 8 || i == 13 || i == 18 || i == 23 { store8(out + i, 45); }
        else { store8(out + i, load8(h + at)); at = at + 1; }
        i = i + 1;
    }
    store8(out + 14, 52);
    store8(out + 19, load8("89ab" + (load8(h + 32) & 3)));
    store8(out + 36, 0);
    return out;
}

fn mono_sync_valid_id(id) {
    if m_len(id) != 36 { return 0; }
    let i = 0;
    while i < 36 {
        let c = load8(id + i);
        if i == 8 || i == 13 || i == 18 || i == 23 {
            if c != 45 { return 0; }
        } else if (c < 48 || c > 57) && (c < 97 || c > 102) && (c < 65 || c > 70) { return 0; }
        i = i + 1;
    }
    return 1;
}

// Check the authenticated account before parsing or dispatching operations.
// Older clients can send only user_id. If an account key is supplied it
// must match, even on a replay. Applications may additionally require it.
fn mono_sync_envelope(body, actor, account) {
    if !mono_sync_owner(actor, j_integer(body, "user_id"), 1) { return 401; }
    if j_get(body, "account") && (!m_len(account) || !m_eq(j_string(body, "account"), account)) { return 401; }
    if !mono_sync_valid_id(j_string(body, "client_id")) || !mono_sync_valid_id(j_string(body, "sync_session")) { return 400; }
    let list = j_get(body, "operations");
    if j_kind(list) != 3 || !j_first(list) { return 400; }
    let op = j_first(list);
    let n = 0;
    while op {
        n = n + 1;
        if n > 50 { return 400; }
        op = j_next(op);
    }
    return 200;
}
