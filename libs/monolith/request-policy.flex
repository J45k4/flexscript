// Every method must pass the authority allowlist. Reads have no body.
// Browser mutations must pass both the origin and fetch-site checks.
fn web_access_status(known, reading, length, same, cross, post, api, rest) {
    if !known || (!reading && (!same || cross)) { return 403; }
    if reading {
        if length { return 400; }
        return 200;
    }
    if post || (api && rest) { return 200; }
    return 405;
}

fn web_field_room(count) { return count >= 0 && count < 64; }
