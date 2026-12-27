import "../json/nodes.flex";
import "policy.flex";

// 0 notification, 1 initialize, 2 ping, 3 list, 4 call. Negative results
// are JSON-RPC error codes. Parsing and transport errors belong to the host.
fn mcp_method(body) {
    let id = j_get(body, "id");
    let method = j_string(body, "method");
    let n = 0;
    if j_kind(id) == 2 { n = m_len(j_value(id)); }
    let status = mcp_envelope(m_eq(j_string(body, "jsonrpc"), "2.0"), m_len(method), j_kind(id), n, j_kind(j_get(body, "params")));
    if status != 1 { return status; }
    if m_eq(method, "initialize") { return 1; }
    if m_eq(method, "ping") { return 2; }
    if m_eq(method, "tools/list") { return 3; }
    if m_eq(method, "tools/call") { return 4; }
    return -32601;
}

fn mcp_rpc(id, result, code, message) {
    let out = j_object();
    j_add(out, "jsonrpc", j_text("2.0"));
    if j_kind(id) == 1 || j_kind(id) == 2 { j_add(out, "id", j_reference(id)); }
    else { j_add(out, "id", j_nothing()); }
    if code {
        let error = j_add(out, "error", j_object());
        j_add(error, "code", j_number(code));
        j_add(error, "message", j_text(message));
    } else { j_add(out, "result", result); }
    return out;
}

fn mcp_initialize(params, name, version, instructions) {
    let out = j_object();
    let protocol = j_string(params, "protocolVersion");
    if !m_eq(protocol, "2024-11-05") && !m_eq(protocol, "2025-03-26") && !m_eq(protocol, "2025-06-18") { protocol = "2025-11-25"; }
    j_add(out, "protocolVersion", j_text(protocol));
    j_add(out, "capabilities", j_parse("{\"tools\":{}}"));
    let info = j_add(out, "serverInfo", j_object());
    j_add(info, "name", j_text(name));
    j_add(info, "version", j_text(version));
    if instructions { j_add(out, "instructions", j_text(instructions)); }
    return out;
}

// Support pre-encoded text so an embedding server can enforce its own
// response budget before doing any JSON serialization or database commit.
fn mcp_tool_result(data, encoded, error, challenge) {
    if !error && !encoded { return 0; }
    let result = j_object();
    let array = j_add(result, "content", j_array());
    let text = j_add(array, 0, j_object());
    j_add(text, "type", j_text("text"));
    if error {
        j_add(text, "text", j_text(error));
        j_add(result, "isError", j_boolean(1));
        if challenge {
            let meta = j_add(result, "_meta", j_object());
            let challenges = j_add(meta, "mcp/www_authenticate", j_array());
            j_add(challenges, 0, j_text(challenge));
        }
    } else {
        j_add(text, "text", j_text(encoded));
        if data { j_add(result, "structuredContent", data); }
    }
    return result;
}
