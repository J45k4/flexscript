// Established libsodium primitives. Call auth_crypto_init at startup.
// Returned strings and bytes have the caller's arena lifetime.
import "../ui/support.flex";
import "../encoding/utf8.flex";

global auth_sodium = 0;

fn auth_crypto_init() {
    if auth_sodium { return 1; }
    auth_sodium = ffi_open("libsodium.so");
    if !auth_sodium { auth_sodium = ffi_open("libsodium.so.26"); }
    if !auth_sodium { auth_sodium = ffi_open("libsodium.so.23"); }
    if !auth_sodium { return 0; }
    if ffi_call_i32(auth_sodium_fn("sodium_init"), 0, 0, 0, 0, 0, 0) < 0 { auth_sodium = 0; return 0; }
    return 1;
}

fn auth_sodium_fn(name) {
    let f = ffi_symbol(auth_sodium, name);
    m_assert(f, "Missing libsodium function");
    return f;
}

fn auth_token() {
    let bytes = m_take(32);
    let text = m_take(44);
    ffi_call(auth_sodium_fn("randombytes_buf"), bytes, 32, 0, 0, 0, 0);
    m_assert(ffi_call(auth_sodium_fn("sodium_bin2base64"), text, 44, bytes, 32, 7, 0) == text, "Cannot encode token");
    return text;
}

fn auth_sha256(data, n) {
    if n < 0 || (!data && n) { return 0; }
    let bytes = m_take(32);
    let digest = m_take(65);
    m_assert(!ffi_call_i32(auth_sodium_fn("crypto_hash_sha256"), bytes, data, n, 0, 0, 0), "Cannot hash token");
    return ffi_call(auth_sodium_fn("sodium_bin2hex"), digest, 65, bytes, 32, 0, 0);
}

fn auth_digest(text) { return auth_sha256(text, m_len(text)); }

fn auth_secure_equal(a, b) {
    return a && b && m_len(a) == m_len(b) && !ffi_call_i32(auth_sodium_fn("sodium_memcmp"), a, b, m_len(a), 0, 0, 0);
}


fn auth_password_valid(password, minimum) {
    if minimum < 1 || !password || m_len(password) > 1024 || !enc_utf8(password) { return 0; }
    let characters = 0;
    let nonblank = 0;
    while load8(password) {
        let c = load8(password);
        if (c & 192) != 128 { characters = characters + 1; }
        if c > 32 { nonblank = 1; }
        password = password + 1;
    }
    return nonblank && characters >= minimum;
}

fn auth_password_hash(password, minimum) {
    if !auth_password_valid(password, minimum) { return 0; }
    let out = m_take(128);
    if ffi_call_i32(auth_sodium_fn("crypto_pwhash_str"), out, password, m_len(password), 2, 67108864, 0) { return 0; }
    return out;
}

// Supply a real dummy hash to keep the missing-account path doing the same
// password verification work. It can never authenticate a missing account.
fn auth_password_matches(hash, password, dummy) {
    if !password || m_len(password) > 1024 { return 0; }
    let present = !!m_len(hash);
    if !present { hash = dummy; }
    if !m_len(hash) { return 0; }
    let ok = !ffi_call_i32(auth_sodium_fn("crypto_pwhash_str_verify"), hash, password, m_len(password), 0, 0, 0);
    return ok && present;
}
