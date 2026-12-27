// Optional durable receipt storage. All functions use the caller's database
// and transaction. Commit exactly once after staging the application writes
// AND the receipt. Roll back the entire operation on every error.
import "sync.flex";
import "../db/flexdb.flex";
extend "../db/schema.flex";

database MonoSync {
    table mono_sync_epochs {
        id: rowid;
        session_id: text;
        entries: i64;
        used_bytes: i64;
    }
    table mono_sync_receipts {
        id: rowid;
        operation: text;
        actor: i64;
        client: text;
        local: i64;
        resource: text;
        fingerprint: text;
        response: text;
    }
}

fn mono_sync_epoch(db) { return flexdb_get(mono_sync_epochs_table(db), 1); }

// Also usable by a cold-backup validator. Never replace a partial ledger
// with an empty one: a lost receipt must not make an old ID writable.
fn mono_sync_check(db, q) {
    let epochs = mono_sync_epochs_table(db);
    let receipts = mono_sync_receipts_table(db);
    if !epochs || !receipts || !mono_sync_epochs_matches(epochs) || !mono_sync_receipts_matches(receipts) { return 0; }
    let head = mono_sync_epoch(db);
    let states = flexdb_scan(q, epochs);
    let rows = flexdb_scan(q, receipts);
    if !head || !states || !rows || flexdb_count(states) != 1 || !mono_sync_valid_id(mono_sync_epochs_session_id(head)) { return 0; }
    if flexdb_count(rows) != mono_sync_epochs_entries(head) { return 0; }
    let used = 0;
    let i = 0;
    while i < flexdb_count(rows) {
        let row = flexdb_at(rows, i);
        let local = mono_sync_receipts_local(row);
        if !mono_sync_valid_id(mono_sync_receipts_operation(row)) || !mono_sync_valid_id(mono_sync_receipts_client(row)) ||
            mono_sync_receipts_actor(row) <= 0 || (local && !mono_sync_local(local)) ||
            !m_len(mono_sync_receipts_resource(row)) || m_len(mono_sync_receipts_resource(row)) > 64 ||
            m_len(mono_sync_receipts_fingerprint(row)) != 64 { return 0; }
        used = mono_sync_charge(i, used, m_len(mono_sync_receipts_response(row)));
        if used < 0 { return 0; }
        i = i + 1;
    }
    return used == mono_sync_epochs_used_bytes(head);
}

// Call once in a write transaction. Schema and initial epoch are atomic.
fn mono_sync_init(db, q) {
    if !auth_crypto_init() { return 0; }
    if mono_sync_epochs_table(db) || mono_sync_receipts_table(db) { return mono_sync_check(db, q); }
    let epochs = mono_sync_epochs_create(db);
    if !epochs || !mono_sync_receipts_create(db) { return 0; }
    return flexdb_insert(epochs, mono_sync_epochs_values(q, mono_sync_uuid(), 0, 0)) == 1;
}

// Changing the session and dropping its receipts is one transaction.
// There is never a state in which an old session can write into a new one.
fn mono_sync_rotate(db, q) {
    let head = mono_sync_epoch(db);
    let receipts = mono_sync_receipts_table(db);
    let rows = flexdb_scan(q, receipts);
    if !head || !rows || flexdb_count(rows) != mono_sync_epochs_entries(head) { return 0; }
    let session = mono_sync_uuid();
    if m_eq(session, mono_sync_epochs_session_id(head)) { return 0; }
    let i = 0;
    while i < flexdb_count(rows) {
        if !flexdb_delete(receipts, mono_sync_receipts_id(flexdb_at(rows, i))) { return 0; }
        i = i + 1;
    }
    if !flexdb_update(mono_sync_epochs_table(db), 1, mono_sync_epochs_values(q, session, 0, 0)) { return 0; }
    return session;
}

fn mono_sync_session(db, q) {
    let head = mono_sync_epoch(db);
    if !head { return 0; }
    if !mono_sync_room(mono_sync_epochs_entries(head), mono_sync_epochs_used_bytes(head)) { return mono_sync_rotate(db, q); }
    return mono_sync_epochs_session_id(head);
}

// A request-local ticket lives only inside one serialized write transaction.
// Fields: db, query, epoch, receipt scan, actor, client, operation, local,
// resource, original fingerprint, replay row and write decision.
fn mono_sync_ticket() {
    let ticket = m_take(96);
    store64(ticket + 80, 0);
    store64(ticket + 88, -1);
    return ticket;
}

fn mono_sync_lookup(ticket, operation, local) {
    let rows = load64(ticket + 24);
    let i = flexdb_count(rows);
    while i {
        i = i - 1;
        let row = flexdb_at(rows, i);
        if operation && m_eq(mono_sync_receipts_operation(row), operation) { return row; }
        if local && mono_sync_receipts_local(row) == local && mono_sync_owner(load64(ticket + 32),
            mono_sync_receipts_actor(row), m_eq(load64(ticket + 40), mono_sync_receipts_client(row))) { return row; }
    }
    return 0;
}

// A saved result is available only to its actor and client. Applications
// must also check current access to the actual record before projecting it.
fn mono_sync_bound(ticket, row, resource) {
    return row && m_eq(resource, mono_sync_receipts_resource(row)) &&
        mono_sync_owner(load64(ticket + 32), mono_sync_receipts_actor(row),
            m_eq(load64(ticket + 40), mono_sync_receipts_client(row)));
}

fn mono_sync_dependency(ticket, resource, operation, local) {
    if !ticket || load64(ticket + 88) != 1 { return 0; }
    if operation {
        if local || !mono_sync_valid_id(operation) { return 0; }
    } else if !mono_sync_local(local) { return 0; }
    let row = mono_sync_lookup(ticket, operation, local);
    if !mono_sync_bound(ticket, row, resource) { return 0; }
    return row;
}

fn mono_sync_previous(ticket) { return load64(ticket + 80); }

// Freeze the original operation before defaults and local-ID resolution.
// Return 201 for a new write, 200 for replay, or a failure status.
// Call only after authenticating the envelope. A new ticket is required
// for each operation. IDs are unique across clients within a generation.
fn mono_sync_prepare(ticket, db, q, registry, actor, client, session, resource, op) {
    store64(ticket + 88, -1);
    store64(ticket + 80, 0);
    if actor <= 0 || !mono_sync_valid_id(client) || !mono_sync_valid_id(session) { return 400; }
    if !mono_sync_accept(mono_sync_mode(registry, resource), 1) { return 400; }
    let id = j_string(op, "id");
    let local = j_integer(op, "local_id");
    if !mono_sync_valid_id(id) || (j_kind(j_get(op, "local_id")) > 0 && !mono_sync_local(local)) { return 400; }
    let head = mono_sync_epoch(db);
    if !head { return 500; }
    let current = m_eq(session, mono_sync_epochs_session_id(head));
    if !current { return 409; }
    let rows = flexdb_scan(q, mono_sync_receipts_table(db));
    if !rows || flexdb_count(rows) != mono_sync_epochs_entries(head) { return 500; }
    store64(ticket, db);
    store64(ticket + 8, q);
    store64(ticket + 16, head);
    store64(ticket + 24, rows);
    store64(ticket + 32, actor);
    store64(ticket + 40, client);
    let hash = auth_digest(j_encode(op));
    mono_sync_bind(ticket, id, local, resource, hash);
    let previous = mono_sync_lookup(ticket, id, 0);
    let same = mono_sync_bound(ticket, previous, resource) && m_eq(hash, mono_sync_receipts_fingerprint(previous));
    let decision = mono_sync_action(current, previous, same);
    if decision < 0 { return 409; }
    if !decision {
        store64(ticket + 80, previous);
        return 200;
    }
    if local && mono_sync_lookup(ticket, 0, local) { return 409; }
    if !mono_sync_room(flexdb_count(rows), mono_sync_epochs_used_bytes(head)) { return 409; }
    store64(ticket + 88, decision);
    return 201;
}

fn mono_sync_stage(ticket, encoded) {
    if !ticket || load64(ticket + 88) != 1 { return 0; }
    let db = load64(ticket);
    let q = load64(ticket + 8);
    let before = load64(ticket + 16);
    let head = mono_sync_epoch(db);
    if !head { return 0; }
    let session = mono_sync_epochs_session_id(head);
    let count = mono_sync_epochs_entries(head);
    let charge = mono_sync_charge(count, mono_sync_epochs_used_bytes(head), m_len(encoded));
    if !mono_sync_claim(ticket, m_eq(session, mono_sync_epochs_session_id(before)),
        mono_sync_epochs_entries(before), count, charge) { return 0; }
    let record = mono_sync_receipts_values(q, load64(ticket + 48), load64(ticket + 32), load64(ticket + 40),
        load64(ticket + 56), load64(ticket + 64), load64(ticket + 72), encoded);
    if !record || !flexdb_insert(mono_sync_receipts_table(db), record) { return 0; }
    return flexdb_update(mono_sync_epochs_table(db), 1, mono_sync_epochs_values(q, session, count + 1, charge));
}
