// Self-contained Flexscript testing assertions, case grouping, and reporting.
// Pure ordinary Flexscript using Linux x86-64 syscalls and zero FFI.

global ft__arena_head = 0;
global ft__arena_used = 0;
global ft__arena_cap = 0;
global ft__ts_buf = 0;

global ft__filter = 0;
global ft__verbose = 0;
global ft__json = 0;
global ft__fail_fast = 0;

global ft__in_case = 0;
global ft__case_name = 0;
global ft__case_start = 0;
global ft__case_fails = 0;
global ft__case_asserts = 0;
global ft__case_skipped = 0;
global ft__case_skip_msg = 0;
global ft__case_first_err = 0;

global ft__passed = 0;
global ft__failed = 0;
global ft__skipped = 0;
global ft__total_asserts = 0;
global ft__failed_asserts = 0;
global ft__suite_start = 0;
global ft__suite_started = 0;

global ft__json_cases_buf = 0;
global ft__json_case_count = 0;

// ---- Internal memory and I/O ----

fn ft__alloc(n) {
    if n <= 0 { n = 8; }
    n = ((n + 7) / 8) * 8;
    if !ft__arena_head || n > ft__arena_cap - ft__arena_used {
        let cap = 65536;
        if cap < n + 16 {
            cap = ((n + 16 + 4095) / 4096) * 4096;
        }
        let block = alloc(cap);
        if block < 0 {
            syscall(1, 2, "ft: memory allocation failed\n", 29, 0, 0, 0);
            syscall(60, 1, 0, 0, 0, 0, 0);
        }
        store64(block, ft__arena_head);
        store64(block + 8, cap);
        ft__arena_head = block;
        ft__arena_cap = cap - 16;
        ft__arena_used = 0;
    }
    let p = ft__arena_head + 16 + ft__arena_used;
    ft__arena_used = ft__arena_used + n;
    return p;
}

fn ft__memcpy(dst, src, n) {
    let i = 0;
    while i < n {
        store8(dst + i, load8(src + i));
        i = i + 1;
    }
    return dst;
}

fn ft__strlen(s) {
    if !s { return 0; }
    let n = 0;
    while load8(s + n) { n = n + 1; }
    return n;
}

fn ft__streq(a, b) {
    if !a || !b { return a == b; }
    let i = 0;
    while load8(a + i) && load8(a + i) == load8(b + i) {
        i = i + 1;
    }
    return load8(a + i) == load8(b + i);
}

fn ft__str_starts(s, pre) {
    if !s || !pre { return 0; }
    let i = 0;
    while load8(pre + i) {
        if load8(s + i) != load8(pre + i) { return 0; }
        i = i + 1;
    }
    return 1;
}

fn ft__str_has(hay, needle) {
    if !hay || !needle { return 0; }
    let n = ft__strlen(hay);
    let m = ft__strlen(needle);
    if m == 0 { return 1; }
    if m > n { return 0; }
    let i = 0;
    while i <= n - m {
        let j = 0;
        let match = 1;
        while j < m && match {
            if load8(hay + i + j) != load8(needle + j) { match = 0; }
            j = j + 1;
        }
        if match { return 1; }
        i = i + 1;
    }
    return 0;
}

fn ft__write_fd(fd, ptr, len) {
    let i = 0;
    while i < len {
        let k = syscall(1, fd, ptr + i, len - i, 0, 0, 0);
        if k == -4 {
        } else if k <= 0 {
            return -1;
        } else {
            i = i + k;
        }
    }
    return len;
}

fn ft__print(s) {
    if !s { return 0; }
    return ft__write_fd(1, s, ft__strlen(s));
}

fn ft__eprint(s) {
    if !s { return 0; }
    return ft__write_fd(2, s, ft__strlen(s));
}

fn ft__out_fd() {
    if ft__json { return 2; }
    return 1;
}

fn ft__now_ms() {
    if !ft__ts_buf {
        ft__ts_buf = ft__alloc(16);
    }
    if syscall(228, 1, ft__ts_buf, 0, 0, 0, 0) < 0 { return 0; }
    return load64(ft__ts_buf) * 1000 + load64(ft__ts_buf + 8) / 1000000;
}

// ---- Dynamic byte buffer ----

fn ft__buf_new() {
    let b = ft__alloc(24);
    store64(b, 0);
    store64(b + 8, 0);
    store64(b + 16, 0);
    return b;
}

fn ft__buf_append(b, ptr, n) {
    if n <= 0 { return b; }
    let size = load64(b + 8);
    let cap = load64(b + 16);
    if size + n + 1 > cap {
        let next = 128;
        while next < size + n + 1 { next = next * 2; }
        let data = ft__alloc(next);
        if size > 0 { ft__memcpy(data, load64(b), size); }
        store64(b, data);
        store64(b + 16, next);
    }
    ft__memcpy(load64(b) + size, ptr, n);
    store64(b + 8, size + n);
    store8(load64(b) + size + n, 0);
    return b;
}

fn ft__buf_byte(b, ch) {
    let p = ft__alloc(1);
    store8(p, ch);
    return ft__buf_append(b, p, 1);
}

fn ft__buf_str(b, s) {
    if !s { return b; }
    return ft__buf_append(b, s, ft__strlen(s));
}

fn ft__buf_data(b) {
    if !load64(b) {
        let data = ft__alloc(1);
        store8(data, 0);
        store64(b, data);
        store64(b + 16, 1);
    }
    return load64(b);
}

fn ft__fmt_int(n) {
    let p = ft__alloc(32);
    let i = 31;
    store8(p + i, 0);
    let neg = n < 0;
    if !neg { n = -n; }
    while n <= -10 {
        i = i - 1;
        store8(p + i, 48 - (n % 10));
        n = n / 10;
    }
    i = i - 1;
    store8(p + i, 48 - n);
    if neg {
        i = i - 1;
        store8(p + i, 45);
    }
    return p + i;
}

fn ft__fmt_hex_byte(b) {
    let digits = "0123456789abcdef";
    let p = ft__alloc(3);
    store8(p, load8(digits + ((b >> 4) & 15)));
    store8(p + 1, load8(digits + (b & 15)));
    store8(p + 2, 0);
    return p;
}

fn ft__fmt_hex64(n) {
    let digits = "0123456789abcdef";
    let p = ft__alloc(19);
    store8(p, 48);
    store8(p + 1, 120);
    let i = 0;
    while i < 16 {
        let shift = 60 - i * 4;
        let nib = (n >> shift) & 15;
        store8(p + 2 + i, load8(digits + nib));
        i = i + 1;
    }
    store8(p + 18, 0);
    return p;
}

fn ft__fmt_word(n) {
    let b = ft__buf_new();
    ft__buf_str(b, ft__fmt_int(n));
    ft__buf_str(b, " (");
    ft__buf_str(b, ft__fmt_hex64(n));
    ft__buf_str(b, ")");
    return ft__buf_data(b);
}

fn ft__buf_json_str(b, s) {
    ft__buf_byte(b, 34);
    if s {
        let i = 0;
        let digits = "0123456789abcdef";
        while load8(s + i) {
            let c = load8(s + i);
            if c == 34 { ft__buf_str(b, "\\\""); }
            else if c == 92 { ft__buf_str(b, "\\\\"); }
            else if c == 10 { ft__buf_str(b, "\\n"); }
            else if c == 13 { ft__buf_str(b, "\\r"); }
            else if c == 9 { ft__buf_str(b, "\\t"); }
            else if c < 32 {
                ft__buf_str(b, "\\u00");
                ft__buf_byte(b, load8(digits + ((c >> 4) & 15)));
                ft__buf_byte(b, load8(digits + (c & 15)));
            } else {
                ft__buf_byte(b, c);
            }
            i = i + 1;
        }
    }
    ft__buf_byte(b, 34);
    return b;
}

// ---- Suite lifecycle & configuration ----

fn ft__ensure_init() {
    if !ft__suite_started {
        ft__suite_started = 1;
        ft__suite_start = ft__now_ms();
    }
    if !ft__json_cases_buf {
        ft__json_cases_buf = ft__buf_new();
    }
    return 0;
}

fn ft_init(argc, argv) {
    ft__ensure_init();
    ft__suite_start = ft__now_ms();
    let i = 1;
    while i < argc {
        let arg = load64(argv + i * 8);
        if ft__streq(arg, "--verbose") || ft__streq(arg, "-v") {
            ft__verbose = 1;
        } else if ft__streq(arg, "--json") {
            ft__json = 1;
        } else if ft__streq(arg, "--fail-fast") || ft__streq(arg, "-x") {
            ft__fail_fast = 1;
        } else if (ft__streq(arg, "--filter") || ft__streq(arg, "-f")) && i + 1 < argc {
            i = i + 1;
            ft__filter = load64(argv + i * 8);
        } else if ft__str_starts(arg, "--filter=") {
            ft__filter = arg + 9;
        }
        i = i + 1;
    }
    return 0;
}

fn ft_set_filter(s) { ft__filter = s; return 0; }
fn ft_set_verbose(v) { ft__verbose = v; return 0; }
fn ft_set_json(v) { ft__json = v; return 0; }
fn ft_set_fail_fast(v) { ft__fail_fast = v; return 0; }

fn ft_should_run(name) {
    if !ft__filter || !load8(ft__filter) { return 1; }
    return ft__str_has(name, ft__filter);
}

fn ft_case(name) {
    ft__ensure_init();
    if ft__in_case { ft_end(); }
    if !ft_should_run(name) { return 0; }
    ft__in_case = 1;
    ft__case_name = name;
    ft__case_start = ft__now_ms();
    ft__case_fails = 0;
    ft__case_asserts = 0;
    ft__case_skipped = 0;
    ft__case_skip_msg = 0;
    ft__case_first_err = 0;
    return 1;
}

fn ft_skip(reason) {
    if ft__in_case {
        ft__case_skipped = 1;
        ft__case_skip_msg = reason;
    }
    return 0;
}

fn ft_end() {
    if !ft__in_case { return 0; }
    ft__ensure_init();
    let elapsed = ft__now_ms() - ft__case_start;
    if elapsed < 0 { elapsed = 0; }
    let status = "pass";
    if ft__case_fails > 0 {
        ft__failed = ft__failed + 1;
        status = "fail";
    } else if ft__case_skipped {
        ft__skipped = ft__skipped + 1;
        status = "skip";
    } else {
        ft__passed = ft__passed + 1;
    }

    if ft__json {
        if ft__json_case_count > 0 {
            ft__buf_byte(ft__json_cases_buf, 44);
        }
        ft__json_case_count = ft__json_case_count + 1;
        ft__buf_str(ft__json_cases_buf, "{\"name\":");
        ft__buf_json_str(ft__json_cases_buf, ft__case_name);
        ft__buf_str(ft__json_cases_buf, ",\"status\":");
        ft__buf_json_str(ft__json_cases_buf, status);
        ft__buf_str(ft__json_cases_buf, ",\"ms\":");
        ft__buf_str(ft__json_cases_buf, ft__fmt_int(elapsed));
        ft__buf_str(ft__json_cases_buf, ",\"assertions\":");
        ft__buf_str(ft__json_cases_buf, ft__fmt_int(ft__case_asserts));
        if ft__case_first_err {
            ft__buf_str(ft__json_cases_buf, ",\"error\":");
            ft__buf_json_str(ft__json_cases_buf, ft__case_first_err);
        } else if ft__case_skipped && ft__case_skip_msg {
            ft__buf_str(ft__json_cases_buf, ",\"reason\":");
            ft__buf_json_str(ft__json_cases_buf, ft__case_skip_msg);
        }
        ft__buf_byte(ft__json_cases_buf, 125);
    } else {
        if ft__case_fails > 0 {
            let b = ft__buf_new();
            ft__buf_str(b, "FAIL ");
            ft__buf_str(b, ft__case_name);
            ft__buf_str(b, " (");
            ft__buf_str(b, ft__fmt_int(elapsed));
            ft__buf_str(b, "ms)\n");
            ft__print(ft__buf_data(b));
        } else if ft__case_skipped && ft__verbose {
            let b = ft__buf_new();
            ft__buf_str(b, "SKIP ");
            ft__buf_str(b, ft__case_name);
            if ft__case_skip_msg {
                ft__buf_str(b, " (");
                ft__buf_str(b, ft__case_skip_msg);
                ft__buf_str(b, ")");
            }
            ft__buf_str(b, "\n");
            ft__print(ft__buf_data(b));
        } else if ft__verbose {
            let b = ft__buf_new();
            ft__buf_str(b, "PASS ");
            ft__buf_str(b, ft__case_name);
            ft__buf_str(b, " (");
            ft__buf_str(b, ft__fmt_int(elapsed));
            ft__buf_str(b, "ms)\n");
            ft__print(ft__buf_data(b));
        }
    }

    ft__in_case = 0;
    return 0;
}

fn ft_case_failed() { return ft__case_fails > 0; }
fn ft_passed() { return ft__passed; }
fn ft_failed() { return ft__failed; }
fn ft_skipped() { return ft__skipped; }
fn ft_assertions() { return ft__total_asserts; }

fn ft_summary() {
    ft__ensure_init();
    if ft__in_case { ft_end(); }
    let elapsed = ft__now_ms() - ft__suite_start;
    if elapsed < 0 { elapsed = 0; }
    let ok = ft__failed == 0 && ft__failed_asserts == 0;

    if ft__json {
        let b = ft__buf_new();
        ft__buf_str(b, "{\"ok\":");
        if ok { ft__buf_str(b, "true"); } else { ft__buf_str(b, "false"); }
        ft__buf_str(b, ",\"passed\":");
        ft__buf_str(b, ft__fmt_int(ft__passed));
        ft__buf_str(b, ",\"failed\":");
        ft__buf_str(b, ft__fmt_int(ft__failed));
        ft__buf_str(b, ",\"skipped\":");
        ft__buf_str(b, ft__fmt_int(ft__skipped));
        ft__buf_str(b, ",\"assertions\":");
        ft__buf_str(b, ft__fmt_int(ft__total_asserts));
        ft__buf_str(b, ",\"ms\":");
        ft__buf_str(b, ft__fmt_int(elapsed));
        ft__buf_str(b, ",\"cases\":[");
        ft__buf_str(b, ft__buf_data(ft__json_cases_buf));
        ft__buf_str(b, "]}\n");
        ft__print(ft__buf_data(b));
    } else {
        let b = ft__buf_new();
        if ok {
            ft__buf_str(b, "ok: ");
            ft__buf_str(b, ft__fmt_int(ft__passed));
            ft__buf_str(b, " passed");
        } else {
            ft__buf_str(b, "FAIL: ");
            ft__buf_str(b, ft__fmt_int(ft__failed));
            ft__buf_str(b, " failed, ");
            ft__buf_str(b, ft__fmt_int(ft__passed));
            ft__buf_str(b, " passed");
        }
        if ft__skipped > 0 {
            ft__buf_str(b, ", ");
            ft__buf_str(b, ft__fmt_int(ft__skipped));
            ft__buf_str(b, " skipped");
        }
        ft__buf_str(b, ", ");
        ft__buf_str(b, ft__fmt_int(ft__total_asserts));
        ft__buf_str(b, " assertions (");
        ft__buf_str(b, ft__fmt_int(elapsed));
        ft__buf_str(b, "ms)\n");
        ft__print(ft__buf_data(b));
    }
    if ok { return 0; }
    return 1;
}

// ---- Failure recording ----

fn ft__record_fail(detail, fatal) {
    ft__ensure_init();
    ft__case_fails = ft__case_fails + 1;
    ft__failed_asserts = ft__failed_asserts + 1;
    if !ft__case_first_err {
        ft__case_first_err = detail;
    }
    let b = ft__buf_new();
    ft__buf_str(b, "  FAIL: ");
    ft__buf_str(b, detail);
    ft__buf_str(b, "\n");
    let line = ft__buf_data(b);
    ft__write_fd(ft__out_fd(), line, ft__strlen(line));
    if fatal || ft__fail_fast {
        ft_summary();
        syscall(60, 1, 0, 0, 0, 0, 0);
    }
    return 1;
}

fn ft__count_assert() {
    ft__total_asserts = ft__total_asserts + 1;
    ft__case_asserts = ft__case_asserts + 1;
    return 0;
}

// ---- Assertions ----

fn ft_ok(cond, msg) {
    ft__count_assert();
    if cond { return 0; }
    if !msg { msg = "expected condition to be nonzero"; }
    return ft__record_fail(msg, 0);
}

fn ft_fail(msg) {
    ft__count_assert();
    if !msg { msg = "explicit failure"; }
    return ft__record_fail(msg, 0);
}

fn ft__cmp_detail(msg, label_a, val_a, label_b, val_b) {
    let b = ft__buf_new();
    if msg {
        ft__buf_str(b, msg);
        ft__buf_str(b, ": ");
    }
    ft__buf_str(b, label_a);
    ft__buf_str(b, " ");
    ft__buf_str(b, val_a);
    ft__buf_str(b, ", ");
    ft__buf_str(b, label_b);
    ft__buf_str(b, " ");
    ft__buf_str(b, val_b);
    return ft__buf_data(b);
}

fn ft_eq(actual, expected, msg) {
    ft__count_assert();
    if actual == expected { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "got", ft__fmt_word(actual), "expected", ft__fmt_word(expected)), 0);
}

fn ft_ne(actual, unexpected, msg) {
    ft__count_assert();
    if actual != unexpected { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "got", ft__fmt_word(actual), "unexpected", ft__fmt_word(unexpected)), 0);
}

fn ft_lt(a, b, msg) {
    ft__count_assert();
    if a < b { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "expected", ft__fmt_int(a), "<", ft__fmt_int(b)), 0);
}

fn ft_le(a, b, msg) {
    ft__count_assert();
    if a <= b { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "expected", ft__fmt_int(a), "<=", ft__fmt_int(b)), 0);
}

fn ft_gt(a, b, msg) {
    ft__count_assert();
    if a > b { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "expected", ft__fmt_int(a), ">", ft__fmt_int(b)), 0);
}

fn ft_ge(a, b, msg) {
    ft__count_assert();
    if a >= b { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "expected", ft__fmt_int(a), ">=", ft__fmt_int(b)), 0);
}

fn ft__fmt_quoted_or_null(s) {
    if !s { return "<null>"; }
    let b = ft__buf_new();
    ft__buf_json_str(b, s);
    return ft__buf_data(b);
}

fn ft_str_eq(actual, expected, msg) {
    ft__count_assert();
    if ft__streq(actual, expected) { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "got", ft__fmt_quoted_or_null(actual), "expected", ft__fmt_quoted_or_null(expected)), 0);
}

fn ft_str_ne(actual, unexpected, msg) {
    ft__count_assert();
    if !ft__streq(actual, unexpected) { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "got", ft__fmt_quoted_or_null(actual), "unexpected", ft__fmt_quoted_or_null(unexpected)), 0);
}

fn ft_str_has(haystack, needle, msg) {
    ft__count_assert();
    if ft__str_has(haystack, needle) { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "in", ft__fmt_quoted_or_null(haystack), "missing", ft__fmt_quoted_or_null(needle)), 0);
}

fn ft_str_starts(s, prefix, msg) {
    ft__count_assert();
    if ft__str_starts(s, prefix) { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "got", ft__fmt_quoted_or_null(s), "expected prefix", ft__fmt_quoted_or_null(prefix)), 0);
}

fn ft_bytes_eq(a, b, len, msg) {
    ft__count_assert();
    if len <= 0 { return 0; }
    if !a || !b {
        return ft__record_fail(ft__cmp_detail(msg, "ptr a", ft__fmt_hex64(a), "ptr b", ft__fmt_hex64(b)), 0);
    }
    let i = 0;
    while i < len {
        let ba = load8(a + i);
        let bb = load8(b + i);
        if ba != bb {
            let buf = ft__buf_new();
            if msg {
                ft__buf_str(buf, msg);
                ft__buf_str(buf, ": ");
            }
            ft__buf_str(buf, "byte mismatch at offset ");
            ft__buf_str(buf, ft__fmt_int(i));
            ft__buf_str(buf, ": got 0x");
            ft__buf_str(buf, ft__fmt_hex_byte(ba));
            ft__buf_str(buf, ", expected 0x");
            ft__buf_str(buf, ft__fmt_hex_byte(bb));
            return ft__record_fail(ft__buf_data(buf), 0);
        }
        i = i + 1;
    }
    return 0;
}

// ---- Fatal (require-style) assertions ----

fn ft_assert(cond, msg) {
    ft__count_assert();
    if cond { return 0; }
    if !msg { msg = "assertion failed"; }
    return ft__record_fail(msg, 1);
}

fn ft_require(cond, msg) {
    return ft_assert(cond, msg);
}

fn ft_require_eq(actual, expected, msg) {
    ft__count_assert();
    if actual == expected { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "got", ft__fmt_word(actual), "expected", ft__fmt_word(expected)), 1);
}

fn ft_require_str_eq(actual, expected, msg) {
    ft__count_assert();
    if ft__streq(actual, expected) { return 0; }
    return ft__record_fail(ft__cmp_detail(msg, "got", ft__fmt_quoted_or_null(actual), "expected", ft__fmt_quoted_or_null(expected)), 1);
}
