import "../auth/policy.flex";

fn oauth_start(registered, code, s256, challenge, local_resource) {
    return registered && code && s256 && challenge && local_resource;
}

// Only the embedding application can opt older registrations into rotation.
fn oauth_refresh_allowed(registered, configured, allow_refresh, legacy) {
    return registered && ((!configured && legacy == 1) || (configured && allow_refresh == 1));
}

fn oauth_refresh_deadline(allowed, now, rotating, previous, lifetime) {
    if !allowed { return 0; }
    if !rotating { return auth_deadline(now, lifetime); }
    if !auth_live(now, previous) { return 0; }
    return previous;
}

// 0 = closed, 1 = awaiting consent, 2 = code issued. The consumed flag is
// terminal both after denial and after a successful code exchange.
fn oauth_phase(live, consumed, issued, local_resource) {
    if !live || consumed || !local_resource { return 0; }
    if issued { return 2; }
    return 1;
}

// A browser may submit a consent decision only from the session to which
// the current one-time form was issued. A new login as the same user differs.
fn oauth_consent_bound(phase, actor, owner, same_session, csrf_ok, registered) {
    return phase == 1 && auth_owner(actor, owner) && same_session && csrf_ok && registered;
}

// A grant must still refer to a real user at the configured resource.
fn oauth_active_grant(owner, account_exists, local_resource, revoked) {
    return !revoked && local_resource && owner > 0 && account_exists;
}

fn oauth_exchange(phase, active, owner, grant_owner, client_ok, grant_client_ok, redirect_ok, resource_ok, pkce_ok) {
    if phase != 2 || !active || !auth_owner(owner, grant_owner) { return 0; }
    return client_ok && grant_client_ok && redirect_ok && resource_ok && pkce_ok;
}

// 0 rejects without changing the grant, 1 rotates, -1 revokes on replay.
// Check the binding before deciding whether reuse can revoke this grant.
fn oauth_refresh(live, refresh, active, client_ok, specified, resource_ok, used) {
    if !live || !refresh || !active || !client_ok { return 0; }
    if specified && !resource_ok { return 0; }
    if used { return -1; }
    return 1;
}

fn oauth_bearer(live, access, active) {
    return live && access && active;
}

fn oauth_revoke(active, same_client) {
    return active && same_client;
}

// 0 rejects without changing state, 1 consumes a denial, 2 issues a code.
// Reject ambiguous or unrecognized decisions before the application writes.
fn oauth_decision(bound, allow, deny) {
    if !bound || (!!allow == !!deny) { return 0; }
    if deny { return 1; }
    return 2;
}

fn oauth_redirect_transport(https, http, loopback) {
    return https || (http && loopback);
}

fn oauth_valid_port(port) { return port >= 1 && port <= 65535; }
