import "datetime/page.flex";

reads nothing;
modifies nothing;
ensures result == old(minimum >= 1 && offset >= 0 && offset < 1000001 && limit >= 1 && limit < 100001);
ensures !result || (old(32 + limit * 32) >= 64 && old(32 + limit * 32) <= 3200032);
fn check_page_limits(minimum, offset, limit) {
    return dt_page_valid(minimum, offset, limit);
}

requires page > 0;
requires readable_bytes(page + 16, 8);
requires writable_bytes(page + 16, 8);
requires load64(page + 16) > 0;
reads bytes(page + 16, 8);
modifies bytes(page + 16, 8);
ensures result == 1;
ensures load64(page + 16) == old(load64(page + 16) - 1);
fn check_page_skip(page, start, end, a, b) {
    return dt_record_match(page, start, end, a, b);
}

// A full page sets the continuation word. No room for another record is
// assumed, and the count, skip and limit must remain untouched.
requires page > 0;
requires readable_bytes(page, 32);
requires writable_bytes(page + 8, 8);
requires !load64(page + 16);
requires load64(page) == load64(page + 24);
reads bytes(page, 32);
modifies bytes(page + 8, 8);
ensures result == 0;
ensures load64(page + 8) == 1;
fn check_page_full(page, start, end, a, b) {
    let ok = dt_record_match(page, start, end, a, b);
    let more = dt_match_more(page);
    assert more;
    return ok;
}

// Only the next record and the count may change.
requires page > 0;
requires n >= 0 && n < 100000;
requires readable_bytes(page, 32);
requires writable_bytes(page, 8);
requires readable_bytes(page + 32 + n * 32, 32);
requires writable_bytes(page + 32 + n * 32, 32);
requires load64(page) == n;
requires !load64(page + 16);
requires n < load64(page + 24);
reads bytes(page, 32), bytes(page + 32 + n * 32, 32);
modifies bytes(page, 8), bytes(page + 32 + n * 32, 32);
ensures result == 1;
ensures load64(page) == old(n + 1);
ensures load64(page + 32 + n * 32) == old(start);
ensures load64(page + 32 + n * 32 + 8) == old(end);
ensures load64(page + 32 + n * 32 + 16) == old(a);
ensures load64(page + 32 + n * 32 + 24) == old(b);
fn check_page_append(page, n, start, end, a, b) {
    return dt_record_match(page, start, end, a, b);
}

requires page > 0;
requires readable_bytes(page, 8);
requires i >= 0 && i < load64(page) && i < 100000;
reads bytes(page, 8);
modifies nothing;
ensures result == old(page + 32 + i * 32);
fn check_page_read(page, i) {
    return dt_match(page, i);
}

requires readable_bytes(row, 32);
reads bytes(row, 32);
modifies nothing;
ensures result == 1;
fn check_match_fields(row) {
    let left = dt_match_from(row);
    let right = dt_match_to(row);
    let first = dt_match_first(row);
    let second = dt_match_second(row);
    assert left == load64(row) && right == load64(row + 8);
    assert first == load64(row + 16) && second == load64(row + 24);
    return 1;
}

requires page > 0;
requires readable_bytes(page, 8);
requires i < 0 || i >= load64(page);
reads bytes(page, 8);
modifies nothing;
ensures result == 0;
fn check_page_bad_index(page, i) {
    return dt_match(page, i);
}
