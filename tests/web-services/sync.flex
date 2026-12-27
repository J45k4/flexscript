// Run each phase as a separate process against the same temporary file.
// Deliberate exits bypass close_flexdb and all application cleanup.
import "monolith/sync-flexdb.flex";

database SyncFixture {
    table sample_edits {
        id: rowid;
        label: text;
    }
}

fn interrupt() {
    syscall(60, 73, 0, 0, 0, 0, 0);
    return 0;
}

fn check_recovery(db, q, registry, client, session, op, phase) {
    let table = sample_edits_table(db);
    let ticket = mono_sync_ticket();
    m_assert(!mono_sync_stage(ticket, "not prepared") && !mono_sync_previous(ticket), "Unprepared ticket");
    let rows = flexdb_scan(q, table);
    let decision = mono_sync_prepare(ticket, db, q, registry, 11, client, session, "notes", op);
    if !m_eq(phase, "reopen") {
        m_assert(flexdb_count(rows) == 0 && decision == 201, "Partial commit before restart");
        m_assert(flexdb_insert(table, sample_edits_values(q, "one")) == 1, "First application write");
        if m_eq(phase, "before-stage") { return interrupt(); }
        if m_eq(phase, "reject") {
            let text = m_take(261890);
            let i = 0;
            while i < 261889 { store8(text + i, 120); i = i + 1; }
            store8(text + i, 0);
            m_assert(!mono_sync_stage(ticket, text), "Oversized receipt");
            return flexdb_rollback(db);
        }
        m_assert(mono_sync_stage(ticket, "{\"id\":1}"), "Stage receipt");
        m_assert(!mono_sync_stage(ticket, "{\"id\":2}"), "Ticket reuse");
        if m_eq(phase, "before-commit") { return interrupt(); }
        m_assert(m_eq(phase, "after-commit") && flexdb_commit(db), "Atomic commit");
        return interrupt();
    }
    m_assert(flexdb_count(rows) == 1 && decision == 200, "Receipt recovery");
    let previous = mono_sync_previous(ticket);
    m_assert(m_eq(mono_sync_receipts_response(previous), "{\"id\":1}"), "Recovered response");
    m_assert(!mono_sync_stage(ticket, "again"), "Replay ticket cannot write");
    m_assert(mono_sync_prepare(ticket, db, q, registry, 22, client, session, "notes", op) == 409, "Actor conflict");
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, mono_sync_uuid(), session, "notes", op) == 409, "Client conflict");
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, session, "other", op) == 400, "Unregistered collection");
    j_add(op, "extra", j_number(1));
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, session, "notes", op) == 409, "Payload conflict");
    j_put(op, "id", j_text(mono_sync_uuid()));
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, session, "notes", op) == 409, "Duplicate local ID");
    j_put(op, "local_id", j_number(-2));
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, session, "notes", op) == 201, "Dependent write");
    m_assert(mono_sync_dependency(ticket, "notes", 0, -1) == previous, "Lost dependency");
    m_assert(!mono_sync_dependency(ticket, "other", 0, -1), "Mistyped dependency");
    let replacement = mono_sync_rotate(db, q);
    m_assert(replacement && !mono_sync_stage(ticket, "stale"), "Retired ticket");
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, session, "notes", op) == 409, "Retired session");
    m_assert(flexdb_rollback(db) && flexdb_begin(db), "Rollback rotation");
    m_assert(mono_sync_check(db, q) && m_eq(mono_sync_session(db, q), session), "Original epoch restored");
    m_assert(mono_sync_rotate(db, q) && flexdb_commit(db) && flexdb_begin(db), "Permanent rotation");
    m_assert(mono_sync_check(db, q) && !m_eq(mono_sync_session(db, q), session), "Old epoch persisted");
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, session, "notes", op) == 409, "Stale miss");
    m_assert(flexdb_count(flexdb_scan(q, table)) == 1, "Rotation changed application state");
    return flexdb_commit(db);
}

fn main(argc, argv) {
    m_assert(argc == 3, "Usage: sync-test FILE PHASE");
    let db = open_flexdb(load64(argv + 8));
    m_assert(db && SyncFixture_init(db), "Application schema");
    let q = flexdb_query(db);
    m_assert(q && flexdb_begin(db) && mono_sync_init(db, q) && flexdb_commit(db), "Ledger schema");
    let registry = mono_sync_registry();
    m_assert(mono_sync_register(registry, "notes", 3), "Opt-in collection");
    m_assert(!mono_sync_register(registry, "notes", 2) && !mono_sync_register(registry, "other", 4), "Invalid registration");
    let client = "22222222-2222-4222-8222-222222222222";
    let op = j_parse("{\"id\":\"11111111-1111-4111-8111-111111111111\",\"local_id\":-1}");
    m_assert(flexdb_begin(db), "Start application transaction");
    let session = mono_sync_session(db, q);
    m_assert(check_recovery(db, q, registry, client, session, op, load64(argv + 16)), "Recovery checks");
    flexdb_query_close(q);
    return !close_flexdb(db);
}
