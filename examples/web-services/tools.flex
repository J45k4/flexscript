// A loopback MCP service independent of any database or application code.
// Optional CLOCK_KEY is a 43-character base64url token. It grants clock:read.
import "monolith/requests.flex";
import "monolith/permissions.flex";
import "mcp";
import "auth/credentials.flex";
import "datetime";

global demo_tools = 0;
global demo_key = 0;
global demo_routes = 0;

fn demo_init() {
    m_assert(auth_crypto_init(), "libsodium required");
    demo_key = h_getenv("CLOCK_KEY");
    m_assert(!demo_key || auth_token_valid(demo_key), "Invalid CLOCK_KEY");
    demo_routes = web_permissions("clock:read");
    demo_tools = mcp_registry(web_scope_index(demo_routes));
    let elapsed = j_parse("{\"name\":\"elapsed\",\"description\":\"Elapsed seconds from two timestamps\",\"inputSchema\":{\"type\":\"object\",\"properties\":{\"from\":{\"type\":\"string\",\"format\":\"date-time\"},\"to\":{\"type\":\"string\",\"format\":\"date-time\"}},\"required\":[\"from\",\"to\"]}}");
    let clock = j_parse("{\"name\":\"clock\",\"description\":\"Current UTC time\",\"inputSchema\":{\"type\":\"object\",\"properties\":{}},\"_meta\":{\"securitySchemes\":[{\"type\":\"oauth2\",\"scopes\":[\"clock:read\"]}]}}");
    m_assert(mcp_register(demo_tools, elapsed, 1, 1), "elapsed registration");
    m_assert(mcp_register(demo_tools, clock, 0, 2), "clock registration");
    m_assert(web_protect(demo_routes, "GET", "/health", "public", "", native_callback(demo_health)), "health route");
    m_assert(web_protect(demo_routes, "GET", "/clock", "login", "clock:read", native_callback(demo_clock)), "clock route");
    m_assert(web_protect(demo_routes, "POST", "/mcp", "public", "", native_callback(demo_mcp)), "MCP route");
    return 1;
}

fn demo_json(code, message) {
    return web_reply(web_fd(), code, "application/json", j_encode(message), "");
}

fn demo_call(id, params, granted) {
    let entry = mcp_registration(demo_tools, j_string(params, "name"));
    if !entry { return demo_json(200, mcp_rpc(id, 0, -32602, "Unknown tool")); }
    if !mcp_authorized(entry, granted) {
        return web_reply(web_fd(), 403, "text/plain", "Missing scope", "WWW-Authenticate: Bearer scope=\"clock:read\"\r\n");
    }
    let spec = j_get(mcp_tool(entry), "inputSchema");
    let args = mcp_validate(spec, j_get(params, "arguments"), 0, 0, 0);
    if !args { return demo_json(200, mcp_rpc(id, 0, -32602, "Invalid arguments")); }
    let data = j_object();
    if mcp_tool_tag(entry) == 1 {
        let start = dt_instant(j_string(args, "from"));
        let end = dt_instant(j_string(args, "to"));
        j_add(data, "seconds", j_number((end - start) / 1000));
    } else { j_add(data, "utc", j_text(dt_now_iso())); }
    return demo_json(200, mcp_rpc(id, mcp_tool_result(data, j_encode(data), 0, 0), 0, 0));
}

fn demo_health(verb, path, subject, captures, context, routes) {
    return web_reply(web_fd(), 200, "text/plain", "ok", "");
}

fn demo_clock(verb, path, subject, captures, context, routes) {
    let data = j_object();
    j_add(data, "utc", j_text(dt_now_iso()));
    return demo_json(200, data);
}

fn demo_mcp(verb, path, subject, captures, context, routes) {
    let message = j_parse_bytes(web_body, web_length);
    if !message { return demo_json(400, mcp_rpc(0, 0, -32700, "Parse error")); }
    let method = mcp_method(message);
    let params = j_get(message, "params");
    let id = j_get(message, "id");
    if method == -32600 { return demo_json(400, mcp_rpc(0, 0, method, "Invalid Request")); }
    if method < 0 { return demo_json(200, mcp_rpc(id, 0, method, "Method not found")); }
    if !method { return web_reply(web_fd(), 202, "text/plain", "", ""); }
    if method == 4 { return demo_call(id, params, web_granted_scopes(subject)); }
    let result = j_object();
    if method == 1 { result = mcp_initialize(params, "clock", "1.0", 0); }
    if method == 3 { result = mcp_list_tools(demo_tools); }
    return demo_json(200, mcp_rpc(id, result, 0, 0));
}

fn demo_route() {
    let key = auth_bearer(web_request_header("authorization"), "");
    let subject = 0;
    if auth_secure_equal(key, demo_key) {
        subject = web_subject(demo_routes, 1, 0, 1, 0, "clock:read");
    }
    let result = web_dispatch_route(demo_routes, web_method, web_path, subject, 0);
    if result < 0 { return web_reply(web_fd(), -result, "text/plain", web_status(-result), ""); }
    return result;
}

fn main(argc, argv) {
    h_environment(argc, argv);
    let port = 8078;
    if argc > 1 { port = m_number(load64(argv + 8)); }
    demo_init();
    m_assert(web_listen(port, 65536, 262144, 3000), "Cannot bind loopback port");
    let mark = m_mark();
    while 1 {
        m_assert(web_poll_begin(100), "Poll failed");
        let status = web_next(0, 0, 1);
        while status {
            if status == 200 { demo_route(); }
            else if status < 0 { web_close(web_current()); }
            else { web_reply(web_fd(), status, "text/plain", web_status(status), ""); }
            web_finish();
            status = web_next(0, 0, 1);
        }
        m_reset(mark);
    }
    return 0;
}
