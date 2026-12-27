import "server-policy.flex";

// The event loop checks the budget before attempting allocation. Charge
// the full replacement buffer only after the allocator returns a pointer.
// Polling is single threaded, so the count cannot change in between.
fn hs_charge(counter, size, buffer) {
    if buffer <= 0 { return 0; }
    store64(counter, load64(counter) + size);
    return 1;
}

fn http_release(counter, size) {
    let used = load64(counter);
    if size <= 16384 || size > used { return 0; }
    store64(counter, used - size);
    return 1;
}
