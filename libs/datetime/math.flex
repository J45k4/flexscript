// UTC millisecond timestamps from year 0001 through year 9999.
fn dt_invalid() { return -62135596800001; }
fn dt_valid(ms) { return ms >= -62135596800000 && ms < 253402300800000; }
// Flexscript integer division truncates toward zero. Normalize the signed
// remainder so a negative instant keeps its fraction in the preceding second.
fn dt_second_carry(remainder) { if remainder < 0 { return -1; } return 0; }
fn dt_fraction(remainder) { if remainder < 0 { return 1000 + remainder; } return remainder; }
fn dt_epoch_seconds(ms) { return ms / 1000 + dt_second_carry(ms % 1000); }
fn dt_millis(ms) { return dt_fraction(ms % 1000); }
fn dt_valid_day(day) { return day >= -719162 && day <= 2932896; }
// Unix day zero was Thursday, three days after Monday.
fn dt_weekday(remainder) {
    if remainder < -3 { return remainder + 10; }
    if remainder >= 4 { return remainder - 4; }
    return remainder + 3;
}
fn dt_monday(day) { return day - dt_weekday(day % 7); }
fn dt_later(a, b) { if a > b { return a; } return b; }
fn dt_earlier(a, b) { if a < b { return a; } return b; }

// Inputs may be inverted or empty. Valid intervals are half-open.
fn dt_clip_ms(start, end, from, to) {
    if !dt_valid(from) || !dt_valid(to) { return 0; }
    let left = dt_later(start, from);
    let right = dt_earlier(end, to);
    if left >= right { return 0; }
    return right - left;
}

// Prefer exact wall times, otherwise the smallest forward jump. Ties
// resolve to the earlier occurrence unless a preferred offset matched.
fn dt_prefer_candidate(delta, distance, candidate, nearest) {
    return delta >= 0 && (delta < distance || (delta == distance && candidate < nearest));
}
