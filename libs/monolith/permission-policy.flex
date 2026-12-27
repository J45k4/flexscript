// Pure permission decisions shared by the router, record filters and proofs.
import "../auth/policy.flex";
import "../mcp/policy.flex";

fn web_require_login(actor) { return actor > 0; }

fn web_require_admin(actor, is_admin) {
    return web_require_login(actor) && is_admin == 1;
}

fn web_require_owner(actor, owner) { return auth_owner(actor, owner); }

// Each resource defines its own ordered roles 1..highest. Zero means no
// membership. Unknown ranks must never inherit an existing role.
fn web_require_role(role, required, highest) {
    return required > 0 && role >= required && role <= highest;
}

fn web_require_acl(actor, resource, member, target, role, required, highest) {
    return web_require_owner(actor, member) && resource > 0 && resource == target &&
        web_require_role(role, required, highest);
}

fn web_require_scope(granted, required) {
    return mcp_allows(granted, required, 0);
}

// Five words per request: issuing table, actor, browser flag, admin flag and
// scope mask. Session and API key pointers never escape the authentication step.
fn web_bind_subject(subject, table, actor, session, api_key, is_admin, granted) {
    store64(subject, table);
    store64(subject + 8, actor);
    store64(subject + 16, auth_session(actor, session, api_key, 0, is_admin));
    store64(subject + 24, is_admin);
    store64(subject + 32, granted);
    return subject;
}

fn web_actor(subject) { if !subject { return 0; } return load64(subject + 8); }
fn web_granted_scopes(subject) { if !subject { return 0; } return load64(subject + 32); }

// Guard 1 is public, 2 login, 3 browser, 4 admin, 5 admin in a browser.
fn web_authorize(guard, required, actor, browser, is_admin, granted) {
    if guard < 1 || guard > 5 || required < 0 { return 403; }
    if guard == 1 {
        if required { return 403; }
        return 200;
    }
    if !web_require_login(actor) { return 401; }
    if (guard == 3 || guard == 5) && browser != 1 { return 403; }
    if guard >= 4 && !web_require_admin(actor, is_admin) { return 403; }
    if granted < 0 || (required && !web_require_scope(granted, required)) { return 403; }
    return 200;
}

// A scope bit is meaningful only with the table that issued it. The rule
// holds the native callback, guard and required scope mask in that order.
fn web_registered_status(table, rule, subject) {
    if !table || !rule { return 403; }
    let browser = 0;
    let admin = 0;
    if subject {
        if load64(subject) != table { return 403; }
        browser = load64(subject + 16);
        admin = load64(subject + 24);
    }
    return web_authorize(load64(rule + 8), load64(rule + 16), web_actor(subject),
        browser, admin, web_granted_scopes(subject));
}

// Only an explicit success may release the registered handler to dispatch.
fn web_permitted_handler(status, handler) {
    if status == 200 && handler > 0 { return handler; }
    if status == 401 { return -401; }
    return -403;
}
