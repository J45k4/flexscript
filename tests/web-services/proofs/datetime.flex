import "datetime/math.flex";

reads nothing;
modifies nothing;
ensures result == old(ms >= -62135596800000 && ms <= 253402300799999);
fn check_utc_ms(ms) {
    let invalid = dt_invalid();
    let accepted = dt_valid(invalid);
    assert !accepted;
    return dt_valid(ms);
}

reads nothing;
modifies nothing;
ensures result == old(day >= -719162 && day <= 2932896);
ensures !result || old(day * 86400000 >= -62135596800000 && day * 86400000 < 253402300800000);
fn check_calendar_day(day) {
    return dt_valid_day(day);
}

reads nothing;
modifies nothing;
ensures result == old(a) || result == old(b);
ensures old(a > b) == 0 || result == old(a);
ensures old(a > b) || result == old(b);
fn check_later(a, b) { return dt_later(a, b); }

reads nothing;
modifies nothing;
ensures result == old(a) || result == old(b);
ensures old(a < b) == 0 || result == old(a);
ensures old(a < b) || result == old(b);
fn check_earlier(a, b) { return dt_earlier(a, b); }

// Separate the four choices of clipping endpoints so each proof
// computes a difference between two known instants.
reads nothing;
modifies nothing;
ensures !old(from < -62135596800000 || from >= 253402300800000 || to < -62135596800000 || to >= 253402300800000) || result == 0;
fn check_invalid_window(start, end, from, to) {
    return dt_clip_ms(start, end, from, to);
}

reads nothing;
modifies nothing;
ensures result == 1;
fn check_width(left, right) {
    let valid = dt_valid(left) && dt_valid(right);
    if valid && left < right {
        let width = right - left;
        assert width > 0 && width <= 315537897599999;
    }
    return 1;
}

reads nothing;
modifies nothing;
ensures result == old(delta >= 0 && (delta < distance || (delta == distance && candidate < nearest)));
ensures !result || old(delta >= 0 && delta <= distance);
fn check_local_candidate(delta, distance, candidate, nearest) {
    return dt_prefer_candidate(delta, distance, candidate, nearest);
}

requires from >= -62135596800000 && from < 253402300800000;
requires to >= -62135596800000 && to < 253402300800000;
requires start > from && end < to;
reads nothing;
modifies nothing;
ensures old(start >= end) || result == old(end - start);
ensures !old(start >= end) || result == 0;
fn check_clip_start_end(start, end, from, to) {
    return dt_clip_ms(start, end, from, to);
}

requires from >= -62135596800000 && from < 253402300800000;
requires to >= -62135596800000 && to < 253402300800000;
requires start > from && end >= to;
reads nothing;
modifies nothing;
ensures old(start >= to) || result == old(to - start);
ensures !old(start >= to) || result == 0;
fn check_clip_start_to(start, end, from, to) {
    return dt_clip_ms(start, end, from, to);
}

requires from >= -62135596800000 && from < 253402300800000;
requires to >= -62135596800000 && to < 253402300800000;
requires start <= from && end < to;
reads nothing;
modifies nothing;
ensures old(from >= end) || result == old(end - from);
ensures !old(from >= end) || result == 0;
fn check_clip_from_end(start, end, from, to) {
    return dt_clip_ms(start, end, from, to);
}

requires from >= -62135596800000 && from < 253402300800000;
requires to >= -62135596800000 && to < 253402300800000;
requires start <= from && end >= to;
reads nothing;
modifies nothing;
ensures old(from >= to) || result == old(to - from);
ensures !old(from >= to) || result == 0;
fn check_clip_from_to(start, end, from, to) {
    return dt_clip_ms(start, end, from, to);
}
