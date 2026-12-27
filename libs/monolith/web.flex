// Small form applications implement app_init, app_request and app_tick.
// For explicit REST routing and asynchronous work import requests.flex.
import "requests.flex";

fn web_dispatch(slot) {
    let fd = http_connection_fd(slot);
    if web_route("GET", "/events") { return web_subscribe(); }
    if m_eq(web_method, "POST") {
        if web_form_type(web_type) {
            if !web_form(web_body, web_length) { return web_reply(fd, 400, "text/plain", "Invalid form data\n", ""); }
        } else if mono_mp_prefix_type(web_type, "multipart/form-data") {
            let check = mono_mp_open(web_type, web_body, web_length, 64);
            let status = -1;
            if check {
                status = mono_mp_next(check);
                while status > 0 { status = mono_mp_next(check); }
            }
            if status < 0 { return web_reply(fd, 400, "text/plain", "Invalid multipart form data\n", ""); }
            web_multipart = mono_mp_open(web_type, web_body, web_length, 64);
        } else { return web_reply(fd, 415, "text/plain", "Expected form data\n", ""); }
    }
    return app_request(fd);
}

fn web_run(argc, argv, default_port, default_db) {
    web_name = "Monolith";
    web_extra = "";
    if argc > 1 && m_eq(load64(argv + 8), "--help") { m_print(1, "Usage: app [PORT [DATABASE]]\nBinds only 127.0.0.1.\n"); return 0; }
    if argc > 3 { m_print(2, "Usage: app [PORT [DATABASE]]\n"); return 1; }
    if mono_source_entry(load64(argv)) { return mono_native(argc, argv); }
    let port = default_port;
    if argc > 1 { port = m_number(load64(argv + 8)); }
    m_assert(port >= 1 && port <= 65535, "port must be 1..65535");
    web_port = port;
    let path = default_db;
    if argc > 2 { path = load64(argv + 16); }
    app_init(path);
    m_assert(web_listen(port, 8192, 0, 2000), "cannot bind loopback port");
    let last_check = m_now();
    let mark = m_mark();
    m_print(1, m_cat(m_cat(web_name, " listening on http://127.0.0.1:"), m_cat(m_int(port), "/\n")));
    while 1 {
        m_assert(web_poll_begin(100), "poll failed");
        let code = web_next(0, 0, 0);
        while code {
            if code == 200 { web_dispatch(web_current()); }
            else if code == -1 { web_close(web_current()); }
            else if code == 405 { web_reply(web_fd(), code, "text/plain", "Method Not Allowed\n", "Allow: GET, HEAD, POST\r\n"); }
            else { web_reply(web_fd(), code, "text/plain", "Invalid request\n", ""); }
            web_finish();
            code = web_next(0, 0, 0);
        }
        let now = m_now();
        if now - last_check >= 1000 { last_check = now; app_tick(); }
        m_reset(mark);
    }
    return 0;
}
