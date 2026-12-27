// Monolith request, routing and stream helpers. No app callbacks required.
import "../encoding/url.flex";
import "request-policy.flex";
import "../http/server.flex";
import "support.flex";
import "multipart.flex";
import "launch.flex";
import "cache.flex";

global web_name = 0;
global web_port = 0;
global web_server = 0;
global web_heartbeat = 0;
global web_body = 0;
global web_revision = 0;
global web_method = 0;
global web_path = 0;
global web_host = 0;
global web_origin = 0;
global web_type = 0;
global web_accept = 0;
global web_length = 0;
global web_cookie = 0;
global web_multipart = 0;
global web_fields = 0;
global web_field_count = 0;
global web_extra = 0;
global web_if_none_match = 0;

fn web_lower(c) { return http_ascii_lower(c); }
fn web_header(a, b) { return http_header_is(a, b); }
fn web_token_char(c) { return http_token_byte(c); }
fn web_status(code) { return http_status_text(code); }
fn web_reply(fd, code, type, body, extra) {
    let policy = "Cache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nContent-Security-Policy: default-src 'none'; script-src 'self'; style-src 'self'; connect-src 'self'; form-action 'self'; base-uri 'none'; frame-ancestors 'none'\r\n";
    let headers = m_cat(policy, m_cat(web_extra, extra));
    web_extra = "";
    return http_send_bytes(fd, m_eq(web_method, "HEAD"), code, type, body, m_len(body), headers);
}
fn web_resource(fd, resource, mode, seconds) {
    return mono_resource_reply(fd, web_method, web_if_none_match, resource, mode, seconds);
}
fn web_hex(c) { return enc_hex_value(c); }
fn web_decode(p, n) { return enc_url_decode(p, n, 1); }

// Publish the fields only once the entire form is valid. A failed parse
// clears the previous request and cannot expose a partial set of values.
fn web_form(p, n) {
    web_field_clear();
    if n < 0 || n > 8388608 || (!p && n) { return 0; }
    let fields = m_take(64 * 16);
    let count = 0;
    let i = 0;
    while i < n {
        if !web_field_room(count) { return 0; }
        let start = i;
        while i < n && load8(p + i) != 38 && load8(p + i) != 61 { i = i + 1; }
        if i == n || load8(p + i) != 61 { return 0; }
        let key = web_decode(p + start, i - start);
        i = i + 1;
        start = i;
        while i < n && load8(p + i) != 38 { i = i + 1; }
        let value = web_decode(p + start, i - start);
        if !key || !load8(key) || !value { return 0; }
        let j = 0;
        while j < count {
            if m_eq(load64(fields + j * 16), key) { return 0; }
            j = j + 1;
        }
        store64(fields + count * 16, key);
        store64(fields + count * 16 + 8, value);
        count = count + 1;
        i = i + 1;
    }
    web_fields = fields;
    web_field_count = count;
    return 1;
}

fn web_get(key) {
    let i = 0;
    while i < web_field_count {
        if m_eq(web_field_name(i), key) { return web_field_value(i); }
        i = i + 1;
    }
    return "";
}
fn web_form_type(value) {
    if !value { return 0; }
    let n = 0;
    while load8(value + n) && load8(value + n) != 59 { n = n + 1; }
    while n > 0 && (load8(value + n - 1) == 32 || load8(value + n - 1) == 9) { n = n - 1; }
    return web_header(m_slice(value, n), "application/x-www-form-urlencoded");
}

fn web_field_name(i) {
    if i < 0 || i >= web_field_count { return 0; }
    return load64(web_fields + i * 16);
}
fn web_field_value(i) {
    if i < 0 || i >= web_field_count { return 0; }
    return load64(web_fields + i * 16 + 8);
}
fn web_field_set(i, value) {
    if i < 0 || i >= web_field_count || !value { return 0; }
    store64(web_fields + i * 16 + 8, value);
    return 1;
}
fn web_has(key) {
    let i = 0;
    while i < web_field_count {
        if m_eq(web_field_name(i), key) { return 1; }
        i = i + 1;
    }
    return 0;
}
fn web_field_clear() { web_field_count = 0; web_fields = 0; return 0; }

fn web_listen(port, max_body, budget, deadline_ms) {
    web_server = http_server_listen(port, max_body, budget, deadline_ms);
    web_port = port;
    web_heartbeat = m_now();
    web_revision = 0;
    web_path = "";
    web_method = "";
    return web_server;
}

fn web_current() { return http_server_current(web_server); }
fn web_fd() { return http_connection_fd(web_current()); }
fn web_close(c) { return http_connection_close(c); }
fn web_capacity() { return http_server_capacity(); }
fn web_channel(i, kind) {
    let c = http_server_connection(web_server, i);
    if !c || http_connection_kind(c) != kind { return 0; }
    return c;
}
fn web_channel_count(kind) {
    let n = 0;
    let i = 0;
    while i < web_capacity() { if web_channel(i, kind) { n = n + 1; } i = i + 1; }
    return n;
}
fn web_defer(context) { return http_connection_hold(web_current(), -1, context); }
fn web_deferred() { return http_connection_kind(web_current()) == -1; }
fn web_pending(i) { return web_channel(i, -1); }
fn web_finish() {
    let c = web_current();
    if c && !http_connection_kind(c) { web_close(c); }
    web_body = 0;
    web_path = "";
    web_method = "";
    return 1;
}

// Channel 1 is reserved for the revision feed. Other positive channel
// numbers are private to the application. Data must already be SSE framed.
fn web_stream_start(channel, context, initial) {
    if channel <= 0 || !m_eq(web_method, "GET") || http_connection_kind(web_current()) { return 0; }
    let headers = "HTTP/1.1 200 OK\r\nContent-Type: text/event-stream\r\nCache-Control: no-store\r\nConnection: close\r\nX-Accel-Buffering: no\r\nX-Content-Type-Options: nosniff\r\n\r\n";
    if !m_send(web_fd(), headers, m_len(headers)) || !m_send(web_fd(), initial, m_len(initial)) { return 0; }
    return http_connection_hold(web_current(), channel, context);
}

fn web_stream_send(c, data, timeout) {
    if !c || http_connection_kind(c) <= 0 { return 0; }
    if m_send_for(http_connection_fd(c), data, m_len(data), timeout) { return 1; }
    web_close(c);
    return 0;
}

fn web_revision_event() { return m_cat("data: ", m_cat(m_int(web_revision), "\n\n")); }
fn web_subscribe() {
    if web_channel_count(1) >= 32 { return web_reply(web_fd(), 503, "text/plain", "Too many live connections\n", ""); }
    return web_stream_start(1, 0, web_revision_event());
}

fn web_publish() {
    web_revision = web_revision + 1;
    let message = web_revision_event();
    let i = 0;
    while i < web_capacity() {
        let c = web_channel(i, 1);
        if c { web_stream_send(c, message, 25); }
        i = i + 1;
    }
    return 0;
}

fn web_poll_begin(delay_ms) {
    let now = m_now();
    if now - web_heartbeat >= 15000 {
        let i = 0;
        while i < web_capacity() {
            let c = http_server_connection(web_server, i);
            if c && http_connection_kind(c) > 0 { web_stream_send(c, ": keepalive\n\n", 25); }
            i = i + 1;
        }
        web_heartbeat = now;
    }
    return http_server_poll(web_server, delay_ms);
}

fn web_request_header(name) { return http_request_header(http_server_request(web_server), name); }
fn web_repeated(name) { return http_request_repeated(http_server_request(web_server), name); }
fn web_route(method, path) { return (!method || m_eq(method, web_method)) && m_eq(path, web_path); }
fn web_prefix(prefix) {
    let i = 0;
    while load8(prefix + i) {
        if load8(prefix + i) != load8(web_path + i) { return 0; }
        i = i + 1;
    }
    return 1;
}
fn web_reading() { return m_eq(web_method, "GET") || m_eq(web_method, "HEAD"); }

// Enforce an exact local/public Host and same-origin mutations before
// allocating space for large bodies. The public origin is configured by the
// application and never taken from forwarding headers.
fn web_guard(authority, origin, api) {
    let port = m_int(web_port);
    let known = m_eq(web_host, m_cat("127.0.0.1:", port)) || m_eq(web_host, m_cat("localhost:", port)) ||
        (authority && m_eq(web_host, authority));
    if !origin { origin = m_cat("http://", web_host); }
    let same = !web_origin || m_eq(web_origin, origin);
    let cross = web_header(web_request_header("sec-fetch-site"), "cross-site");
    let rest = m_eq(web_method, "PUT") || m_eq(web_method, "PATCH") || m_eq(web_method, "DELETE") || m_eq(web_method, "OPTIONS");
    return web_access_status(known, web_reading(), web_length, same, cross, m_eq(web_method, "POST"), api, rest);
}

fn web_bind_request(req) {
    web_method = http_request_method(req);
    web_path = http_request_path(req);
    web_length = http_request_length(req);
    web_host = http_request_header(req, "host");
    web_origin = http_request_header(req, "origin");
    web_type = http_request_header(req, "content-type");
    web_cookie = http_request_header(req, "cookie");
    web_accept = http_request_header(req, "accept");
    web_if_none_match = 0;
    if !web_type { web_type = ""; }
    if !web_cookie { web_cookie = ""; }
    if !web_accept { web_accept = ""; }
    if web_repeated("origin") || web_repeated("cookie") || web_repeated("content-type") ||
        web_repeated("authorization") || web_repeated("x-forwarded-for") || web_repeated("sec-fetch-site") { return 400; }
    let field = http_request_fields(req);
    while field {
        if web_header(http_field_name(field), "if-none-match") {
            web_if_none_match = mono_resource_condition(web_if_none_match, http_field_value(field));
        }
        field = http_field_next(field);
    }
    let query = http_request_query(req);
    if load8(query) && !web_form(query, m_len(query)) { return 400; }
    return 200;
}

// 0 ends this poll. -1 reports a disconnected deferred request, which
// requires releasing the owned context and closing the connection.
fn web_next(authority, origin, api) {
    while 1 {
        web_field_clear();
        web_method = ""; web_path = ""; web_body = 0; web_extra = ""; web_multipart = 0;
        let code = http_server_next(web_server);
        if code == -1 && !web_deferred() { web_close(web_current()); }
        else {
            if code != 200 { return code; }
            code = web_bind_request(http_server_request(web_server));
            if code == 200 { code = web_guard(authority, origin, api); }
            if code == 200 { code = http_server_receive(web_server); }
            if code == 200 { web_body = http_server_body(web_server); }
            if code { return code; }
        }
    }
    return 0;
}
