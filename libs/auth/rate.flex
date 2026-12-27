import "../ui/support.flex";
import "counters.flex";

// Fixed windows, 1..16 independent counters per key, no eviction of active
// slots. Saturation denies new keys until at least one deadline expires.
fn auth_rate_table(capacity, lanes) {
    if capacity < 1 || capacity > 65536 || lanes < 1 || lanes > 16 { return 0; }
    let stride = 80 + lanes * 8;
    let table = m_take(16 + capacity * stride);
    store64(table, capacity);
    store64(table + 8, lanes);
    let i = 0;
    while i < capacity { store64(table + 16 + i * stride, 0); i = i + 1; }
    return table;
}

// The caller supplies one monotonic clock and a nonempty canonical key.
// A returned slot is borrowed only until the next lookup.
fn auth_rate_slot(table, key, now, window) {
    if !table || !m_len(key) || m_len(key) > 63 { return 0; }
    let expires = auth_deadline(now, window);
    if !expires { return 0; }
    let lanes = load64(table + 8);
    let free = 0;
    let i = 0;
    while i < load64(table) {
        let slot = table + 16 + i * (80 + lanes * 8);
        if !auth_live(now, load64(slot)) {
            if !free { free = slot; }
        } else if m_eq(slot + 16, key) { return slot; }
        i = i + 1;
    }
    if !free { return 0; }
    store64(free, expires);
    store64(free + 8, lanes);
    m_copy(free + 16, key, m_len(key) + 1);
    i = 0;
    while i < lanes { store64(free + 80 + i * 8, 0); i = i + 1; }
    return free;
}
