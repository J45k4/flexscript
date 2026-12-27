import "auth/syntax.flex";
import "ui/support.flex";
import "datetime/math.flex";

// For each legal length, vary every position through all 256 byte values.
// Adjacent bytes stay valid so a skipped position would be observable.
fn check_credentials(verifier) {
    let alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_";
    if verifier { alphabet = m_cat(alphabet, ".~"); }
    let allowed = m_take(256);
    let text = m_take(130);
    let i = 0;
    while i < 256 { store8(allowed + i, 0); i = i + 1; }
    i = 0;
    while load8(alphabet + i) { store8(allowed + load8(alphabet + i), 1); i = i + 1; }
    i = 0;
    while i < 130 { store8(text + i, 65); i = i + 1; }
    let checks = 0;
    let n = 0;
    while n <= 129 {
        let valid = n == 43 || (verifier && n > 43 && n <= 128);
        m_assert(auth_credential_syntax(text, n, verifier) == valid, "Unexpected credential length");
        i = 0;
        while valid && i < n {
            let c = 0;
            while c < 256 {
                store8(text + i, c);
                m_assert(auth_credential_syntax(text, n, verifier) == load8(allowed + c), "Unexpected credential byte");
                checks = checks + 1;
                c = c + 1;
            }
            store8(text + i, 65);
            i = i + 1;
        }
        n = n + 1;
    }
    return checks;
}

// Use reference counters instead of calendar and length formulas.
fn check_days() {
    let day = -719162;
    let monday = day;
    let weekday = 0;
    while day <= 2932896 {
        m_assert(dt_valid_day(day) && dt_monday(day) == monday, "Monday calculation");
        day = day + 1;
        weekday = weekday + 1;
        if weekday == 7 { monday = day; weekday = 0; }
    }
    return day + 719162;
}

fn check_lengths() {
    let n = 0;
    let length = 0;
    let pos = 0;
    while n <= 6291456 {
        m_assert(enc_base64_length(n) == length && enc_decoded_length(length) == n, "Base64url size");
        if !pos {
            m_assert(enc_decoded_length(length + 1) == -1, "Invalid single trailing digit");
            length = length + 2;
        } else { length = length + 1; }
        pos = pos + 1;
        if pos == 3 { pos = 0; }
        n = n + 1;
    }
    return n;
}

fn main() {
    let cases = check_credentials(0) + check_credentials(1);
    m_print(1, m_cat("Native credential byte cases checked: ", m_cat(m_int(cases), "\n")));
    m_print(1, m_cat("Native calendar days checked: ", m_cat(m_int(check_days()), "\n")));
    m_print(1, m_cat("Native Base64url input sizes checked: ", m_cat(m_int(check_lengths()), "\n")));
    return 0;
}
