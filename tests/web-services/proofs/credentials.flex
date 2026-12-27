import "auth/syntax.flex";

// Only the proof reads this position. It is an arbitrary argument of the
// syntax check and an arbitrary entry value for the scanner's own contract.
global auth_credential_position = 0;

reads nothing;
modifies nothing;
ensures result == old(n == 43 || (verifier && n > 43 && n <= 128));
fn check_credential_length(n, verifier) {
    return auth_credential_length(n, verifier);
}

spec fn auth_credential_alphabet(c, verifier) {
    return (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) ||
        c == 45 || c == 95 || (verifier && (c == 46 || c == 126));
}

requires n >= 43 && n <= 128;
requires 0 <= i && i < n;
requires readable_bytes(text, n);
reads bytes(text, n);
modifies nothing;
ensures result == old(auth_credential_alphabet(load8(text + i), verifier));
fn check_credential_byte(text, n, i, verifier) {
    return auth_credential_byte(text, i, verifier);
}

// For any nonnegative length with a readable buffer, acceptance requires
// a legal length and an allowed byte at every in-range position.
requires n >= 0;
requires readable_bytes(text, n);
reads auth_credential_position, bytes(text, n);
modifies auth_credential_position;
ensures result == 0 || result == 1;
ensures !result || old(n == 43 || (verifier && n > 43 && n <= 128));
ensures !result || old(position < 0 || position >= n || auth_credential_alphabet(load8(text + position), verifier));
fn check_credential_syntax(text, n, verifier, position) {
    auth_credential_position = position;
    return auth_credential_syntax(text, n, verifier);
}
