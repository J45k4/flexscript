import "monolith/request-policy.flex";

reads nothing;
modifies nothing;
ensures (result == 200) == old(known && ((reading && !length) ||
    (!reading && same && !cross && (post || (api && rest)))));
ensures (result == 403) == old(!known || (!reading && (cross || !same)));
ensures (result == 400) == old(known && reading && length);
ensures (result == 405) == old(known && !reading && same && !cross && !post && (!api || !rest));
fn check_web_guard(known, reading, length, same, cross, post, api, rest) {
    return web_access_status(known, reading, length, same, cross, post, api, rest);
}

reads nothing;
modifies nothing;
ensures result == old(count >= 0 && count <= 63);
ensures !result || old(count * 16 >= 0 && count * 16 + 16 <= 1024);
fn check_form_capacity(count) {
    return web_field_room(count);
}
