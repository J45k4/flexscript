// WebAuthn with anonymous attestation, user presence and a single origin.
// The caller owns challenge consumption, credential storage, and the atomic
// counter update. libfido2 performs signature verification.
import "challenges.flex";
import "../encoding/base64.flex";
import "../json/tree.flex";

global auth_fido = 0;

fn auth_fido_fn(name) {
    let f = ffi_symbol(auth_fido, name);
    m_assert(f, "Missing libfido2 function");
    return f;
}

fn auth_passkeys_init() {
    if auth_fido { return 1; }
    if !auth_crypto_init() { return 0; }
    auth_fido = ffi_open("libfido2.so.1");
    if !auth_fido || !ffi_symbol(auth_fido, "fido_cred_set_attobj") || !ffi_symbol(auth_fido, "cbor_load") {
        auth_fido = 0;
        return 0;
    }
    ffi_call(auth_fido_fn("fido_init"), 0, 0, 0, 0, 0, 0);
    return 1;
}

// Returns the original signed client bytes or zero. The optional error
// word distinguishes invalid credential, encoding, binding and cross-origin.
fn auth_passkey_client(credential, expected, kind, origin, error) {
    if error { store64(error, 1); }
    if !m_len(expected) || !m_len(origin) || (!m_eq(kind, "webauthn.create") && !m_eq(kind, "webauthn.get")) { return 0; }
    let id = j_string(credential, "id");
    if !m_eq(j_string(credential, "type"), "public-key") || !m_len(id) || m_len(id) > 1366 || !m_eq(id, j_string(credential, "rawId")) || !enc_base64url_decode(id) {
        return 0;
    }
    if error { store64(error, 2); }
    let response = j_get(credential, "response");
    let encoded = j_string(response, "clientDataJSON");
    let bytes = enc_base64url_decode(encoded);
    if !bytes || enc_base64url_size(encoded) != m_len(bytes) || !enc_utf8(bytes) { return 0; }
    let client = j_parse(bytes);
    let cross = j_get(client, "crossOrigin");
    let foreign = cross && (j_kind(cross) != 5 || j_value(cross));
    if !auth_client_ok(m_eq(j_string(client, "type"), kind), auth_secure_equal(j_string(client, "challenge"), expected), m_eq(j_string(client, "origin"), origin), foreign) {
        if error {
            store64(error, 3);
            if foreign { store64(error, 4); }
        }
        return 0;
    }
    if error { store64(error, 0); }
    return bytes;
}

fn auth_fido_free(name, ptr) {
    let out = m_take(8);
    store64(out, ptr);
    ffi_call(auth_fido_fn(name), out, 0, 0, 0, 0, 0);
    return 0;
}

fn auth_rp_matches(raw, domain) {
    let hash = m_take(32);
    if ffi_call_i32(auth_sodium_fn("crypto_hash_sha256"), hash, domain, m_len(domain), 0, 0, 0) { return 0; }
    return !ffi_call_i32(auth_sodium_fn("sodium_memcmp"), raw, hash, 32, 0, 0, 0);
}

fn auth_key_size(alg) {
    if alg == -257 { return 259; }
    if alg == -8 { return 32; }
    return 64;
}

fn auth_credential_details(cred, data, n, id, alg, domain) {
    // Request anonymous attestation. libfido2 parses the
    // authenticator data and COSE key. Preserve the original COSE bytes.
    if ffi_call_i32(auth_fido_fn("fido_cred_set_type"), cred, alg, 0, 0, 0, 0) { return 0; }
    if ffi_call_i32(auth_fido_fn("fido_cred_set_attobj"), cred, data, n, 0, 0, 0) { return 0; }
    if !m_eq(ffi_call(auth_fido_fn("fido_cred_fmt"), cred, 0, 0, 0, 0, 0), "none") { return 0; }
    if ffi_call(auth_fido_fn("fido_cred_pubkey_len"), cred, 0, 0, 0, 0, 0) != auth_key_size(alg) { return 0; }
    let raw = ffi_call(auth_fido_fn("fido_cred_authdata_raw_ptr"), cred, 0, 0, 0, 0, 0);
    let size = ffi_call(auth_fido_fn("fido_cred_authdata_raw_len"), cred, 0, 0, 0, 0, 0);
    let id_size = ffi_call(auth_fido_fn("fido_cred_id_len"), cred, 0, 0, 0, 0, 0);
    if !raw || size <= 55 + id_size || id_size != enc_base64url_size(id) || !auth_rp_matches(raw, domain) { return 0; }
    let flags = load8(raw + 32);
    if !auth_passkey_flags(flags, 1) { return 0; }
    if !auth_secure_equal(enc_base64url(raw + 55, id_size), id) { return 0; }
    let cose = raw + 55 + id_size;
    let left = size - 55 - id_size;
    let info = m_take(24);
    let map = ffi_call(auth_fido_fn("cbor_load"), cose, left, info, 0, 0, 0);
    if !map { return 0; }
    let used = load64(info + 16);
    auth_fido_free("cbor_decref", map);
    if !used || used > left || used > 4096 || (used != left && !(flags & 128)) { return 0; }
    let row = j_object();
    j_add(row, "credential_id", j_text(id));
    j_add(row, "public_key", j_text(enc_base64url(cose, used)));
    j_add(row, "counter", j_number(ffi_call(auth_fido_fn("fido_cred_sigcount"), cred, 0, 0, 0, 0, 0) & 0xffffffff));
    return row;
}

// Call only after validating the matching webauthn.create client data.
fn auth_passkey_enroll(domain, id, encoded) {
    if !auth_fido || !m_len(domain) || !m_len(id) || m_len(id) > 1366 { return 0; }
    let bytes = enc_base64url_decode(encoded);
    if !bytes || !m_len(encoded) { return 0; }
    let row = 0;
    let alg = -7;
    while !row && alg {
        let cred = ffi_call(auth_fido_fn("fido_cred_new"), 0, 0, 0, 0, 0, 0);
        if !cred { return 0; }
        row = auth_credential_details(cred, bytes, enc_base64url_size(encoded), id, alg, domain);
        auth_fido_free("fido_cred_free", cred);
        if alg == -7 { alg = -8; }
        else if alg == -8 { alg = -257; }
        else { alg = 0; }
    }
    return row;
}

// Decode stored WebAuthn COSE keys through libfido2's attested-credential
// parser. The synthetic header only wraps a previously registered public key.
// The assertion itself always uses the authenticator's signed, unmodified bytes.
fn auth_read_public_key(cred, encoded, alg) {
    let size = enc_base64url_size(encoded);
    let cose = enc_base64url_decode(encoded);
    if !cose || !size || size > 4096 { return 0; }
    let raw = m_take(56 + size);
    let i = 0;
    while i < 56 { store8(raw + i, 0); i = i + 1; }
    store8(raw + 32, 65);
    store8(raw + 54, 1);
    m_copy(raw + 56, cose, size);
    if ffi_call_i32(auth_fido_fn("fido_cred_set_type"), cred, alg, 0, 0, 0, 0) { return 0; }
    if ffi_call_i32(auth_fido_fn("fido_cred_set_authdata_raw"), cred, raw, 56 + size, 0, 0, 0) { return 0; }
    let ptr = ffi_call(auth_fido_fn("fido_cred_pubkey_ptr"), cred, 0, 0, 0, 0, 0);
    let len = ffi_call(auth_fido_fn("fido_cred_pubkey_len"), cred, 0, 0, 0, 0, 0);
    if !ptr || len != auth_key_size(alg) { return 0; }
    let prefix = "es256_pk_";
    if alg == -8 { prefix = "eddsa_pk_"; }
    if alg == -257 { prefix = "rs256_pk_"; }
    let key = ffi_call(auth_fido_fn(m_cat(prefix, "new")), 0, 0, 0, 0, 0, 0);
    if !key { return 0; }
    if ffi_call_i32(auth_fido_fn(m_cat(prefix, "from_ptr")), key, ptr, len, 0, 0, 0) {
        auth_fido_free(m_cat(prefix, "free"), key);
        return 0;
    }
    return key;
}

fn auth_verify_signature(assertion, encoded) {
    let alg = -7;
    while alg {
        let cred = ffi_call(auth_fido_fn("fido_cred_new"), 0, 0, 0, 0, 0, 0);
        if !cred { return 0; }
        let key = auth_read_public_key(cred, encoded, alg);
        auth_fido_free("fido_cred_free", cred);
        if key {
            let valid = !ffi_call_i32(auth_fido_fn("fido_assert_verify"), assertion, 0, alg, key, 0, 0);
            if alg == -7 { auth_fido_free("es256_pk_free", key); }
            if alg == -8 { auth_fido_free("eddsa_pk_free", key); }
            if alg == -257 { auth_fido_free("rs256_pk_free", key); }
            return valid;
        }
        if alg == -7 { alg = -8; }
        else if alg == -8 { alg = -257; }
        else { alg = 0; }
    }
    return 0;
}

fn auth_check_assertion(assertion, domain, public_key, expected_handle, previous, client, response) {
    let data = j_string(response, "authenticatorData");
    let signature = j_string(response, "signature");
    let handle = j_string(response, "userHandle");
    if m_len(handle) && !auth_secure_equal(handle, expected_handle) { return 0; }
    let raw = enc_base64url_decode(data);
    let sig = enc_base64url_decode(signature);
    if !raw || enc_base64url_size(data) < 37 || !sig || !enc_base64url_size(signature) { return 0; }
    let flags = load8(raw + 32);
    if !auth_passkey_flags(flags, 0) { return 0; }
    if ffi_call_i32(auth_fido_fn("fido_assert_set_count"), assertion, 1, 0, 0, 0, 0) { return 0; }
    if ffi_call_i32(auth_fido_fn("fido_assert_set_rp"), assertion, domain, 0, 0, 0, 0) { return 0; }
    if ffi_call_i32(auth_fido_fn("fido_assert_set_up"), assertion, 2, 0, 0, 0, 0) { return 0; }
    if ffi_call_i32(auth_fido_fn("fido_assert_set_clientdata"), assertion, client, m_len(client), 0, 0, 0) { return 0; }
    if ffi_call_i32(auth_fido_fn("fido_assert_set_authdata_raw"), assertion, 0, raw, enc_base64url_size(data), 0, 0) { return 0; }
    if ffi_call_i32(auth_fido_fn("fido_assert_set_sig"), assertion, 0, sig, enc_base64url_size(signature), 0, 0) { return 0; }
    if !auth_verify_signature(assertion, public_key) { return 0; }
    let count = ffi_call(auth_fido_fn("fido_assert_sigcount"), assertion, 0, 0, 0, 0, 0) & 0xffffffff;
    if !auth_passkey_counter(previous, count) { return 0; }
    // Reserve zero for failure, including when a device has no counter.
    return count + 1;
}

// Pass the encoded user handle and original verified webauthn.get client
// bytes. Return the new uint32 counter or -1 on failure. Zero is valid.
fn auth_passkey_verify(domain, public_key, expected_handle, previous, client, response) {
    if !auth_fido || !m_len(domain) || !m_len(public_key) || !m_len(expected_handle) || !m_len(client) { return -1; }
    let assertion = ffi_call(auth_fido_fn("fido_assert_new"), 0, 0, 0, 0, 0, 0);
    if !assertion { return -1; }
    let result = auth_check_assertion(assertion, domain, public_key, expected_handle, previous, client, response);
    auth_fido_free("fido_assert_free", assertion);
    return result - 1;
}
