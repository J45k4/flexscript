import "../crypto/sha2.flex";
import "../encoding/base64.flex";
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
    let binding = m_cat(size, m_cat(origin, key));
    let hash = m_take(32);
    let digest = m_take(65);
    if !crypto_sha256(binding, m_len(binding), hash) || crypto_hex(hash, 32, digest, 64) != 64 { return 0; }
    store8(digest + 64, 0);
    return digest;
}

fn auth_challenge_consume(table, hash, now) {
    let i = 0;
    while i < load64(table) {
        let slot = table + 16 + i * 120;
        if load64(slot) {
            let state = auth_consume_challenge(slot, crypto_equal(slot + 8, hash, 64), now);
            if state == 1 { return slot + 73; }
            if state < 0 { return 0; }
        }
        i = i + 1;
    }
    return 0;
}

fn auth_challenge_take(table, origin, key, now) {
    if !table || !m_len(origin) || !m_len(key) { return 0; }
    let hash = auth_challenge_binding(origin, key);
    if !hash { return 0; }
    let value = auth_challenge_consume(table, hash, now);
    if !value { return 0; }
    return m_slice(value, 43);
}

fn auth_challenge_issue(table, origin, key, now, ttl) {
    let expires = auth_deadline(now, ttl);
    if !table || !expires || !m_len(origin) || !m_len(key) { return 0; }
    let hash = auth_challenge_binding(origin, key);
    let bytes = m_take(32);
    if !hash || !crypto_random(bytes, 32) { return 0; }
    let challenge = enc_base64url(bytes, 32);
    crypto_wipe(bytes, 32);
    if !challenge { return 0; }
    auth_challenge_consume(table, hash, now);
    let at = load64(table + 8);
    let slot = table + 16 + at * 120;
    store64(table + 8, (at + 1) % load64(table));
    store64(slot, expires);
    m_copy(slot + 8, hash, 65);
    m_copy(slot + 73, challenge, 44);
    return challenge;
}
