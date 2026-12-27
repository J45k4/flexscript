import "auth/policy.flex";

reads nothing;
modifies nothing;
ensures result == old(actor > 0 && actor == owner);
fn check_owner(actor, owner) {
    return auth_owner(actor, owner);
}

reads nothing;
modifies nothing;
ensures result == old(actor > 0 && session && !api_key && (!admin_only || is_admin == 1));
fn check_session(actor, session, api_key, admin_only, is_admin) {
    return auth_session(actor, session, api_key, admin_only, is_admin);
}

reads nothing;
modifies nothing;
ensures result == old(actor > 0 && target > 0 && session && !api_key &&
    (actor == target || (!enrolling && is_admin == 1)));
fn check_passkeys(actor, target, session, api_key, is_admin, enrolling) {
    return auth_passkeys(actor, target, session, api_key, is_admin, enrolling);
}

reads nothing;
modifies nothing;
ensures result == old(0 <= now && now < expires);
fn check_live(now, expires) {
    return auth_live(now, expires);
}

reads nothing;
modifies nothing;
ensures (result != 0) == old(now >= 0 && now < 253402300800000 && lifetime > 0 && lifetime <= 253402300799999 - now);
ensures result == 0 || result == old(now + lifetime);
ensures result == 0 || result > old(now);
ensures result == 0 || result < 253402300800000;
fn check_deadline(now, lifetime) {
    return auth_deadline(now, lifetime);
}

reads nothing;
modifies nothing;
ensures result == old(actor > 0 && session && !api_key && same_origin);
fn check_browser(actor, session, api_key, same_origin) {
    return auth_browser(actor, session, api_key, same_origin);
}

reads nothing;
modifies nothing;
ensures (result == 2) == old(has_header && bearer_ok);
ensures (result == 1) == old(!has_header && cookie_ok);
ensures (result == 0) == old((has_header && !bearer_ok) || (!has_header && !cookie_ok));
fn check_source(has_header, bearer_ok, cookie_ok) {
    return auth_source(has_header, bearer_ok, cookie_ok);
}

reads nothing;
modifies nothing;
ensures result == old(0 <= count && count < limit);
ensures !result || old(count < 9223372036854775807);
ensures !result || old(count + 1 > 0);
fn check_rate_allowed(count, limit) {
    return auth_rate_allowed(count, limit);
}

reads nothing;
modifies nothing;
ensures result == old(flags >= 0 && flags < 256 && (flags & 1) &&
    (!!(flags & 64) == !!creating) && ((flags & 24) != 16));
fn check_passkey_flags(flags, creating) {
    return auth_passkey_flags(flags, creating);
}

reads nothing;
modifies nothing;
ensures result == old(previous >= 0 && previous <= 4294967295 && current >= 0 && current <= 4294967295 &&
    (previous < current || (previous == 0 && current == 0)));
fn check_passkey_counter(previous, current) {
    return auth_passkey_counter(previous, current);
}

reads nothing;
modifies nothing;
ensures result == old(ceremony && challenge && origin && !cross_origin);
fn check_client_ok(ceremony, challenge, origin, cross_origin) {
    return auth_client_ok(ceremony, challenge, origin, cross_origin);
}

// A valid API key cannot satisfy a browser-only route, even for an admin.
reads nothing;
modifies nothing;
ensures result == old(!header && cookie && actor > 0 && (!admin_only || admin == 1));
fn check_browser_route(header, bearer, cookie, actor, admin_only, admin) {
    let source = auth_source(header, bearer, cookie);
    return auth_session(actor, source == 1, source == 2, admin_only, admin);
}
