// Exercise both bounds in real FlexDB transactions. Fill the generation,
// check the oldest receipt across reopen, then rotate and write again.
import "monolith/sync-flexdb.flex";

fn main(argc, argv) {
    m_assert(argc == 4, "Usage: sync-capacity FILE COUNT SIZE");
    let path = load64(argv + 8);
    let db = open_flexdb(path);
    m_assert(db, "Create test database");
    let q = flexdb_query(db);
    m_assert(flexdb_begin(db) && mono_sync_init(db, q), "sync init");
    let session = mono_sync_session(db, q);
    let original = m_slice(session, 36);
    let client = mono_sync_uuid();
    let registry = mono_sync_registry();
    m_assert(mono_sync_register(registry, "records", 3), "register");
    m_assert(flexdb_commit(db), "init commit");
    flexdb_query_close(q);
    let first = mono_sync_uuid();
    let target = m_number(load64(argv + 16));
    let bytes = m_number(load64(argv + 24));
    m_assert((target == 10000 && bytes == 45) || (target == 128 && bytes == 261888), "Expected capacity boundary");
    let payload = m_take(bytes + 1);
    let i = 0;
    while i < bytes { store8(payload + i, 65); i = i + 1; }
    store8(payload + i, 0);
    let mark = m_mark();
    i = 0;
    while i < target {
        let op = j_object();
        let id = first;
        if i { id = mono_sync_uuid(); }
        j_add(op, "id", j_text(id));
        j_add(op, "local_id", j_number(-i - 1));
        q = flexdb_query(db);
        m_assert(flexdb_begin(db), "begin");
        let ticket = mono_sync_ticket();
        let action = mono_sync_prepare(ticket, db, q, registry, 11, client, original, "records", op);
        m_assert(action == 201, "unexpected op");
        m_assert(mono_sync_stage(ticket, payload), "stage");
        m_assert(flexdb_commit(db), "commit");
        flexdb_query_close(q);
        i = i + 1;
        if !(i % 50) { m_reset(mark); }
    }
    m_assert(close_flexdb(db), "close");
    db = open_flexdb(path);
    q = flexdb_query(db);
    m_assert(flexdb_begin(db) && mono_sync_init(db, q), "reopen");
    let ticket = mono_sync_ticket();
    let op = j_object();
    j_add(op, "id", j_text(first));
    j_add(op, "local_id", j_number(-1));
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, original, "records", op) == 200, "oldest replay");
    m_assert(m_len(mono_sync_receipts_response(mono_sync_previous(ticket))) == bytes, "receipt size");
    j_put(op, "id", j_text(mono_sync_uuid()));
    j_put(op, "local_id", j_number(-target - 1));
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, original, "records", op) == 409, "full");
    let next = mono_sync_session(db, q);
    m_assert(next && !m_eq(original, next) && flexdb_commit(db), "rotate");
    m_assert(flexdb_begin(db) && mono_sync_check(db, q), "check rotation");
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, original, "records", op) == 409, "stale session");
    m_assert(mono_sync_prepare(ticket, db, q, registry, 11, client, next, "records", op) == 201, "new session");
    m_assert(mono_sync_stage(ticket, "record") && flexdb_commit(db), "commit after rotation");
    flexdb_query_close(q);
    m_assert(close_flexdb(db), "close 2");
    db = open_flexdb(path);
    q = flexdb_query(db);
    m_assert(mono_sync_check(db, q) && mono_sync_epochs_entries(mono_sync_epoch(db)) == 1, "new session reopened");
    flexdb_query_close(q);
    m_assert(close_flexdb(db), "final close");
    return 0;
}
