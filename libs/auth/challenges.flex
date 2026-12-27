import "credentials.flex";
import "one-use.flex";

// Bounded one-use challenges. The key must be chosen by the relying party
// and bind a session, invitation or unique anonymous sign-in attempt.
fn auth_challenges(capacity) {
    if capacity < 1 || capacity > 65536 { return 0; }
    let table = m_take(16 + capacity * 120);
    store64(table, capacity); store64(table + 8, 0);
    let i = 0;
    while i < capacity { store64(table + 16 + i * 120, 0); i = i + 1; }
    return table;
}

fn auth_challenge_binding(origin, key) {
    let size = m_cat(m_int(m_len(origin)), ":");
    return auth_digest(m_cat(size, m_cat(origin, key)));
}

fn auth_challenge_take(table, origin, key, now) {
    if !table || !m_len(origin) || !m_len(key) { return 0; }
    let hash = auth_challenge_binding(origin, key);
    let i = 0;
    while i < load64(table) {
        let slot = table + 16 + i * 120;
        if load64(slot) {
            let state = auth_consume_challenge(slot, auth_secure_equal(slot + 8, hash), now);
            if state == 1 { return m_slice(slot + 73, 43); }
            if state < 0 { return 0; }
        }
        i = i + 1;
    }
    return 0;
}

fn auth_challenge_issue(table, origin, key, now, ttl) {
    let expires = auth_deadline(now, ttl);
    if !table || !expires || !m_len(origin) || !m_len(key) { return 0; }
    auth_challenge_take(table, origin, key, now);
    let at = load64(table + 8);
    let slot = table + 16 + at * 120;
    store64(table + 8, (at + 1) % load64(table));
    let challenge = auth_token();
    store64(slot, expires);
    m_copy(slot + 8, auth_challenge_binding(origin, key), 65);
    m_copy(slot + 73, challenge, 44);
    return challenge;
}
