import "scopes.flex";
import "access.flex";

// Registry lifetime and tool definitions belong to the startup arena.
// Registration is explicit. Callers must opt in to an unscoped tool.
fn mcp_registry(index) {
    if j_kind(index) != 4 { return 0; }
    let registry = m_take(24);
    store64(registry, index);
    store64(registry + 8, j_object());
    store64(registry + 16, j_array());
    return registry;
}

fn mcp_tool_scopes(tool) {
    let schemes = j_get(j_get(tool, "_meta"), "securitySchemes");
    return j_get(j_first(schemes), "scopes");
}

fn mcp_registration(registry, name) {
    if !registry || !m_len(name) { return 0; }
    return j_value(j_get(load64(registry + 8), name));
}

fn mcp_scheme_mask(registry, scheme) {
    if !m_eq(j_string(scheme, "type"), "oauth2") { return -1; }
    let scopes = j_get(scheme, "scopes");
    if j_kind(scopes) != 3 { return -1; }
    let item = j_first(scopes);
    let required = 0;
    while item {
        if j_kind(item) != 2 { return -1; }
        let bit = j_integer(load64(registry), j_value(item));
        if !mcp_valid_scope_bit(bit) || (required & bit) { return -1; }
        required = required | bit;
        item = j_next(item);
    }
    return required;
}

fn mcp_register(registry, tool, open, tag) {
    let name = j_string(tool, "name");
    if !registry || !m_len(name) || m_len(name) > 128 || mcp_registration(registry, name) { return 0; }
    if !m_eq(j_string(j_get(tool, "inputSchema"), "type"), "object") { return 0; }
    let schemes = j_get(j_get(tool, "_meta"), "securitySchemes");
    let n = j_count(schemes);
    if schemes && (j_kind(schemes) != 3 || !n || n > 64) { return 0; }
    if !schemes {
        if !open { return 0; }
        n = 1;
    }
    let entry = m_take(32 + 8 * n);
    store64(entry, tool);
    store64(entry + 8, n);
    store64(entry + 16, !!open);
    store64(entry + 24, tag);
    let item = j_first(schemes);
    let i = 0;
    while i < n {
        let required = 0;
        if item { required = mcp_scheme_mask(registry, item); }
        if required < 0 || (!required && !open) { return 0; }
        store64(entry + 32 + 8 * i, required);
        i = i + 1;
        item = j_next(item);
    }
    j_add(load64(registry + 8), name, j_new(7, entry));
    // A separate node prevents discovery from reparenting a supplied tool.
    j_add(load64(registry + 16), 0, j_reference(tool));
    return 1;
}

fn mcp_tool(entry) { if !entry { return 0; } return load64(entry); }
fn mcp_tool_tag(entry) { if !entry { return 0; } return load64(entry + 24); }

fn mcp_list_tools(registry) {
    if !registry { return 0; }
    let out = j_object();
    j_add(out, "tools", j_reference(load64(registry + 16)));
    return out;
}
