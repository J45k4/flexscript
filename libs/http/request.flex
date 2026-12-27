// HTTP/1.x origin-form requests. All fields are owned by the caller's
// scratch arena. Keep the body as a separate byte span, never a C string.
import "io.flex";
import "server-policy.flex";

fn http_header_is(a, b) {
    if !a || !b { return 0; }
    let i = 0;
    while load8(a + i) {
        if http_ascii_lower(load8(a + i)) != http_ascii_lower(load8(b + i)) { return 0; }
        i = i + 1;
    }
    return !load8(b + i);
}

fn http_request_method(req) { return load64(req); }
fn http_request_path(req) { return load64(req + 8); }
fn http_request_query(req) { return load64(req + 16); }
fn http_request_length(req) { return load64(req + 24); }
fn http_request_fields(req) { return load64(req + 32); }
fn http_field_name(field) { return load64(field); }
fn http_field_value(field) { return load64(field + 8); }
fn http_field_next(field) { return load64(field + 16); }
fn http_request_header(req, name) {
    let field = http_request_fields(req);
    while field {
        if http_header_is(http_field_name(field), name) { return http_field_value(field); }
        field = http_field_next(field);
    }
    return 0;
}

fn http_request_repeated(req, name) {
    let seen = 0;
    let field = http_request_fields(req);
    while field {
        if http_header_is(http_field_name(field), name) {
            if seen { return 1; }
            seen = 1;
        }
        field = http_field_next(field);
    }
    return 0;
}

fn http_request_new() {
    let req = m_take(40);
    store64(req, ""); store64(req + 8, ""); store64(req + 16, "");
    store64(req + 24, 0); store64(req + 32, 0);
    return req;
}

fn hs_start_line(req, bytes, end) {
    let method = 0;
    while method < end && http_token_byte(load8(bytes + method)) { method = method + 1; }
    if !method || method + 1 >= end || load8(bytes + method) != 32 || load8(bytes + method + 1) != 47 { return 0; }
    store64(req, m_slice(bytes, method));
    let p = method + 1;
    let q = 0;
    while p < end && load8(bytes + p) != 32 {
        let c = load8(bytes + p);
        if !http_valid_target_byte(c) { return 0; }
        if c == 63 && !q { q = p; }
        p = p + 1;
    }
    if p >= end { return 0; }
    let version = m_slice(bytes + p + 1, end - p - 1);
    if !m_eq(version, "HTTP/1.1") && !m_eq(version, "HTTP/1.0") { return 0; }
    if q { store64(req + 16, m_slice(bytes + q + 1, p - q - 1)); p = q; }
    store64(req + 8, m_slice(bytes + method + 1, p - method - 1));
    return 1;
}

// Parse exactly one header block, including its terminating empty line.
// Reject ambiguous framing, even when both lengths happen to agree.
fn http_request_parse(req, bytes, end) {
    if !req || !bytes || end < 4 || end > 8192 { return 400; }
    store64(req + 16, ""); store64(req + 24, 0); store64(req + 32, 0);
    let tail = req + 32;
    let framing = 0;
    let p = 0;
    while p < end {
        let start = p;
        while p < end && load8(bytes + p) != 13 {
            if !http_valid_header_byte(load8(bytes + p)) { return 400; }
            p = p + 1;
        }
        if p + 1 >= end || load8(bytes + p + 1) != 10 { return 400; }
        if p == start {
            if p + 2 != end || !(framing & 1) { return 400; }
            return 200;
        }
        if !start {
            if !hs_start_line(req, bytes, p) { return 400; }
        } else {
            let colon = start;
            while colon < p && http_token_byte(load8(bytes + colon)) { colon = colon + 1; }
            if colon == start || colon == p || load8(bytes + colon) != 58 { return 400; }
            let name = m_slice(bytes + start, colon - start);
            let first = colon + 1;
            let last = p;
            while first < last && (load8(bytes + first) == 32 || load8(bytes + first) == 9) { first = first + 1; }
            while last > first && (load8(bytes + last - 1) == 32 || load8(bytes + last - 1) == 9) { last = last - 1; }
            let value = m_slice(bytes + first, last - first);
            let host = http_header_is(name, "host");
            let length = http_header_is(name, "content-length");
            framing = http_framing(framing, host, length, http_header_is(name, "transfer-encoding"));
            if framing < 0 || (host && !load8(value)) { return 400; }
            if length {
                let n = m_number(value);
                if n < 0 { return 400; }
                store64(req + 24, n);
            }
            let field = m_take(24);
            store64(tail, field); store64(field, name); store64(field + 8, value);
            tail = field + 16;
            store64(tail, 0);
        }
        p = p + 2;
    }
    return 400;
}

fn http_status_text(code) {
    if code == 200 { return "200 OK"; }
    if code == 201 { return "201 Created"; }
    if code == 202 { return "202 Accepted"; }
    if code == 204 { return "204 No Content"; }
    if code == 301 { return "301 Moved Permanently"; }
    if code == 302 { return "302 Found"; }
    if code == 303 { return "303 See Other"; }
    if code == 304 { return "304 Not Modified"; }
    if code == 307 { return "307 Temporary Redirect"; }
    if code == 308 { return "308 Permanent Redirect"; }
    if code == 400 { return "400 Bad Request"; }
    if code == 401 { return "401 Unauthorized"; }
    if code == 403 { return "403 Forbidden"; }
    if code == 404 { return "404 Not Found"; }
    if code == 405 { return "405 Method Not Allowed"; }
    if code == 408 { return "408 Request Timeout"; }
    if code == 409 { return "409 Conflict"; }
    if code == 413 { return "413 Content Too Large"; }
    if code == 415 { return "415 Unsupported Media Type"; }
    if code == 422 { return "422 Unprocessable Content"; }
    if code == 429 { return "429 Too Many Requests"; }
    if code == 431 { return "431 Request Header Fields Too Large"; }
    if code == 500 { return "500 Internal Server Error"; }
    if code == 502 { return "502 Bad Gateway"; }
    if code == 503 { return "503 Service Unavailable"; }
    if code == 504 { return "504 Gateway Timeout"; }
    if code >= 200 && code <= 599 { return m_cat(m_int(code), " Response"); }
    return "500 Internal Server Error";
}

// Extra headers are trusted, CRLF-terminated application output.
fn http_send_headers(fd, code, type, size, extra) {
    if size < 0 || code < 200 || code > 599 { return 0; }
    let out = m_buffer();
    m_text(out, "HTTP/1.1 "); m_text(out, http_status_text(code));
    m_text(out, "\r\nConnection: close\r\n");
    if http_sends_body(0, code) {
        m_text(out, "Content-Type: "); m_text(out, type);
        m_text(out, "\r\nContent-Length: "); m_text(out, m_int(size)); m_text(out, "\r\n");
    }
    m_text(out, extra); m_text(out, "\r\n");
    return m_send(fd, m_data(out), load64(out + 8));
}

fn http_send_bytes(fd, head, code, type, data, size, extra) {
    if !http_send_headers(fd, code, type, size, extra) { return 0; }
    if !http_sends_body(head, code) || !size { return 1; }
    return m_send(fd, data, size);
}
