import "monolith/permissions.flex";

global permission_calls = 0;

fn permission_callback(method, path, subject, params, context, table) {
    permission_calls = permission_calls + 1;
    if !m_eq(method, "GET") || !m_eq(path, "/lists/12/items/4") { return 7; }
    expect(context == table && web_actor(subject) == 9, "dispatcher supplies the subject and context");
    expect(j_count(params) == 2 && m_eq(j_value(j_first(params)), "12") &&
        m_eq(j_value(j_next(j_first(params))), "4"), "ordered path parameters");
    return 17;
}

fn check_dispatch(table, method, path, subject, expected) {
    let before = permission_calls;
    let code = expected;
    if code < 0 { code = -code; }
    else { code = 200; }
    expect(web_route_status(table, method, path, subject) == code, "route visibility matches access");
    expect(permission_calls == before, "checking a route has no effects");
    expect(web_dispatch_route(table, method, path, subject, table) == expected, "dispatch result");
    expect(permission_calls == before + (code == 200), "only an authorized request invokes its callback");
    return 1;
}

fn permission_cases() {
    let cb = native_callback(permission_callback);
    let table = web_permissions("read write share");
    expect(table && !web_permissions("read read"), "reject duplicate scope names");
    expect(web_protect(table, "GET", "/", "public", "", cb), "declare public root");
    expect(web_protect(table, "GET HEAD", "/lists/:id/items/:id", "login", "read", cb), "declare dynamic route");
    expect(web_protect(table, "PATCH", "/lists/:id/items/:id", "login", "read write", cb), "additional method");
    expect(web_protect(table, "GET", "/lists/mine", "browser", "", cb), "literal beside numeric id");
    expect(web_protect(table, "GET", "/tokens/:key", "admin-browser", "share", cb), "opaque key");
    expect(web_protect(table, "POST", "/sync", "admin", "", cb), "role only");
    expect(!web_protect(table, "GET", "/bad", "", "", cb), "explicit guard required");
    expect(!web_protect(table, "GET", "/bad", "admn", "", cb), "invalid guard");
    expect(!web_protect(table, "GET", "/bad", "login", "raed", cb), "invalid scope");
    expect(!web_protect(table, "GET", "/bad", "login", " ", cb), "blank scope");
    expect(!web_protect(table, "GET", "/bad", "public", "read", cb), "no public scoped rule");
    expect(!web_protect(table, "GET", "/bad", "login", "", 0), "missing callback");
    expect(!web_protect(table, "GET", "/bad/:all", "login", "", cb), "invalid parameter");
    expect(!web_protect(table, "GET GET", "/bad", "login", "", cb), "duplicate method");
    expect(!web_protect(table, "GET *", "/bad", "login", "", cb), "unknown method");
    expect(!web_protect(table, "GET", "/tokens/abc", "public", "", cb), "do not shadow key");
    expect(!web_protect(table, "GET", "/lists/:key", "public", "", cb), "do not shadow literal");
    expect(!web_protect(table, "GET", "/lists/1", "public", "", cb), "do not shadow ID");
    expect(!web_protect(table, "DELETE GET", "/lists/:id/items/:id", "public", "", cb), "atomic registration");
    let item = "/lists/12/items/4";
    let key = web_subject(table, 9, 0, 1, 1, "read write share");
    let admin = web_subject(table, 9, 1, 0, 1, "share");
    let user = web_subject(table, 9, 1, 0, 0, "read share");
    check_dispatch(table, "GET", "/", 0, 7);
    check_dispatch(table, "GET", "/bad", key, -404);
    check_dispatch(table, "GET", item, 0, -401);
    check_dispatch(table, "GET", item, web_subject(table, 0, 1, 0, 1, "read"), -401);
    check_dispatch(table, "GET", item, web_subject(table, 9, 1, 0, 1, "read other"), -403);
    check_dispatch(table, "GET", item, web_subject(web_permissions("write read"), 9, 1, 0, 1, "write"), -403);
    check_dispatch(table, "GET", item, user, 17);
    check_dispatch(table, "HEAD", item, user, 7);
    check_dispatch(table, "PATCH", item, user, -403);
    check_dispatch(table, "PATCH", item, web_subject(table, 9, 1, 0, 1, "write"), -403);
    check_dispatch(table, "PATCH", item, key, 7);
    check_dispatch(table, "DELETE", item, key, -405);
    check_dispatch(table, "GET", "/lists/mine", key, -403);
    check_dispatch(table, "GET", "/lists/mine", user, 7);
    check_dispatch(table, "GET", "/tokens/ab_C-d", admin, 7);
    check_dispatch(table, "GET", "/tokens/ab_C-d", key, -403);
    check_dispatch(table, "GET", "/tokens/ab_C-d", user, -403);
    check_dispatch(table, "GET", "/tokens/ab_C-d", web_subject(table, 9, 1, 1, 1, "share"), -403);
    check_dispatch(table, "POST", "/sync", key, 7);
    check_dispatch(table, "POST", "/sync", user, -403);
    let bad = j_first(j_split("0 01 -1 a 1.0 . .. :id %31 9223372036854775808", 32));
    while bad {
        check_dispatch(table, "GET", m_cat("/lists/", m_cat(j_value(bad), "/items/4")), key, -404);
        bad = j_next(bad);
    }
    check_dispatch(table, "GET", "/lists//items/4", key, -404);
    check_dispatch(table, "GET", "/lists/12/items/4/", key, -404);
    check_dispatch(table, "GET", "/lists/12/items/4/edit", key, -404);
    expect(web_require_acl(3, 5, 3, 5, 2, 1, 2), "editor inherits view");
    expect(!web_require_acl(3, 5, 3, 5, 1, 2, 2), "viewer cannot edit");
    expect(!web_require_acl(3, 5, 3, 4, 2, 2, 2), "membership for another list");
    expect(!web_require_acl(3, 5, 4, 5, 2, 2, 2), "membership for another user");
    expect(!web_require_acl(3, 5, 3, 5, 3, 1, 2), "undeclared role");
    return 1;
}
