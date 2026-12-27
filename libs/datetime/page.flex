fn dt_page_valid(minimum, offset, limit) {
    return minimum > 0 && offset >= 0 && offset <= 1000000 && limit > 0 && limit <= 100000;
}

// Page layout: count, more, skip, limit, followed by (from,to,a,b) records.
fn dt_match_count(page) { return load64(page); }
fn dt_match_more(page) { return load64(page + 8); }
fn dt_match(page, i) {
    if !page || i < 0 || i >= dt_match_count(page) { return 0; }
    return page + 32 + i * 32;
}
fn dt_match_from(match) { return load64(match); }
fn dt_match_to(match) { return load64(match + 8); }
fn dt_match_first(match) { return load64(match + 16); }
fn dt_match_second(match) { return load64(match + 24); }

fn dt_record_match(page, start, end, a, b) {
    let skip = load64(page + 16);
    if skip { store64(page + 16, skip - 1); return 1; }
    let n = dt_match_count(page);
    if n == load64(page + 24) { store64(page + 8, 1); return 0; }
    let row = page + 32 + n * 32;
    store64(row, start); store64(row + 8, end);
    store64(row + 16, a); store64(row + 24, b);
    store64(page, n + 1);
    return 1;
}
