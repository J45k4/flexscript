// Missing users and unassigned records both decode to zero. They must never
// count as the same authenticated principal.
fn auth_owner(actor, owner) {
    return actor > 0 && actor == owner;
}

// Administrative routes and credential management require a signed-in
// browser, even when an API key belongs to an administrator.
fn auth_session(actor, session, api_key, admin_only, is_admin) {
    if !session || api_key || actor <= 0 { return 0; }
    return !admin_only || is_admin == 1;
}

fn auth_passkeys(actor, target, session, api_key, is_admin, enrolling) {
    if auth_owner(actor, target) { return auth_session(actor, session, api_key, 0, is_admin); }
    return !enrolling && target > 0 && auth_session(actor, session, api_key, 1, is_admin);
}

// The HTTP adapter supplies parsed timestamps, successful lookups and exact
// comparison results. No wall clock, token bytes or database calls here.
fn auth_live(now, expires) {
    return now >= 0 && expires > now;
}

// Do the range check before adding. The largest representable date ends
// one millisecond before 10000-01-01. Zero is never a live credential.
fn auth_deadline(now, lifetime) {
    if now < 0 || lifetime <= 0 || lifetime >= 253402300800000 - now { return 0; }
    return now + lifetime;
}

fn auth_browser(actor, session, api_key, same_origin) {
    return same_origin && auth_session(actor, session, api_key, 0, 0);
}


// An explicit Authorization header always takes precedence over cookies.
// 0 rejects, 1 selects a session, 2 selects a bearer credential.
fn auth_source(has_header, bearer_ok, cookie_ok) {
    if has_header {
        if bearer_ok { return 2; }
        return 0;
    }
    if cookie_ok { return 1; }
    return 0;
}

fn auth_rate_allowed(count, limit) { return count >= 0 && count < limit; }

// Authenticator flags: UP is required, AT is registration only, BS implies BE.
fn auth_passkey_flags(flags, creating) {
    if flags < 0 || flags > 255 || !(flags & 1) { return 0; }
    if (flags & 16) && !(flags & 8) { return 0; }
    if creating { return !!(flags & 64); }
    return !(flags & 64);
}

fn auth_passkey_counter(previous, current) {
    if previous < 0 || current < 0 || current > 0xffffffff { return 0; }
    return (!previous && !current) || current > previous;
}

fn auth_client_ok(ceremony, challenge, origin, cross_origin) {
    return ceremony && challenge && origin && !cross_origin;
}
