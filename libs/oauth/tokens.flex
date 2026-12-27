import "policy.flex";
import "../auth/credentials.flex";
import "../encoding/base64.flex";
import "../json/nodes.flex";

fn oauth_s256(verifier) {
    let n = m_len(verifier);
    if !auth_credential_syntax(verifier, n, 1) { return 0; }
    let bytes = m_take(32);
    if ffi_call_i32(auth_sodium_fn("crypto_hash_sha256"), bytes, verifier, n, 0, 0, 0) { return 0; }
    return enc_base64url(bytes, 32);
}

fn oauth_verify_pkce(challenge, verifier) {
    if !auth_credential_syntax(challenge, m_len(challenge), 0) { return 0; }
    return auth_secure_equal(challenge, oauth_s256(verifier));
}

// A pair is prepared in memory. Persist only the hashes and deadlines,
// in the same transaction that consumes the code or previous refresh.
// Send the JSON response only after committing that transaction.
fn oauth_issue(now, access_prefix, access_ms, refresh_prefix, refresh_ms, allowed, rotating, previous) {
    if access_ms < 1000 || access_ms % 1000 { return 0; }
    let deadline = oauth_refresh_deadline(allowed, now, rotating, previous, refresh_ms);
    if (rotating || allowed) && !deadline { return 0; }
    let access = auth_issue(access_prefix, now, access_ms);
    if !access { return 0; }
    let refresh = 0;
    if deadline {
        refresh = auth_issue(refresh_prefix, now, deadline - now);
        if !refresh { return 0; }
    }
    let pair = m_take(24);
    store64(pair, access);
    store64(pair + 8, refresh);
    store64(pair + 16, access_ms / 1000);
    return pair;
}

fn oauth_access_token(pair) { return load64(pair); }
fn oauth_refresh_token(pair) { return load64(pair + 8); }

fn oauth_token_response(pair, scope) {
    if !pair { return 0; }
    let out = j_object();
    j_add(out, "access_token", j_text(auth_secret(oauth_access_token(pair))));
    j_add(out, "token_type", j_text("Bearer"));
    j_add(out, "expires_in", j_number(load64(pair + 16)));
    let refresh = oauth_refresh_token(pair);
    if refresh { j_add(out, "refresh_token", j_text(auth_secret(refresh))); }
    if scope { j_add(out, "scope", j_text(scope)); }
    return out;
}
