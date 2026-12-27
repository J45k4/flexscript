// An isolated transport fixture. Retained connections store integer tags,
// so they cannot reference the request arena after the poll is complete.
import "monolith/requests.flex";
import "json/nodes.flex";

global aborted = 0;

fn report_state() {
    let report = j_object();
    j_add(report, "reserved", j_number(http_server_reserved(web_server)));
    j_add(report, "pending", j_number(web_channel_count(-1)));
    j_add(report, "streams", j_number(web_channel_count(1)));
    j_add(report, "aborted", j_number(aborted));
    return web_reply(web_fd(), 200, "application/json", j_encode(report), "");
}

fn finish_pending() {
    let i = 0;
    while i < web_capacity() {
        let c = web_pending(i);
        if c {
            m_assert(http_connection_context(c) == 77, "Lost deferred context");
            http_send_bytes(http_connection_fd(c), 0, 200, "text/plain", "done", 4, "");
            web_close(c);
        }
        i = i + 1;
    }
    return web_reply(web_fd(), 204, "text/plain", "never sent", "");
}

fn handle_test() {
    if web_route("GET", "/state") { return report_state(); }
    if web_route("GET", "/events") { return web_subscribe(); }
    if web_route("POST", "/publish") {
        web_publish();
        return web_reply(web_fd(), 204, "text/plain", "never sent", "");
    }
    if web_route("POST", "/defer") { return web_defer(77); }
    if web_route("POST", "/complete") { return finish_pending(); }
    if web_route("POST", "/form") {
        if !web_form(web_body, web_length) { return web_reply(web_fd(), 400, "text/plain", "", ""); }
        return web_reply(web_fd(), 200, "text/plain", web_get("field"), "");
    }
    if web_route(0, "/echo") {
        if web_reading() { return web_reply(web_fd(), 200, "text/plain", web_get("field"), ""); }
        return http_send_bytes(web_fd(), 0, 200, "application/octet-stream", web_body, web_length, "");
    }
    if web_prefix("/prefix/") { return web_reply(web_fd(), 200, "text/plain", web_method, ""); }
    return web_reply(web_fd(), 404, "text/plain", "", "");
}

fn main(argc, argv) {
    m_assert(argc == 2, "Pass a port");
    m_assert(web_listen(m_number(load64(argv + 8)), 65536, 65536, 1500), "Cannot bind");
    let mark = m_mark();
    while 1 {
        m_assert(web_poll_begin(25), "Poll failed");
        let code = web_next("demo.test", "https://demo.test", 1);
        while code {
            if code == -1 {
                m_assert(http_connection_context(web_current()) == 77, "Invalid abandoned context");
                aborted = aborted + 1;
                web_close(web_current());
            } else if code == 200 { handle_test(); }
            else { web_reply(web_fd(), code, "text/plain", web_status(code), ""); }
            web_finish();
            code = web_next("demo.test", "https://demo.test", 1);
        }
        m_reset(mark);
    }
    return 0;
}
