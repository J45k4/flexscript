// Slots hold deadline, lane count, 64-byte key, then one word per lane.
import "policy.flex";

fn auth_rate_check(slot, lane, limit) {
    if !slot || lane < 0 || lane >= load64(slot + 8) { return 0; }
    return auth_rate_allowed(load64(slot + 80 + lane * 8), limit);
}

fn auth_rate_take(slot, lane, limit) {
    if !auth_rate_check(slot, lane, limit) { return 0; }
    let p = slot + 80 + lane * 8;
    store64(p, load64(p) + 1);
    return 1;
}

fn auth_rate_clear(slot, lane) {
    if !slot || lane < 0 || lane >= load64(slot + 8) { return 0; }
    store64(slot + 80 + lane * 8, 0);
    return 1;
}
