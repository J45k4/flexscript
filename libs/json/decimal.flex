import "tree.flex";

// Keep the error sentinel outside the safe signed JSON integer range.
fn j_invalid_decimal() { return -9007199254740992; }

// Parse the JSON decimal directly, including scientific notation. Round the
// requested fixed-point value once, without an intermediate binary float.
fn j_scaled(text, places) {
    if places < 0 || places > 15 { return j_invalid_decimal(); }
    let length = m_len(text);
    if !length || length > 128 { return j_invalid_decimal(); }
    let negative = load8(text) == 45;
    let i = negative;
    let digits = m_take(length);
    let n = 0;
    let point = -1;
    while i < length && load8(text + i) != 101 && load8(text + i) != 69 {
        let c = load8(text + i);
        if c == 46 && point < 0 { point = n; }
        else if c >= 48 && c <= 57 { store8(digits + n, c - 48); n = n + 1; }
        else { return j_invalid_decimal(); }
        i = i + 1;
    }
    if !n || point == n || point == 0 { return j_invalid_decimal(); }
    if point < 0 { point = n; }
    if i < length {
        i = i + 1;
        let minus = load8(text + i) == 45;
        if minus || load8(text + i) == 43 { i = i + 1; }
        let exponent = m_number(text + i);
        if exponent < 0 || exponent > 324 { return j_invalid_decimal(); }
        if minus { point = point - exponent; } else { point = point + exponent; }
    }
    let end = point + places;
    let value = 0;
    i = 0;
    while i < end {
        let digit = 0;
        if i < n { digit = load8(digits + i); }
        if value > (9007199254740991 - digit) / 10 { return j_invalid_decimal(); }
        value = value * 10 + digit;
        i = i + 1;
    }
    if end >= 0 && end < n && load8(digits + end) >= 5 { value = value + 1; }
    if value > 9007199254740991 { return j_invalid_decimal(); }
    if negative { return -value; }
    return value;
}

fn j_scaled_number(node, places) {
    if j_kind(node) == 1 { return j_scaled(j_signed(j_value(node)), places); }
    if j_kind(node) == 6 { return j_scaled(j_value(node), places); }
    return j_invalid_decimal();
}

fn j_fixed_number(n, places) {
    if places < 0 || places > 15 || n < -9007199254740991 || n > 9007199254740991 { return 0; }
    if !places { return j_number(n); }
    let sign = "";
    if n < 0 { sign = "-"; n = -n; }
    let scale = 1;
    let i = 0;
    while i < places { scale = scale * 10; i = i + 1; }
    let fraction = m_int(n % scale);
    while m_len(fraction) < places { fraction = m_cat("0", fraction); }
    return j_new(6, m_cat(sign, m_cat(m_int(n / scale), m_cat(".", fraction))));
}
