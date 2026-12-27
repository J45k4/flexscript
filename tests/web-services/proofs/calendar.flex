import "datetime/math.flex";

// A signed % 1000 remainder is in [-999,999]. Carrying one negative
// second preserves the instant and yields a nonnegative millisecond.
requires remainder >= -999 && remainder <= 999;
reads nothing;
modifies nothing;
ensures result >= 0 && result < 1000;
fn check_normalized_millis(remainder) {
    let fraction = dt_fraction(remainder);
    let carry = dt_second_carry(remainder);
    assert carry == 0 || carry == -1;
    assert carry * 1000 + fraction == remainder;
    return fraction;
}

// Every signed day remainder maps to exactly one Monday-based weekday.
requires remainder >= -6 && remainder <= 6;
reads nothing;
modifies nothing;
ensures result >= 0 && result < 7;
ensures result == old(remainder + 3) || result == old(remainder + 10) || result == old(remainder - 4);
ensures (result == 0) == old(remainder == -3 || remainder == 4);
fn check_monday_offset(remainder) {
    return dt_weekday(remainder);
}

reads nothing;
modifies nothing;
ensures result == 1;
fn check_floor_seconds(ms) {
    let fraction = ms % 1000;
    let adjustment = dt_second_carry(fraction);
    let whole = ms / 1000;
    let seconds = dt_epoch_seconds(ms);
    assert seconds == whole + adjustment;
    return 1;
}

reads nothing;
modifies nothing;
ensures old(ms % 1000 < 0) || result == old(ms % 1000);
ensures old(ms % 1000 >= 0) || result == old(1000 + ms % 1000);
fn check_floor_fraction(ms) {
    return dt_millis(ms);
}

reads nothing;
modifies nothing;
ensures result == 1;
fn check_week_start(day) {
    let offset = dt_weekday(day % 7);
    let monday = dt_monday(day);
    assert monday == day - offset;
    return 1;
}
