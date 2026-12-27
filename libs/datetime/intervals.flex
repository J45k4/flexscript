// A bounded sweep over sorted [start, end) intervals. Keep original
// order on ties; an opaque word identifies each interval to the caller.
import "../ui/support.flex";
import "math.flex";
import "page.flex";

fn dt_intervals(from, to, capacity) {
    if !dt_valid(from) || !dt_valid(to) || from > to || capacity < 0 || capacity > 500000 { return 0; }
    let set = m_take(32 + capacity * 24);
    store64(set, from); store64(set + 8, to);
    store64(set + 16, capacity); store64(set + 24, 0);
    return set;
}

fn dt_add_interval(set, start, end, tag) {
    if !set || end < start || !dt_valid(start) || !dt_valid(end) { return 0; }
    let from = load64(set);
    let to = load64(set + 8);
    if !dt_clip_ms(start, end, from, to) { return 1; }
    let n = load64(set + 24);
    if n >= load64(set + 16) { return 0; }
    let row = set + 32 + n * 24;
    let left = dt_later(start, from);
    if n && left < load64(row - 24) { return 0; }
    store64(row, left);
    store64(row + 8, dt_earlier(end, to));
    store64(row + 16, tag);
    store64(set + 24, n + 1);
    return 1;
}

fn dt_collect_gaps(set, page, minimum) {
    let covered = load64(set);
    let n = load64(set + 24);
    let i = 0;
    while i < n {
        let row = set + 32 + i * 24;
        let start = load64(row);
        if start - covered >= minimum && !dt_record_match(page, covered, start, 0, 0) { return page; }
        covered = dt_later(covered, load64(row + 8));
        i = i + 1;
    }
    let to = load64(set + 8);
    if to - covered >= minimum { dt_record_match(page, covered, to, 0, 0); }
    return page;
}

// Each surviving pair contributes a result. Stop at the first one beyond
// the page instead of constructing a quadratic set of all possible pairs.
fn dt_collect_overlaps(set, page, minimum) {
    let n = load64(set + 24);
    let active = m_take(n * 8);
    let count = 0;
    let i = 0;
    while i < n {
        let current = set + 32 + i * 24;
        let start = load64(current);
        let end = load64(current + 8);
        if end - start >= minimum {
            let j = 0;
            let keep = 0;
            while j < count {
                let other = load64(active + j * 8);
                let until = dt_earlier(load64(other + 8), end);
                if until - start >= minimum {
                    if !dt_record_match(page, start, until, load64(other + 16), load64(current + 16)) { return page; }
                    store64(active + keep * 8, other);
                    keep = keep + 1;
                }
                j = j + 1;
            }
            store64(active + keep * 8, current);
            count = keep + 1;
        }
        i = i + 1;
    }
    return page;
}

fn dt_interval_page(set, overlaps, minimum, offset, limit) {
    if !set || !dt_page_valid(minimum, offset, limit) { return 0; }
    let page = m_take(32 + limit * 32);
    store64(page, 0); store64(page + 8, 0);
    store64(page + 16, offset); store64(page + 24, limit);
    if overlaps { return dt_collect_overlaps(set, page, minimum); }
    return dt_collect_gaps(set, page, minimum);
}
