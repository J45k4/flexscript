// Linux libc calendar conversions. A zone change affects the whole process.
import "../ui/support.flex";
import "../encoding/alphabet.flex";
import "math.flex";

global dt_handle = 0;
fn dt_libc() {
    if !dt_handle { dt_handle = ffi_open("libc.so.6"); }
    return dt_handle;
}

fn dt_pad(n, width) {
    if n < 0 || width < 0 || width > 64 { return ""; }
    let text = m_int(n);
    while m_len(text) < width { text = m_cat("0", text); }
    return text;
}

fn dt_wall_ms() {
    let t = m_take(16);
    m_assert(syscall(228, 0, t, 0, 0, 0, 0) == 0, "Clock unavailable");
    return load64(t) * 1000 + load64(t + 8) / 1000000;
}

fn dt_date_part(ms, format, local) {
    let seconds = m_take(8);
    store64(seconds, dt_epoch_seconds(ms));
    let parts = m_take(64);
    let fn_name = "gmtime_r";
    if local { fn_name = "localtime_r"; }
    if !ffi_call(ffi_symbol(dt_libc(), fn_name), seconds, parts, 0, 0, 0, 0) { return ""; }
    let out = m_take(64);
    if !ffi_call(ffi_symbol(dt_libc(), "strftime"), out, 64, format, parts, 0, 0) { return ""; }
    return out;
}

fn dt_iso(ms) {
    if !dt_valid(ms) { return ""; }
    return m_cat(dt_date_part(ms, "%04Y-%m-%dT%H:%M:%S.", 0), m_cat(dt_pad(dt_millis(ms), 3), "Z"));
}
fn dt_now_iso() { return dt_iso(dt_wall_ms()); }

fn dt_instant(text) {
    let invalid = dt_invalid();
    if !text { return invalid; }
    let size = m_len(text);
    if size < 20 || size > 35 { return invalid; }
    let tm = m_take(64);
    let i = 0;
    while i < 64 { store64(tm + i, 0); i = i + 8; }
    let format = "%Y-%m-%dT%H:%M:%S";
    let tail = ffi_call(ffi_symbol(dt_libc(), "strptime"), text, format, tm, 0, 0, 0);
    if tail != text + 19 { return invalid; }
    // Reject invalid calendar dates that libc would otherwise normalize.
    let s = ffi_call(ffi_symbol(dt_libc(), "timegm"), tm, 0, 0, 0, 0, 0);
    if !m_eq(dt_date_part(s * 1000, "%04Y-%m-%dT%H:%M:%S", 0), m_slice(text, 19)) { return invalid; }
    let ms = s * 1000;
    if load8(tail) == 46 {
        tail = tail + 1;
        let factor = 100;
        while load8(tail) >= 48 && load8(tail) <= 57 {
            ms = ms + (load8(tail) - 48) * factor;
            factor = factor / 10;
            tail = tail + 1;
        }
        if factor == 100 { return invalid; }
    }
    if !dt_valid(ms) { return invalid; }
    if m_eq(tail, "Z") { return ms; }
    if m_len(tail) != 6 || (load8(tail) != 43 && load8(tail) != 45) || load8(tail + 3) != 58 { return invalid; }
    let h = m_number(m_slice(tail + 1, 2));
    let m = m_number(tail + 4);
    if h < 0 || h > 23 || m < 0 || m > 59 { return invalid; }
    let offset = (h * 60 + m) * 60000;
    if load8(tail) == 43 { offset = -offset; }
    if !dt_valid(ms + offset) { return invalid; }
    return ms + offset;
}

fn dt_duration(ms) {
    if ms < 0 { ms = 0; }
    let s = ms / 1000;
    return m_cat(dt_pad(s / 3600, 2), m_cat(":", m_cat(dt_pad(s / 60 % 60, 2), m_cat(":", dt_pad(s % 60, 2)))));
}

fn dt_zone_exists(name) {
    if !m_len(name) || m_len(name) > 120 || load8(name) == 47 { return 0; }
    let i = 0;
    while load8(name + i) {
        let c = load8(name + i);
        if enc_base64_value(c) < 0 && c != 43 && c != 47 { return 0; }
        i = i + 1;
    }
    let fd = syscall(2, m_cat("/usr/share/zoneinfo/", name), 0x80000, 0, 0, 0, 0);
    if fd < 0 { return 0; }
    let header = m_take(8);
    let size = syscall(0, fd, header, 4, 0, 0, 0);
    syscall(3, fd, 0, 0, 0, 0, 0);
    return size == 4 && m_eq(m_slice(header, 4), "TZif");
}

// Process-global. Validate untrusted names with dt_zone_exists before use.
// Restore the original TZ before yielding or servicing another request.
fn dt_set_zone(name) {
    let error = 0;
    if name { error = ffi_call_i32(ffi_symbol(dt_libc(), "setenv"), "TZ", name, 1, 0, 0, 0); }
    else { error = ffi_call_i32(ffi_symbol(dt_libc(), "unsetenv"), "TZ", 0, 0, 0, 0, 0); }
    ffi_call(ffi_symbol(dt_libc(), "tzset"), 0, 0, 0, 0, 0, 0);
    return !error;
}

fn dt_zone_offset(ms) {
    let seconds = m_take(8);
    store64(seconds, dt_epoch_seconds(ms));
    let parts = m_take(64);
    if !ffi_call(ffi_symbol(dt_libc(), "localtime_r"), seconds, parts, 0, 0, 0, 0) { return dt_invalid(); }
    return load64(parts + 40) * 1000;
}

// Resolve a wall-clock reading in the active zone. Prefer the caller's
// offset on a fold and take the nearest later reading across a skipped hour.
fn dt_zoned_instant(target, preferred) {
    if !dt_valid(target) || preferred < -86400000 || preferred > 86400000 { return dt_invalid(); }
    let offset = preferred;
    let nearest = 0;
    let distance = 9223372036854775807;
    let i = 0;
    while i < 4 {
        if i { offset = dt_zone_offset(target + (i - 2) * 129600000); }
        if offset == dt_invalid() { return dt_invalid(); }
        let candidate = target - offset;
        let actual = dt_zone_offset(candidate);
        if actual == dt_invalid() { return dt_invalid(); }
        let delta = actual - offset;
        if dt_prefer_candidate(delta, distance, candidate, nearest) {
            nearest = candidate;
            distance = delta;
        }
        if !delta && !i { i = 4; }
        i = i + 1;
    }
    if distance == 9223372036854775807 || !dt_valid(nearest) { return dt_invalid(); }
    return nearest;
}


fn dt_day_number(date) {
    if m_len(date) != 10 { return dt_invalid(); }
    let value = dt_instant(m_cat(date, "T00:00:00Z"));
    if !dt_valid(value) { return dt_invalid(); }
    return value / 86400000;
}

fn dt_local_day(ms) {
    if !dt_valid(ms) { return dt_invalid(); }
    return dt_day_number(dt_date_part(ms, "%04Y-%m-%d", 1));
}

fn dt_midnight(day) {
    if !dt_valid_day(day) { return dt_invalid(); }
    return dt_zoned_instant(day * 86400000, 0);
}

fn dt_period_from(period) { return load64(period); }
fn dt_period_to(period) { return load64(period + 8); }

// Resolve the two local boundaries independently. A calendar day can
// contain more or fewer than 24 hours. Open periods end at the supplied now.
fn dt_preset(range, now) {
    let today = dt_local_day(now);
    if !dt_valid_day(today) { return 0; }
    let start = dt_midnight(today);
    let end = now;
    if m_eq(range, "yesterday") { end = start; start = dt_midnight(today - 1); }
    else if m_eq(range, "last_14_days") { start = dt_midnight(today - 13); }
    else if m_eq(range, "last_30_days") { start = dt_midnight(today - 29); }
    else if m_eq(range, "this_week") || m_eq(range, "last_week") {
        let monday = dt_monday(today);
        if m_eq(range, "last_week") { end = dt_midnight(monday); monday = monday - 7; }
        start = dt_midnight(monday);
    } else if m_eq(range, "this_month") || m_eq(range, "last_month") || m_eq(range, "this_year") || m_eq(range, "last_year") {
        let format = "%04Y-%m-01";
        if m_eq(range, "this_year") || m_eq(range, "last_year") { format = "%04Y-01-01"; }
        let first = dt_day_number(dt_date_part(now, format, 1));
        if !dt_valid_day(first) { return 0; }
        if m_eq(range, "last_month") || m_eq(range, "last_year") {
            end = dt_midnight(first);
            if !dt_valid_day(first - 1) { return 0; }
            first = dt_day_number(dt_date_part((first - 1) * 86400000, format, 0));
        }
        start = dt_midnight(first);
    } else if !m_eq(range, "today") { return 0; }
    if !dt_valid(start) || !dt_valid(end) || start > end { return 0; }
    let period = m_take(16);
    store64(period, start); store64(period + 8, end);
    return period;
}
