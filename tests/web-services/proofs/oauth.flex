import "oauth/policy.flex";

reads nothing;
modifies nothing;
ensures result == old(registered && code && s256 && challenge && local_resource);
fn check_start(registered, code, s256, challenge, local_resource) {
    return oauth_start(registered, code, s256, challenge, local_resource);
}

reads nothing;
modifies nothing;
ensures result == old(registered && ((configured && allow_refresh == 1) || (!configured && legacy == 1)));
fn check_refresh_allowed(registered, configured, allow_refresh, legacy) {
    return oauth_refresh_allowed(registered, configured, allow_refresh, legacy);
}

reads nothing;
modifies nothing;
ensures !old(allowed) || !old(rotating) || result == 0 || result == old(previous);
ensures !result || old(allowed);
ensures !old(rotating) || (result != 0) == old(allowed && now >= 0 && previous > now);
ensures !old(rotating) || result == 0 || result > old(now);
ensures result == 0 || old(rotating) || result == old(now + lifetime);
fn check_refresh_deadline(allowed, now, rotating, previous, lifetime) {
    let result_value = oauth_refresh_deadline(allowed, now, rotating, previous, lifetime);
    if !allowed { assert !result_value; }
    else if !rotating {
        // The deadline contract covers the full valid and invalid range.
        let expected = auth_deadline(now, lifetime);
        assert result_value == expected;
    }
    return result_value;
}

reads nothing;
modifies nothing;
ensures (result == 0) == old(!live || consumed || !local_resource);
ensures (result == 1) == old(live && !consumed && local_resource && !issued);
ensures (result == 2) == old(live && !consumed && local_resource && issued);
fn check_phase(live, consumed, issued, local_resource) {
    return oauth_phase(live, consumed, issued, local_resource);
}

reads nothing;
modifies nothing;
ensures result == old(phase == 1 && actor > 0 && actor == owner && same_session && csrf_ok && registered);
fn check_consent(phase, actor, owner, same_session, csrf_ok, registered) {
    return oauth_consent_bound(phase, actor, owner, same_session, csrf_ok, registered);
}

reads nothing;
modifies nothing;
ensures result == old(owner > 0 && account_exists && local_resource && !revoked);
fn check_active_grant(owner, account_exists, local_resource, revoked) {
    return oauth_active_grant(owner, account_exists, local_resource, revoked);
}

reads nothing;
modifies nothing;
ensures result == old(phase == 2 && active && owner > 0 && owner == grant_owner &&
    client_ok && grant_client_ok && redirect_ok && resource_ok && pkce_ok);
fn check_exchange(phase, active, owner, grant_owner, client_ok, grant_client_ok, redirect_ok, resource_ok, pkce_ok) {
    return oauth_exchange(phase, active, owner, grant_owner, client_ok, grant_client_ok, redirect_ok, resource_ok, pkce_ok);
}

reads nothing;
modifies nothing;
ensures (result == 0) == old(!live || !refresh || !active || !client_ok || (specified && !resource_ok));
ensures (result == 1) == old(live && refresh && active && client_ok && (!specified || resource_ok) && !used);
ensures (result == -1) == old(live && refresh && active && client_ok && (!specified || resource_ok) && used);
fn check_refresh(live, refresh, active, client_ok, specified, resource_ok, used) {
    return oauth_refresh(live, refresh, active, client_ok, specified, resource_ok, used);
}

reads nothing;
modifies nothing;
ensures result == old(live && access && active);
fn check_bearer(live, access, active) {
    return oauth_bearer(live, access, active);
}

reads nothing;
modifies nothing;
ensures result == old(active && same_client);
fn check_revoke(active, same_client) {
    return oauth_revoke(active, same_client);
}

// Try both operations with all bindings correct. Exactly one is available
// on a live request. Neither is available after denial or redemption.
reads nothing;
modifies nothing;
ensures result == 1;
fn request_lifecycle(live, consumed, issued, local_resource, owner) {
    let phase = oauth_phase(live, consumed, issued, local_resource);
    let consent = oauth_consent_bound(phase, owner, owner, 1, 1, 1);
    let exchange = oauth_exchange(phase, 1, owner, owner, 1, 1, 1, 1, 1);
    assert !(consent && exchange);
    assert (consent || exchange) == (live && !consumed && local_resource && owner > 0);
    if consent {
        let approved = oauth_phase(live, 0, 1, local_resource);
        let again = oauth_consent_bound(approved, owner, owner, 1, 1, 1);
        let redeem = oauth_exchange(approved, 1, owner, owner, 1, 1, 1, 1, 1);
        assert !again && redeem;
    }
    let closed = oauth_phase(live, 1, issued, local_resource);
    let retry_consent = oauth_consent_bound(closed, owner, owner, 1, 1, 1);
    let retry_exchange = oauth_exchange(closed, 1, owner, owner, 1, 1, 1, 1, 1);
    assert !retry_consent && !retry_exchange;
    return 1;
}

reads nothing;
modifies nothing;
ensures (result == 2) == old(bound && allow && !deny);
ensures (result == 1) == old(bound && !allow && deny);
ensures (result == 0) == old(!bound || (!!allow == !!deny));
fn check_decision(bound, allow, deny) {
    return oauth_decision(bound, allow, deny);
}

reads nothing;
modifies nothing;
ensures result == old(https || (http && loopback));
ensures !result || old(https || loopback);
fn check_redirect_transport(https, http, loopback) {
    return oauth_redirect_transport(https, http, loopback);
}

reads nothing;
modifies nothing;
ensures result == old(port > 0 && port < 65536);
fn check_redirect_port(port) {
    return oauth_valid_port(port);
}

reads nothing;
modifies nothing;
ensures result == 1;
fn check_replay_state(owner, exists, local, revoked, live, correct_client, specified, matching_resource) {
    let active = oauth_active_grant(owner, exists, local, revoked);
    let first = oauth_refresh(live, 1, active, correct_client, specified, matching_resource, 0);
    let replay = oauth_refresh(live, 1, active, correct_client, specified, matching_resource, 1);
    assert first == 0 || first == 1;
    assert replay == -first;
    if replay == -1 {
        let closed = oauth_active_grant(owner, exists, local, 1);
        let next_0 = oauth_bearer(live, 1, closed);
        assert !next_0;
        let next_1 = oauth_refresh(live, 1, closed, 1, 0, 1, 0);
        assert !next_1;
        let next_2 = oauth_exchange(2, closed, owner, owner, 1, 1, 1, 1, 1);
        assert !next_2;
    }
    return 1;
}
