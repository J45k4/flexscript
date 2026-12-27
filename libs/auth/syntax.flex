import "../encoding/alphabet.flex";

// S256 challenges and opaque secrets use unpadded base64url.
// The verifier itself accepts the larger unreserved URI alphabet.
fn auth_credential_length(n, verifier) {
    if verifier { return n >= 43 && n <= 128; }
    return n == 43;
}

fn auth_credential_byte(text, i, verifier) {
    let c = load8(text + i);
    if verifier { return enc_unreserved(c); }
    return enc_base64_value(c) >= 0;
}

// Return the first invalid index, or n if the whole credential is valid.
// The schema extension cannot parse contracts. scripts/verify-web.sh enables
// the //% annotations only for verification. The position is arbitrary.
//% requires n >= 43 && n <= 128;
//% requires readable_bytes(text, n);
//% reads auth_credential_position, bytes(text, n);
//% modifies nothing;
//% ensures result >= 0 && result <= old(n);
//% ensures result == old(n) || !auth_credential_alphabet(load8(text + result), verifier);
//% ensures auth_credential_position < 0 || auth_credential_position >= result || auth_credential_alphabet(load8(text + auth_credential_position), verifier);
fn auth_credential_prefix(text, n, verifier) {
    let i = 0;
    //% invariant i >= 0 && i <= n;
    //% invariant auth_credential_position < 0 || auth_credential_position >= i || auth_credential_alphabet(load8(text + auth_credential_position), verifier);
    //% decreases n - i;
    while i < n {
        if !auth_credential_byte(text, i, verifier) { return i; }
        i = i + 1;
    }
    return i;
}

fn auth_credential_syntax(text, n, verifier) {
    if !auth_credential_length(n, verifier) { return 0; }
    return auth_credential_prefix(text, n, verifier) == n;
}
