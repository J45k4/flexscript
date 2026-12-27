// Nonblocking Linux loopback server. Polling is explicit so callers can
// schedule other work without a thread or an application callback ABI.
import "request.flex";
import "budget.flex";

// Server: listener, connections, pollfds, body cap, large-buffer budget,
// reserved bytes, deadline, iteration cursor, selected connection, request.
// Connection: fd, receive buffer, used, opened, header end, capacity, kind,
// pending total or retained context, owner. Kind 0 is an HTTP request.
fn http_server_capacity() { return 64; }
fn http_connection_fd(c) { return load64(c); }
fn http_connection_since(c) { return load64(c + 24); }
fn http_connection_kind(c) { return load64(c + 48); }
fn http_connection_context(c) {
    if !http_connection_kind(c) { return 0; }
    return load64(c + 56);
}
fn http_server_reserved(s) { return load64(s + 40); }
fn http_server_current(s) { return load64(s + 64); }
fn http_server_request(s) { return load64(s + 72); }
fn http_server_connection(s, i) {
    if i < 0 || i >= http_server_capacity() { return 0; }
    let c = load64(s + 8) + i * 72;
    if http_connection_fd(c) < 0 { return 0; }
    return c;
}

fn hs_drop_buffer(c) {
    let p = load64(c + 8);
    if p {
        let capacity = load64(c + 40);
        if capacity > 16384 {
            let s = load64(c + 64);
            m_assert(http_release(s + 40, capacity), "Invalid receive buffer accounting");
        }
        syscall(11, p, capacity, 0, 0, 0, 0);
        store64(c + 8, 0);
    }
    return 0;
}

fn http_connection_close(c) {
    if !c || http_connection_fd(c) < 0 { return 0; }
    syscall(3, http_connection_fd(c), 0, 0, 0, 0, 0);
    hs_drop_buffer(c);
    store64(c, -1); store64(c + 48, 0); store64(c + 56, 0);
    return 1;
}

// A retained connection outlives the request arena. The user owns context.
// Holding a connection releases its receive buffer immediately.
fn http_connection_hold(c, kind, context) {
    if !c || !kind || http_connection_fd(c) < 0 || http_connection_kind(c) { return 0; }
    hs_drop_buffer(c);
    store64(c + 48, kind);
    store64(c + 56, context);
    return 1;
}

fn http_server_stop(s) {
    if !s || load64(s) < 0 { return 0; }
    let i = 0;
    while i < http_server_capacity() { http_connection_close(http_server_connection(s, i)); i = i + 1; }
    syscall(3, load64(s), 0, 0, 0, 0, 0);
    store64(s, -1);
    return 1;
}

fn http_server_listen(port, max_body, budget, deadline_ms) {
    if port < 1 || port > 65535 || max_body < 0 || max_body > 1073741824 || budget < 0 || deadline_ms < 1 { return 0; }
    let listener = syscall(41, 2, 0x80801, 0, 0, 0, 0);
    if listener < 0 { return 0; }
    let address = m_take(16);
    store64(address, 2 | ((port >> 8) << 16) | ((port & 255) << 24) | (127 << 32) | (1 << 56));
    store64(address + 8, 0);
    let reuse = m_take(8);
    store64(reuse, 1);
    if syscall(54, listener, 1, 2, reuse, 4, 0) || syscall(49, listener, address, 16, 0, 0, 0) || syscall(50, listener, 64, 0, 0, 0, 0) {
        syscall(3, listener, 0, 0, 0, 0, 0);
        return 0;
    }
    let s = m_take(80);
    let slots = m_take(http_server_capacity() * 72);
    store64(s, listener);
    store64(s + 8, slots);
    store64(s + 16, m_take(8 * (http_server_capacity() + 1)));
    store64(s + 24, max_body);
    store64(s + 32, budget);
    store64(s + 40, 0);
    store64(s + 48, deadline_ms);
    store64(s + 56, http_server_capacity());
    store64(s + 64, 0);
    store64(s + 72, 0);
    let i = 0;
    while i < http_server_capacity() {
        store64(slots + i * 72, -1);
        store64(slots + i * 72 + 64, s);
        i = i + 1;
    }
    return s;
}

fn hs_accept(s) {
    let fd = syscall(288, load64(s), 0, 0, 0x80800, 0, 0);
    if fd < 0 { return 0; }
    let i = 0;
    while i < http_server_capacity() {
        let c = load64(s + 8) + i * 72;
        if http_connection_fd(c) < 0 {
            let bytes = alloc(16384);
            if bytes > 0 {
                store64(c, fd); store64(c + 8, bytes); store64(c + 16, 0); store64(c + 24, m_now());
                store64(c + 32, 0); store64(c + 40, 16384); store64(c + 48, 0); store64(c + 56, 0);
                return 1;
            }
            i = http_server_capacity();
        }
        i = i + 1;
    }
    http_send_bytes(fd, 0, 503, "text/plain", "Server busy\n", 12, "");
    syscall(3, fd, 0, 0, 0, 0, 0);
    return 0;
}

fn http_server_poll(s, delay_ms) {
    if !s || load64(s) < 0 || delay_ms < 0 || delay_ms > 2147483647 { return 0; }
    let polls = load64(s + 16);
    store64(polls, load64(s) | (1 << 32));
    let i = 0;
    while i < http_server_capacity() {
        let c = load64(s + 8) + i * 72;
        store64(polls + (i + 1) * 8, (http_connection_fd(c) & 0xffffffff) | (1 << 32));
        i = i + 1;
    }
    let ready = syscall(7, polls, http_server_capacity() + 1, delay_ms, 0, 0, 0);
    if ready < 0 && ready != -4 { return 0; }
    if (load64(polls) >> 48) & 1 { hs_accept(s); }
    store64(s + 56, 0);
    return 1;
}

fn hs_read(s, c) {
    let bytes = load64(c + 8);
    let size = load64(c + 16);
    let capacity = load64(c + 40);
    let n = syscall(0, http_connection_fd(c), bytes + size, capacity - size, 0, 0, 0);
    if n == -4 || n == -11 { return 0; }
    if n <= 0 { http_connection_close(c); return 0; }
    let pos = size - 3;
    if pos < 0 { pos = 0; }
    size = size + n;
    store64(c + 16, size);
    let end = load64(c + 32);
    if !end {
        while pos + 3 < size && pos < 8192 && !end {
            if load8(bytes + pos) == 13 && load8(bytes + pos + 1) == 10 && load8(bytes + pos + 2) == 13 && load8(bytes + pos + 3) == 10 { end = pos + 4; }
            pos = pos + 1;
        }
        if (!end && size >= 8192) || end > 8192 { return 431; }
        if !end { return 0; }
        store64(c + 32, end);
    } else if size < load64(c + 56) { return 0; }
    let req = http_request_new();
    store64(s + 72, req);
    let status = http_request_parse(req, bytes, end);
    if status != 200 { return status; }
    let body = http_body_status(end, http_request_length(req), size, load64(s + 24));
    if body && body != 200 { return body; }
    return 200;
}

// 0 ends a poll. -1 reports a disconnected retained connection. A positive
// status requires a response and close, or receive() for accepted headers.
fn http_server_next(s) {
    store64(s + 64, 0); store64(s + 72, 0);
    let now = m_now();
    while load64(s + 56) < http_server_capacity() {
        let i = load64(s + 56);
        store64(s + 56, i + 1);
        let c = http_server_connection(s, i);
        if c {
            store64(s + 64, c);
            let flags = (load64(load64(s + 16) + (i + 1) * 8) >> 48) & 0xffff;
            if http_connection_kind(c) {
                if flags & 57 { return -1; }
            } else {
                if flags & 1 {
                    let status = hs_read(s, c);
                    if status { return status; }
                }
                if flags & 56 { http_connection_close(c); }
                if http_connection_fd(c) >= 0 && now - http_connection_since(c) > load64(s + 48) { return 408; }
            }
        }
    }
    store64(s + 64, 0);
    return 0;
}

// Perform this step only after application checks of the headers. A partial
// body returns 0. Its connection will be reported again on completion.
fn http_server_receive(s) {
    let c = http_server_current(s);
    let req = http_server_request(s);
    if !c || !req || !load64(c + 8) { return 400; }
    let end = load64(c + 32);
    let size = load64(c + 16);
    let body = http_request_length(req);
    let status = http_body_status(end, body, size, load64(s + 24));
    if status { return status; }
    let total = end + body;
    store64(c + 56, total);
    let capacity = load64(c + 40);
    if total > capacity {
        if !http_can_reserve(http_server_reserved(s), total, load64(s + 32)) { return 503; }
        let large = alloc(total);
        if !hs_charge(s + 40, total, large) { return 503; }
        m_copy(large, load64(c + 8), size);
        syscall(11, load64(c + 8), capacity, 0, 0, 0, 0);
        store64(c + 8, large);
        store64(c + 40, total);
    }
    return 0;
}

fn http_server_body(s) {
    let c = http_server_current(s);
    return load64(c + 8) + load64(c + 32);
}
