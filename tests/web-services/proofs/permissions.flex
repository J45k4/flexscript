import "monolith/permission-policy.flex";

reads nothing;
modifies nothing;
ensures result == old(actor > 0 && resource > 0 && actor == member && resource == target &&
    required > 0 && required <= role && role <= highest);
fn check_web_acl(actor, resource, member, target, role, required, highest) {
    return web_require_acl(actor, resource, member, target, role, required, highest);
}

reads nothing;
modifies nothing;
ensures result == old(required > 0 && granted >= 0 && (granted & required) == required);
fn check_web_scopes(granted, required) {
    return web_require_scope(granted, required);
}

// The credential decision and all five fields of the record must survive
// construction. No adjacent memory may be touched.
requires subject > 0;
requires writable_bytes(subject, 40);
requires readable_bytes(subject, 40);
reads bytes(subject, 40);
modifies bytes(subject, 40);
ensures result == old(subject);
ensures load64(subject) == old(table);
ensures load64(subject + 8) == old(actor);
ensures load64(subject + 16) == old(actor > 0 && session && !key);
ensures load64(subject + 24) == old(admin);
ensures load64(subject + 32) == old(granted);
fn check_web_subject(subject, table, actor, session, key, admin, granted) {
    return web_bind_subject(subject, table, actor, session, key, admin, granted);
}

// Specify the accepted cases by guard, independently of the ordering of
// the rejection checks. Every other case must return a denial.
spec fn web_policy_permits(guard, required, actor, browser, admin, granted) {
    return (guard == 1 && required == 0) ||
        (actor > 0 && granted >= 0 && required >= 0 && (required & granted) == required &&
        (guard == 2 || (guard == 3 && browser == 1) || (guard == 4 && admin == 1) ||
        (guard == 5 && admin == 1 && browser == 1)));
}

reads nothing;
modifies nothing;
ensures result == 200 || result == 401 || result == 403;
ensures (result == 401) == old(guard >= 2 && guard <= 5 && required >= 0 && actor <= 0);
ensures (result == 200) == old(web_policy_permits(guard, required, actor, browser, admin, granted));
fn check_web_authorize(guard, required, actor, browser, admin, granted) {
    return web_authorize(guard, required, actor, browser, admin, granted);
}

// Prove each direction separately to keep the symbolic memory queries small.
// The rule and subject may alias. Neither region may change during lookup.
requires rule > 0 && subject > 0;
requires readable_bytes(rule, 24);
requires readable_bytes(subject, 40);
reads bytes(rule, 24), bytes(subject, 40);
modifies nothing;
ensures result != 200 || old(table && load64(subject) == table &&
    web_policy_permits(load64(rule + 8), load64(rule + 16), load64(subject + 8),
        load64(subject + 16), load64(subject + 24), load64(subject + 32)));
ensures result == 200 || !old(table && load64(subject) == table &&
    web_policy_permits(load64(rule + 8), load64(rule + 16), load64(subject + 8),
        load64(subject + 16), load64(subject + 24), load64(subject + 32)));
fn check_web_registered(table, rule, subject) {
    return web_registered_status(table, rule, subject);
}

requires rule > 0;
requires readable_bytes(rule, 24);
reads bytes(rule, 24);
modifies nothing;
ensures (result == 200) == old(table && load64(rule + 8) == 1 && load64(rule + 16) == 0);
fn check_web_anonymous(table, rule) {
    return web_registered_status(table, rule, 0);
}

reads nothing;
modifies nothing;
ensures (result > 0) == old(status == 200 && handler > 0);
ensures result == -401 || result == -403 || (result > 0 && result == old(handler));
ensures (result == -401) == old(status == 401);
fn check_web_handler(status, handler) {
    return web_permitted_handler(status, handler);
}

// Check the composition with the SDK's real credential decision. In
// particular, an administrator's API key cannot supply a browser session.
reads nothing;
modifies nothing;
ensures (result == 200) == old(actor > 0 && session && !key && admin == 1);
fn check_web_admin_browser(actor, session, key, admin) {
    return web_authorize(5, 0, actor, auth_session(actor, session, key, 0, admin), admin, 0);
}
