import "crypto.flex";
import "policy.flex";
import "syntax.flex";

// 32 bytes encoded as unpadded base64url by auth_token().
fn auth_token_valid(text) { return auth_credential_syntax(text, m_len(text), 0); }

// A zero lifetime explicitly requests a non-expiring API key. Only the
// digest belongs in permanent storage. Session callers use a positive TTL.
fn auth_issue(prefix, now, lifetime) {
    if !prefix || m_len(prefix) > 256 || now < 0 { return 0; }
    let expires = auth_deadline(now, lifetime);
    if lifetime && !expires { return 0; }
    let secret = m_cat(prefix, auth_token());
    let credential = m_take(24);
    store64(credential, secret);
    store64(credential + 8, auth_digest(secret));
    store64(credential + 16, expires);
    return credential;
}
fn auth_secret(credential) { return load64(credential); }
fn auth_hash(credential) { return load64(credential + 8); }
fn auth_expires(credential) { return load64(credential + 16); }

fn auth_bearer(header, prefix) {
    if !header || !prefix { return 0; }
    let n = m_len(prefix);
    if m_len(header) != 7 + n + 43 || !m_eq(m_slice(header, 7), "Bearer ") { return 0; }
    if !m_eq(m_slice(header + 7, n), prefix) || !auth_token_valid(header + 7 + n) { return 0; }
    return header + 7;
}

// Require one exact name. Ambiguous credentials fail closed.
fn auth_cookie(header, name) {
    if !header || !m_len(name) { return ""; }
    let result = 0;
    let n = m_len(name);
    let at = 0;
    while load8(header + at) {
        while load8(header + at) == 32 || load8(header + at) == 9 { at = at + 1; }
        let start = at;
        while load8(header + at) && load8(header + at) != 59 { at = at + 1; }
        let end = at;
        while end > start && (load8(header + end - 1) == 32 || load8(header + end - 1) == 9) { end = end - 1; }
        if end - start > n && load8(header + start + n) == 61 && m_eq(m_slice(header + start, n), name) {
            if result { return ""; }
            result = m_slice(header + start + n + 1, end - start - n - 1);
        }
        if load8(header + at) { at = at + 1; }
    }
    if !result { return ""; }
    return result;
}
