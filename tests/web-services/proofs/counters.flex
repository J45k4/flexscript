import "auth/counters.flex";

// A valid index can change exactly one word. An exhausted or corrupt
// counter is left untouched, and no increment wraps.
requires slot > 0;
requires lanes >= 1 && lanes <= 16;
requires lane >= 0 && lane < lanes;
requires readable_bytes(slot + 8, 8);
requires readable_bytes(slot + 80 + lane * 8, 8);
requires writable_bytes(slot + 80 + lane * 8, 8);
requires load64(slot + 8) == lanes;
reads bytes(slot + 8, 8), bytes(slot + 80 + lane * 8, 8);
modifies bytes(slot + 80 + lane * 8, 8);
ensures result == old(load64(slot + 80 + lane * 8) >= 0 && load64(slot + 80 + lane * 8) < limit);
ensures result || load64(slot + 80 + lane * 8) == old(load64(slot + 80 + lane * 8));
ensures !result || load64(slot + 80 + lane * 8) == old(load64(slot + 80 + lane * 8) + 1);
ensures !result || load64(slot + 80 + lane * 8) > 0;
fn check_rate_take(slot, lanes, lane, limit) {
    return auth_rate_take(slot, lane, limit);
}

requires slot > 0;
requires lanes >= 1 && lanes <= 16;
requires lane >= 0 && lane < lanes;
requires readable_bytes(slot + 8, 8);
requires readable_bytes(slot + 80 + lane * 8, 8);
requires writable_bytes(slot + 80 + lane * 8, 8);
requires load64(slot + 8) == lanes;
reads bytes(slot + 8, 8), bytes(slot + 80 + lane * 8, 8);
modifies bytes(slot + 80 + lane * 8, 8);
ensures result == 1;
ensures load64(slot + 80 + lane * 8) == 0;
fn check_rate_clear(slot, lanes, lane) {
    return auth_rate_clear(slot, lane);
}

requires slot > 0;
requires readable_bytes(slot + 8, 8);
requires lane < 0 || lane >= load64(slot + 8);
reads bytes(slot + 8, 8);
modifies nothing;
ensures result == 0;
fn check_invalid_lane(slot, lane, limit) {
    let took = auth_rate_take(slot, lane, limit);
    let cleared = auth_rate_clear(slot, lane);
    return took || cleared;
}
