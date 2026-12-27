// Single-user CLI example. Obtain the session once, then repeat an add with
// the same session, client, operation UUID and label to see the same result.
// A web service would derive actor from the authenticated request.
import "monolith/sync-flexdb.flex";

database Notebook {
    table notes {
        id: rowid;
        actor: i64;
        label: text;
    }
}

fn add_note(db, q, actor, session, client, operation, label) {
    let registry = mono_sync_registry();
    let mode = mono_sync_optimistic() | mono_sync_offline();
    m_assert(mono_sync_register(registry, "notes", mode), "Sync registration failed");
    let op = j_object();
    j_add(op, "id", j_text(operation));
    j_add(op, "label", j_text(label));
    let ticket = mono_sync_ticket();
    let status = mono_sync_prepare(ticket, db, q, registry, actor, client, session, "notes", op);
    if status == 200 {
        let response = mono_sync_receipts_response(mono_sync_previous(ticket));
        let note = flexdb_get(notes_table(db), j_integer(j_parse(response), "id"));
        if !note || notes_actor(note) != actor { return 0; }
        return response;
    }
    if status != 201 || !m_len(label) || m_len(label) > 1024 { return 0; }
    let id = flexdb_insert(notes_table(db), notes_values(q, actor, label));
    if !id { return 0; }
    let row = j_object();
    j_add(row, "id", j_number(id));
    let encoded = j_encode(row);
    if !mono_sync_stage(ticket, encoded) { return 0; }
    return encoded;
}

fn main(argc, argv) {
    m_assert(argc == 2 || argc == 6, "Usage: notes FILE [SESSION CLIENT_UUID OPERATION_UUID LABEL]");
    let db = Notebook_open(load64(argv + 8));
    m_assert(db, "Cannot open the notebook");
    let q = flexdb_query(db);
    m_assert(q && flexdb_begin(db) && mono_sync_init(db, q), "Cannot initialize sync");
    let result = 0;
    if argc == 2 { result = mono_sync_session(db, q); }
    else { result = add_note(db, q, 1, load64(argv + 16), load64(argv + 24), load64(argv + 32), load64(argv + 40)); }
    if result && flexdb_commit(db) { m_print(1, m_cat(result, "\n")); }
    else {
        flexdb_rollback(db);
        m_print(2, "Change rejected. Check the original session, client, operation and label.\n");
        result = 0;
    }
    flexdb_query_close(q);
    close_flexdb(db);
    return !result;
}
