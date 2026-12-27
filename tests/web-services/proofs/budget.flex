import "http/budget.flex";

requires readable_bytes(counter, 8);
requires writable_bytes(counter, 8);
reads bytes(counter, 8);
modifies bytes(counter, 8);
ensures result == old(buffer > 0 && load64(counter) >= 0 && load64(counter) <= budget && size > 16384 && size <= budget - load64(counter));
ensures result || load64(counter) == old(load64(counter));
ensures !result || load64(counter) == old(load64(counter) + size);
fn check_charge(counter, size, budget, buffer) {
    if !http_can_reserve(load64(counter), size, budget) { return 0; }
    return hs_charge(counter, size, buffer);
}

// At most 64 connections with at most a GiB of body and 8192 header
// bytes each. A new replacement leaves at most 63 other reservations.
requires readable_bytes(counter, 8);
requires writable_bytes(counter, 8);
requires load64(counter) >= 0 && load64(counter) <= 63 * 1073750016;
requires size > 16384 && size <= 1073750016;
reads bytes(counter, 8);
modifies bytes(counter, 8);
ensures !result || load64(counter) >= 0;
ensures !result || load64(counter) <= 64 * 1073750016;
fn check_buffer_capacity(counter, size, buffer) {
    return hs_charge(counter, size, buffer);
}

requires readable_bytes(counter, 8);
requires writable_bytes(counter, 8);
reads bytes(counter, 8);
modifies bytes(counter, 8);
ensures result == old(size > 16384 && size <= load64(counter));
ensures result || load64(counter) == old(load64(counter));
ensures !result || (load64(counter) == old(load64(counter) - size) && load64(counter) >= 0);
fn check_release(counter, size) {
    return http_release(counter, size);
}

// A failed allocation cannot touch the counter, even on a full server.
requires buffer <= 0;
reads nothing;
modifies nothing;
ensures result == 0;
fn check_failed_allocation(counter, size, buffer) {
    return hs_charge(counter, size, buffer);
}
