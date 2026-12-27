// Optional, request-local authorization for native Monolith applications.
// Build the table at startup, before the first request arena mark.
import "permission-policy.flex";
import "../mcp/scopes.flex";

fn web_permissions(scopes) {
    if !scopes { return 0; }
    let index = mcp_scope_index(scopes);
    if !index { return 0; }
    let table = m_take(16);
    store64(table, index);
    store64(table + 8, j_object());
    return table;
}

fn web_scope_index(table) { if !table { return 0; } return load64(table); }

fn web_scope_mask(table, names) {
    if !table || !names { return -1; }
    let bits = mcp_scope_mask(web_scope_index(table), names);
    if !bits && m_len(names) { return -1; }
    return bits;
}

// The caller authenticates the credential and loads current account state.
// Never carry this object over to another request or another scope index.
fn web_subject(table, actor, session, api_key, is_admin, scopes) {
    return web_bind_subject(m_take(40), table, actor, session, api_key, is_admin, web_scope_mask(table, scopes));
}

fn web_guard_id(name) {
    if m_eq(name, "public") { return 1; }
    if m_eq(name, "login") { return 2; }
    if m_eq(name, "browser") { return 3; }
    if m_eq(name, "admin") { return 4; }
    if m_eq(name, "admin-browser") { return 5; }
    return 0;
}

fn web_route_method(method) {
    return m_eq(method, "GET") || m_eq(method, "HEAD") || m_eq(method, "POST") ||
        m_eq(method, "PUT") || m_eq(method, "PATCH") || m_eq(method, "DELETE") || m_eq(method, "OPTIONS");
}

// Accept the raw path only. No second decode, empty components or dot paths.
// A placeholder must occupy an entire segment in a declaration.
fn web_path_parts(path, declaring) {
    if !path || load8(path) != 47 || m_len(path) > 8192 { return 0; }
    let parts = j_array();
    let p = path + 1;
    let depth = 0;
    while load8(p) {
        if depth >= 32 { return 0; }
        let n = 0;
        while load8(p + n) && load8(p + n) != 47 {
            let c = load8(p + n);
            if !(c >= 48 && c <= 57) && !(c >= 65 && c <= 90) && !(c >= 97 && c <= 122) &&
                c != 45 && c != 46 && c != 95 && c != 126 && !(declaring && !n && c == 58) { return 0; }
            n = n + 1;
        }
        let part = m_slice(p, n);
        if !n || m_eq(part, ".") || m_eq(part, "..") { return 0; }
        if load8(part) == 58 && !m_eq(part, ":id") && !m_eq(part, ":key") { return 0; }
        j_add(parts, 0, j_text(part));
        depth = depth + 1;
        p = p + n;
        if load8(p) {
            p = p + 1;
            if !load8(p) { return 0; }
        }
    }
    return parts;
}

fn web_path_id(part) { return load8(part) != 48 && m_number(part) > 0; }

// Each node has a method map at the empty key. A variable edge must be
// disjoint from all literal siblings. Registration order cannot change access.
fn web_path_branch(node, part) {
    let branch = j_get(node, part);
    if branch { return branch; }
    let child = j_first(node);
    while child {
        let name = j_key(child);
        if m_len(name) && (m_eq(part, ":key") || m_eq(name, ":key") ||
            (m_eq(part, ":id") && web_path_id(name)) || (m_eq(name, ":id") && web_path_id(part))) { return 0; }
        child = j_next(child);
    }
    return j_add(node, part, j_object());
}

// Register all the methods together, or none. Check the return value at
// startup. A public endpoint must explicitly declare an empty scope set.
fn web_protect(table, methods, pattern, guard, scopes, handler) {
    let mode = web_guard_id(guard);
    let required = web_scope_mask(table, scopes);
    if !mode || required < 0 || (mode == 1 && required) || handler <= 0 { return 0; }
    let parts = web_path_parts(pattern, 1);
    if !parts || !m_len(methods) || load8(methods + m_len(methods) - 1) == 32 { return 0; }
    let verbs = j_object();
    let item = j_first(j_split(methods, 32));
    while item {
        let verb = j_value(item);
        if !web_route_method(verb) || j_get(verbs, verb) { return 0; }
        j_add(verbs, verb, j_number(1));
        item = j_next(item);
    }
    let node = load64(table + 8);
    item = j_first(parts);
    while item {
        node = web_path_branch(node, j_value(item));
        if !node { return 0; }
        item = j_next(item);
    }
    let entries = j_get(node, "");
    if !entries { entries = j_add(node, "", j_object()); }
    item = j_first(verbs);
    while item {
        if j_get(entries, j_key(item)) { return 0; }
        item = j_next(item);
    }
    let rule = m_take(24);
    store64(rule, handler);
    store64(rule + 8, mode);
    store64(rule + 16, required);
    item = j_first(verbs);
    while item {
        j_add(entries, j_key(item), j_new(7, rule));
        item = j_next(item);
    }
    return 1;
}

fn web_resolve(table, method, path, subject, params) {
    if !table { return -403; }
    let parts = web_path_parts(path, 0);
    if !parts { return -404; }
    let node = load64(table + 8);
    let item = j_first(parts);
    while item {
        let part = j_value(item);
        let branch = j_get(node, part);
        if !branch {
            branch = j_get(node, ":key");
            if !branch && web_path_id(part) { branch = j_get(node, ":id"); }
            if !branch { return -404; }
            if params { j_add(params, 0, j_text(part)); }
        }
        node = branch;
        item = j_next(item);
    }
    let entries = j_get(node, "");
    if !entries { return -404; }
    let rule = j_value(j_get(entries, method));
    if !rule { return -405; }
    return web_permitted_handler(web_registered_status(table, rule, subject), load64(rule));
}

// For UI affordances. Dispatch always rechecks authorization.
fn web_route_status(table, method, path, subject) {
    let result = web_resolve(table, method, path, subject, 0);
    if result < 0 { return -result; }
    return 200;
}

// Handlers are trusted native_callback values returning nonnegative results.
// Denial is a negative HTTP status and cannot invoke application code.
fn web_dispatch_route(table, method, path, subject, context) {
    let params = j_array();
    let handler = web_resolve(table, method, path, subject, params);
    if handler <= 0 { return handler; }
    return ffi_call(handler, method, path, subject, params, context, table);
}
