// Core runtime primitives for native Flexscript Git: arena allocator, dynamic
// byte buffers, vectors, string/path utilities, and Linux x86-64 syscall I/O.

global g_arena_head = 0;
global g_arena_used = 0;
global g_arena_cap = 0;
global g_envp = 0;
global g_err_msg = 0;

// ---- Error state ----

fn g_set_err(msg) {
    g_err_msg = msg;
    return -1;
}

fn g_clear_err() {
    g_err_msg = 0;
    return 0;
}

fn g_get_err() {
    if !g_err_msg { return "unknown git error"; }
    return g_err_msg;
}

// ---- Low-level memory and integer helpers ----

fn g_memcpy(dst, src, n) {
    let i = 0;
    while i + 8 <= n {
        store64(dst + i, load64(src + i));
        i = i + 8;
    }
    while i < n {
        store8(dst + i, load8(src + i));
        i = i + 1;
    }
    return dst;
}

fn g_memmove(dst, src, n) {
    if dst == src || n <= 0 { return dst; }
    if dst < src || dst >= src + n {
        return g_memcpy(dst, src, n);
    }
    let i = n;
    while i > 0 {
        i = i - 1;
        store8(dst + i, load8(src + i));
    }
    return dst;
}

fn g_memset(dst, val, n) {
    let b = val & 255;
    let w = b * 0x0101010101010101;
    let i = 0;
    while i + 8 <= n {
        store64(dst + i, w);
        i = i + 8;
    }
    while i < n {
        store8(dst + i, b);
        i = i + 1;
    }
    return dst;
}

fn g_memcmp(a, b, n) {
    let i = 0;
    while i < n {
        let x = load8(a + i);
        let y = load8(b + i);
        if x != y { return x - y; }
        i = i + 1;
    }
    return 0;
}

fn g_be16(p) {
    return (load8(p) << 8) | load8(p + 1);
}

fn g_be32(p) {
    return (load8(p) << 24) | (load8(p + 1) << 16) | (load8(p + 2) << 8) | load8(p + 3);
}

fn g_be64(p) {
    let hi = g_be32(p);
    let lo = g_be32(p + 4);
    return (hi << 32) | (lo & 0xffffffff);
}

fn g_le16(p) {
    return load8(p) | (load8(p + 1) << 8);
}

fn g_le32(p) {
    return load8(p) | (load8(p + 1) << 8) | (load8(p + 2) << 16) | (load8(p + 3) << 24);
}

fn g_put_be16(p, v) {
    store8(p, (v >> 8) & 255);
    store8(p + 1, v & 255);
    return 0;
}

fn g_put_be32(p, v) {
    store8(p, (v >> 24) & 255);
    store8(p + 1, (v >> 16) & 255);
    store8(p + 2, (v >> 8) & 255);
    store8(p + 3, v & 255);
    return 0;
}

fn g_put_be64(p, v) {
    g_put_be32(p, (v >> 32) & 0xffffffff);
    g_put_be32(p + 4, v & 0xffffffff);
    return 0;
}

fn g_put_le16(p, v) {
    store8(p, v & 255);
    store8(p + 1, (v >> 8) & 255);
    return 0;
}

fn g_put_le32(p, v) {
    store8(p, v & 255);
    store8(p + 1, (v >> 8) & 255);
    store8(p + 2, (v >> 16) & 255);
    store8(p + 3, (v >> 24) & 255);
    return 0;
}

// ---- Slab Arena Allocator (avoids hitting vm.max_map_count) ----

fn g_alloc(n) {
    if n <= 0 { n = 8; }
    n = ((n + 7) / 8) * 8;
    if !g_arena_head || n > g_arena_cap - g_arena_used {
        let slab = 262144;
        if n + 16 > slab {
            slab = ((n + 16 + 4095) / 4096) * 4096;
        }
        let p = alloc(slab);
        if p <= 0 {
            g_eprint("fatal: out of memory\n");
            syscall(60, 1, 0, 0, 0, 0, 0);
        }
        store64(p, g_arena_head);
        store64(p + 8, slab);
        g_arena_head = p;
        g_arena_cap = slab - 16;
        g_arena_used = 0;
    }
    let out = g_arena_head + 16 + g_arena_used;
    g_arena_used = g_arena_used + n;
    return out;
}

fn g_raw_alloc(n) {
    if n <= 0 { n = 4096; }
    let pages = ((n + 4095) / 4096) * 4096;
    let p = alloc(pages);
    if p <= 0 { return 0; }
    return p;
}

fn g_raw_free(p, n) {
    if p > 0 && n > 0 {
        let pages = ((n + 4095) / 4096) * 4096;
        syscall(11, p, pages, 0, 0, 0, 0);
    }
    return 0;
}

// ---- Dynamic Byte Buffer (mmap-backed, explicitly freeable) ----
// Layout (32 bytes): [0]=data, [8]=len, [16]=cap, [24]=reserved

fn g_buf_new(init_cap) {
    let b = g_alloc(32);
    if init_cap < 4096 { init_cap = 4096; }
    let cap = ((init_cap + 4095) / 4096) * 4096;
    let data = alloc(cap);
    if data <= 0 { return 0; }
    store64(b, data);
    store64(b + 8, 0);
    store64(b + 16, cap);
    store64(b + 24, 0);
    store8(data, 0);
    return b;
}

fn g_buf_free(b) {
    if !b { return 0; }
    let data = load64(b);
    let cap = load64(b + 16);
    if data > 0 && cap > 0 {
        syscall(11, data, cap, 0, 0, 0, 0);
    }
    store64(b, 0);
    store64(b + 8, 0);
    store64(b + 16, 0);
    return 0;
}

fn g_buf_data(b) { return load64(b); }
fn g_buf_len(b) { return load64(b + 8); }

fn g_buf_clear(b) {
    store64(b + 8, 0);
    if load64(b) { store8(load64(b), 0); }
    return 0;
}

fn g_buf_reserve(b, extra) {
    let len = load64(b + 8);
    let cap = load64(b + 16);
    let need = len + extra + 1;
    if need <= cap { return 1; }
    let ncap = cap;
    if ncap < 4096 { ncap = 4096; }
    while ncap < need { ncap = ncap * 2; }
    let ndata = alloc(ncap);
    if ndata <= 0 { return 0; }
    let old = load64(b);
    if old > 0 {
        if len > 0 { g_memcpy(ndata, old, len); }
        syscall(11, old, cap, 0, 0, 0, 0);
    }
    store8(ndata + len, 0);
    store64(b, ndata);
    store64(b + 16, ncap);
    return 1;
}

fn g_buf_push(b, byte) {
    let len = load64(b + 8);
    let cap = load64(b + 16);
    if len + 2 > cap {
        if !g_buf_reserve(b, 1) { return 0; }
    }
    let data = load64(b);
    store8(data + len, byte & 255);
    store8(data + len + 1, 0);
    store64(b + 8, len + 1);
    return 1;
}

fn g_buf_append(b, ptr, n) {
    if n <= 0 { return 1; }
    if !g_buf_reserve(b, n) { return 0; }
    let data = load64(b);
    let len = load64(b + 8);
    g_memcpy(data + len, ptr, n);
    store64(b + 8, len + n);
    store8(data + len + n, 0);
    return 1;
}

fn g_buf_puts(b, s) {
    if !s { return 1; }
    return g_buf_append(b, s, g_strlen(s));
}

fn g_buf_put_u16be(b, v) {
    let tmp = g_alloc(8);
    g_put_be16(tmp, v);
    return g_buf_append(b, tmp, 2);
}

fn g_buf_put_u32be(b, v) {
    let tmp = g_alloc(8);
    g_put_be32(tmp, v);
    return g_buf_append(b, tmp, 4);
}

fn g_buf_put_i64(b, v) {
    return g_buf_puts(b, g_i64_to_str(v));
}

fn g_buf_put_hex20(b, raw20) {
    if !g_buf_reserve(b, 40) { return 0; }
    let hex = "0123456789abcdef";
    let dst = load64(b) + load64(b + 8);
    let i = 0;
    while i < 20 {
        let v = load8(raw20 + i);
        store8(dst + i * 2, load8(hex + ((v >> 4) & 15)));
        store8(dst + i * 2 + 1, load8(hex + (v & 15)));
        i = i + 1;
    }
    store64(b + 8, load64(b + 8) + 40);
    store8(dst + 40, 0);
    return 1;
}

fn g_buf_put_oct6(b, v) {
    if !g_buf_reserve(b, 6) { return 0; }
    let dst = load64(b) + load64(b + 8);
    store8(dst + 0, 48 + ((v >> 15) & 7));
    store8(dst + 1, 48 + ((v >> 12) & 7));
    store8(dst + 2, 48 + ((v >> 9) & 7));
    store8(dst + 3, 48 + ((v >> 6) & 7));
    store8(dst + 4, 48 + ((v >> 3) & 7));
    store8(dst + 5, 48 + (v & 7));
    store64(b + 8, load64(b + 8) + 6);
    store8(dst + 6, 0);
    return 1;
}

fn g_buf_to_str(b) {
    let len = load64(b + 8);
    let s = g_alloc(len + 1);
    if len > 0 { g_memcpy(s, load64(b), len); }
    store8(s + len, 0);
    return s;
}

// ---- Dynamic Word Vector ----
// Layout (32 bytes): [0]=items, [8]=len, [16]=cap (words), [24]=is_mmap (0=arena, 1=mmap)

fn g_vec_new(init_cap) {
    let v = g_alloc(32);
    if init_cap <= 32 {
        let cap = init_cap;
        if cap < 8 { cap = 8; }
        let items = g_alloc(cap * 8);
        store64(v, items);
        store64(v + 8, 0);
        store64(v + 16, cap);
        store64(v + 24, 0);
        return v;
    }
    let bytes = ((init_cap * 8 + 4095) / 4096) * 4096;
    let items = alloc(bytes);
    if items <= 0 { return 0; }
    store64(v, items);
    store64(v + 8, 0);
    store64(v + 16, bytes / 8);
    store64(v + 24, 1);
    return v;
}

fn g_vec_free(v) {
    if !v { return 0; }
    let items = load64(v);
    let cap = load64(v + 16);
    if load64(v + 24) && items > 0 && cap > 0 {
        syscall(11, items, cap * 8, 0, 0, 0, 0);
    }
    store64(v, 0);
    store64(v + 8, 0);
    store64(v + 16, 0);
    store64(v + 24, 0);
    return 0;
}

fn g_vec_len(v) { return load64(v + 8); }
fn g_vec_get(v, i) { return load64(load64(v) + i * 8); }
fn g_vec_set(v, i, val) { store64(load64(v) + i * 8, val); return 0; }

fn g_vec_push(v, val) {
    let len = load64(v + 8);
    let cap = load64(v + 16);
    if len >= cap {
        let ncap = cap * 2;
        if ncap < 32 { ncap = 32; }
        let old = load64(v);
        let old_mm = load64(v + 24);
        if ncap <= 256 && !old_mm {
            let nitems = g_alloc(ncap * 8);
            if old > 0 { g_memcpy(nitems, old, len * 8); }
            store64(v, nitems);
            store64(v + 16, ncap);
        } else {
            let bytes = ((ncap * 8 + 4095) / 4096) * 4096;
            let nitems = alloc(bytes);
            if nitems <= 0 { return 0; }
            if old > 0 {
                g_memcpy(nitems, old, len * 8);
                if old_mm { syscall(11, old, cap * 8, 0, 0, 0, 0); }
            }
            store64(v, nitems);
            store64(v + 16, bytes / 8);
            store64(v + 24, 1);
        }
    }
    store64(load64(v) + len * 8, val);
    store64(v + 8, len + 1);
    return 1;
}

fn g_vec_pop(v) {
    let len = load64(v + 8);
    if len <= 0 { return 0; }
    store64(v + 8, len - 1);
    return load64(load64(v) + (len - 1) * 8);
}

// ---- String & Path Utilities ----

fn g_strlen(s) {
    if !s { return 0; }
    let n = 0;
    while load8(s + n) { n = n + 1; }
    return n;
}

fn g_strcmp(a, b) {
    let i = 0;
    while 1 {
        let x = load8(a + i);
        let y = load8(b + i);
        if x != y || !x { return x - y; }
        i = i + 1;
    }
    return 0;
}

fn g_strncmp(a, b, n) {
    let i = 0;
    while i < n {
        let x = load8(a + i);
        let y = load8(b + i);
        if x != y || !x { return x - y; }
        i = i + 1;
    }
    return 0;
}

fn g_streq(a, b) {
    if !a || !b { return a == b; }
    return g_strcmp(a, b) == 0;
}

fn g_strcaseeq(a, b) {
    if !a || !b { return a == b; }
    let i = 0;
    while 1 {
        let x = load8(a + i);
        let y = load8(b + i);
        if x >= 65 && x <= 90 { x = x + 32; }
        if y >= 65 && y <= 90 { y = y + 32; }
        if x != y || !x { return x == y; }
        i = i + 1;
    }
    return 0;
}

fn g_starts_with(s, prefix) {
    if !s || !prefix { return 0; }
    let i = 0;
    while load8(prefix + i) {
        if load8(s + i) != load8(prefix + i) { return 0; }
        i = i + 1;
    }
    return 1;
}

fn g_ends_with(s, suffix) {
    let sl = g_strlen(s);
    let fl = g_strlen(suffix);
    if fl > sl { return 0; }
    return g_memcmp(s + sl - fl, suffix, fl) == 0;
}

fn g_strchr(s, ch) {
    if !s { return 0; }
    let i = 0;
    while load8(s + i) {
        if load8(s + i) == ch { return s + i; }
        i = i + 1;
    }
    if ch == 0 { return s + i; }
    return 0;
}

fn g_strrchr(s, ch) {
    if !s { return 0; }
    let last = 0;
    let i = 0;
    while load8(s + i) {
        if load8(s + i) == ch { last = s + i; }
        i = i + 1;
    }
    if ch == 0 { return s + i; }
    return last;
}

fn g_strstr(hay, needle) {
    let nlen = g_strlen(needle);
    if !nlen { return hay; }
    let hlen = g_strlen(hay);
    let i = 0;
    while i + nlen <= hlen {
        if g_memcmp(hay + i, needle, nlen) == 0 { return hay + i; }
        i = i + 1;
    }
    return 0;
}

fn g_strdup(s) {
    if !s { return 0; }
    let n = g_strlen(s);
    let p = g_alloc(n + 1);
    g_memcpy(p, s, n);
    store8(p + n, 0);
    return p;
}

fn g_strndup(s, n) {
    let p = g_alloc(n + 1);
    if n > 0 { g_memcpy(p, s, n); }
    store8(p + n, 0);
    return p;
}

fn g_strjoin2(a, b) {
    let na = g_strlen(a);
    let nb = g_strlen(b);
    let p = g_alloc(na + nb + 1);
    if na > 0 { g_memcpy(p, a, na); }
    if nb > 0 { g_memcpy(p + na, b, nb); }
    store8(p + na + nb, 0);
    return p;
}

fn g_strjoin3(a, b, c) {
    let na = g_strlen(a);
    let nb = g_strlen(b);
    let nc = g_strlen(c);
    let p = g_alloc(na + nb + nc + 1);
    if na > 0 { g_memcpy(p, a, na); }
    if nb > 0 { g_memcpy(p + na, b, nb); }
    if nc > 0 { g_memcpy(p + na + nb, c, nc); }
    store8(p + na + nb + nc, 0);
    return p;
}

fn g_path_join(a, b) {
    let na = g_strlen(a);
    let nb = g_strlen(b);
    if !na { return g_strdup(b); }
    if !nb { return g_strdup(a); }
    if load8(a + na - 1) == 47 {
        if load8(b) == 47 { return g_strjoin2(a, b + 1); }
        return g_strjoin2(a, b);
    }
    if load8(b) == 47 { return g_strjoin2(a, b); }
    return g_strjoin3(a, "/", b);
}

fn g_path_dirname(path) {
    let n = g_strlen(path);
    while n > 1 && load8(path + n - 1) == 47 { n = n - 1; }
    let i = n - 1;
    while i >= 0 && load8(path + i) != 47 { i = i - 1; }
    if i < 0 { return "."; }
    if i == 0 { return "/"; }
    return g_strndup(path, i);
}

fn g_path_basename(path) {
    let n = g_strlen(path);
    while n > 1 && load8(path + n - 1) == 47 { n = n - 1; }
    let i = n - 1;
    while i >= 0 && load8(path + i) != 47 { i = i - 1; }
    return g_strndup(path + i + 1, n - i - 1);
}

fn g_strip_trailing_slash(path) {
    let n = g_strlen(path);
    while n > 1 && load8(path + n - 1) == 47 { n = n - 1; }
    return g_strndup(path, n);
}

fn g_trim_space(s) {
    let start = 0;
    let end = g_strlen(s);
    while start < end && (load8(s + start) == 32 || load8(s + start) == 9 || load8(s + start) == 10 || load8(s + start) == 13) {
        start = start + 1;
    }
    while end > start && (load8(s + end - 1) == 32 || load8(s + end - 1) == 9 || load8(s + end - 1) == 10 || load8(s + end - 1) == 13) {
        end = end - 1;
    }
    return g_strndup(s + start, end - start);
}

fn g_i64_to_str(v) {
    let p = g_alloc(32);
    if v == 0x8000000000000000 { return "-9223372036854775808"; }
    let neg = 0;
    if v < 0 { neg = 1; v = -v; }
    let i = 31;
    store8(p + i, 0);
    if v == 0 {
        i = i - 1;
        store8(p + i, 48);
    } else {
        while v > 0 {
            i = i - 1;
            store8(p + i, 48 + (v % 10));
            v = v / 10;
        }
    }
    if neg {
        i = i - 1;
        store8(p + i, 45);
    }
    return p + i;
}

fn g_str_to_i64(s) {
    let i = 0;
    let neg = 0;
    if load8(s) == 45 { neg = 1; i = 1; }
    else if load8(s) == 43 { i = 1; }
    let v = 0;
    while load8(s + i) >= 48 && load8(s + i) <= 57 {
        v = v * 10 + (load8(s + i) - 48);
        i = i + 1;
    }
    if neg { return -v; }
    return v;
}

fn g_oct_to_i64(s, n) {
    let i = 0;
    let v = 0;
    while i < n {
        let c = load8(s + i);
        if c < 48 || c > 55 { return -1; }
        v = (v << 3) | (c - 48);
        i = i + 1;
    }
    return v;
}

fn g_i64_to_oct(v, pad) {
    let p = g_alloc(32);
    let i = 31;
    store8(p + i, 0);
    if v == 0 {
        i = i - 1;
        store8(p + i, 48);
    } else {
        while v > 0 {
            i = i - 1;
            store8(p + i, 48 + (v & 7));
            v = v >> 3;
        }
    }
    while 31 - i < pad {
        i = i - 1;
        store8(p + i, 48);
    }
    return p + i;
}

fn g_hex_val(c) {
    if c >= 48 && c <= 57 { return c - 48; }
    if c >= 97 && c <= 102 { return c - 87; }
    if c >= 65 && c <= 70 { return c - 55; }
    return -1;
}

fn g_base64_encode(src, n) {
    let tbl = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
    let out_len = ((n + 2) / 3) * 4;
    let out = g_alloc(out_len + 1);
    let i = 0;
    let j = 0;
    while i < n {
        let a = load8(src + i);
        let b = 0;
        let c = 0;
        let rem = n - i;
        if rem > 1 { b = load8(src + i + 1); }
        if rem > 2 { c = load8(src + i + 2); }
        let triple = (a << 16) | (b << 8) | c;
        store8(out + j, load8(tbl + ((triple >> 18) & 63)));
        store8(out + j + 1, load8(tbl + ((triple >> 12) & 63)));
        if rem > 1 { store8(out + j + 2, load8(tbl + ((triple >> 6) & 63))); }
        else { store8(out + j + 2, 61); }
        if rem > 2 { store8(out + j + 3, load8(tbl + (triple & 63))); }
        else { store8(out + j + 3, 61); }
        i = i + 3;
        j = j + 4;
    }
    store8(out + j, 0);
    return out;
}

// Sort a g_vec of NUL-terminated C strings in ascending memcmp/strcmp order.
fn g_sort_strings_range(items, lo, hi, tmp) {
    if hi - lo <= 1 { return 0; }
    let mid = lo + (hi - lo) / 2;
    g_sort_strings_range(items, lo, mid, tmp);
    g_sort_strings_range(items, mid, hi, tmp);
    let i = lo;
    let j = mid;
    let k = lo;
    while i < mid && j < hi {
        let a = load64(items + i * 8);
        let b = load64(items + j * 8);
        if g_strcmp(a, b) <= 0 {
            store64(tmp + k * 8, a);
            i = i + 1;
        } else {
            store64(tmp + k * 8, b);
            j = j + 1;
        }
        k = k + 1;
    }
    while i < mid {
        store64(tmp + k * 8, load64(items + i * 8));
        i = i + 1;
        k = k + 1;
    }
    while j < hi {
        store64(tmp + k * 8, load64(items + j * 8));
        j = j + 1;
        k = k + 1;
    }
    g_memcpy(items + lo * 8, tmp + lo * 8, (hi - lo) * 8);
    return 0;
}

fn g_vec_sort_strings(v) {
    let n = g_vec_len(v);
    if n <= 1 { return 0; }
    let tmp = g_raw_alloc(n * 8);
    if !tmp { return -1; }
    g_sort_strings_range(load64(v), 0, n, tmp);
    g_raw_free(tmp, n * 8);
    return 0;
}

// ---- Linux x86-64 Syscall I/O Wrappers ----

fn g_write_all(fd, ptr, len) {
    let off = 0;
    while off < len {
        let w = syscall(1, fd, ptr + off, len - off, 0, 0, 0);
        if w == -4 { w = 0; }
        else if w <= 0 { return -1; }
        off = off + w;
    }
    return len;
}

fn g_print(s) {
    return g_write_all(1, s, g_strlen(s));
}

fn g_println(s) {
    g_print(s);
    return g_write_all(1, "\n", 1);
}

fn g_eprint(s) {
    return g_write_all(2, s, g_strlen(s));
}

fn g_eprintln(s) {
    g_eprint(s);
    return g_write_all(2, "\n", 1);
}

fn g_stat(path, st) {
    return syscall(4, path, st, 0, 0, 0, 0);
}

fn g_lstat(path, st) {
    return syscall(6, path, st, 0, 0, 0, 0);
}

fn g_stat_mode(st) {
    return g_le32(st + 24);
}

fn g_stat_size(st) {
    return load64(st + 48);
}

fn g_exists(path) {
    let st = g_alloc(144);
    return g_lstat(path, st) == 0;
}

fn g_is_dir(path) {
    let st = g_alloc(144);
    if g_stat(path, st) != 0 { return 0; }
    return (g_stat_mode(st) & 61440) == 16384;
}

fn g_is_lstat_dir(path) {
    let st = g_alloc(144);
    if g_lstat(path, st) != 0 { return 0; }
    return (g_stat_mode(st) & 61440) == 16384;
}

fn g_is_file(path) {
    let st = g_alloc(144);
    if g_stat(path, st) != 0 { return 0; }
    return (g_stat_mode(st) & 61440) == 32768;
}

fn g_is_symlink(path) {
    let st = g_alloc(144);
    if g_lstat(path, st) != 0 { return 0; }
    return (g_stat_mode(st) & 61440) == 40960;
}

fn g_mkdir(path, mode) {
    let r = syscall(83, path, mode, 0, 0, 0, 0);
    if r == 0 || r == -17 { return 0; }
    return r;
}

fn g_mkdir_p(path, mode) {
    let n = g_strlen(path);
    if !n { return 0; }
    let tmp = g_strdup(path);
    let i = 1;
    while i < n {
        if load8(tmp + i) == 47 {
            store8(tmp + i, 0);
            let r = syscall(83, tmp, mode, 0, 0, 0, 0);
            if r < 0 && r != -17 { return r; }
            store8(tmp + i, 47);
        }
        i = i + 1;
    }
    let r = syscall(83, tmp, mode, 0, 0, 0, 0);
    if r < 0 && r != -17 { return r; }
    return 0;
}

fn g_unlink(path) { return syscall(87, path, 0, 0, 0, 0, 0); }
fn g_rmdir(path) { return syscall(84, path, 0, 0, 0, 0, 0); }
fn g_rename(oldp, newp) { return syscall(82, oldp, newp, 0, 0, 0, 0); }
fn g_symlink(target, linkpath) { return syscall(88, target, linkpath, 0, 0, 0, 0); }
fn g_chmod(path, mode) { return syscall(90, path, mode, 0, 0, 0, 0); }
fn g_chdir(path) { return syscall(80, path, 0, 0, 0, 0, 0); }

fn g_getcwd() {
    let buf = g_alloc(4096);
    if syscall(79, buf, 4096, 0, 0, 0, 0) < 0 { return 0; }
    return buf;
}

fn g_readlink(path) {
    let buf = g_alloc(4096);
    let n = syscall(89, path, buf, 4095, 0, 0, 0);
    if n < 0 { return 0; }
    store8(buf + n, 0);
    return buf;
}

fn g_read_file(path, out_buf) {
    let fd = syscall(2, path, 0, 0, 0, 0, 0);
    if fd < 0 { return fd; }
    let st = g_alloc(144);
    if syscall(5, fd, st, 0, 0, 0, 0) == 0 {
        let sz = load64(st + 48);
        if sz == 0 {
            syscall(3, fd, 0, 0, 0, 0, 0);
            return 0;
        }
        if sz > 0 {
            if !g_buf_reserve(out_buf, sz) {
                syscall(3, fd, 0, 0, 0, 0, 0);
                return -12;
            }
            let base = load64(out_buf) + load64(out_buf + 8);
            let got = 0;
            let ok = 1;
            while got < sz && ok {
                let n = syscall(0, fd, base + got, sz - got, 0, 0, 0);
                if n == -4 { n = 0; }
                else if n < 0 { ok = 0; }
                else if n == 0 { got = sz; }
                else { got = got + n; }
            }
            syscall(3, fd, 0, 0, 0, 0, 0);
            if !ok { return -1; }
            let nlen = load64(out_buf + 8) + got;
            store64(out_buf + 8, nlen);
            store8(load64(out_buf) + nlen, 0);
            return 0;
        }
    }
    let chunk = g_raw_alloc(65536);
    if !chunk {
        syscall(3, fd, 0, 0, 0, 0, 0);
        return -12;
    }
    let ok = 1;
    let done = 0;
    while !done {
        let n = syscall(0, fd, chunk, 65536, 0, 0, 0);
        if n == -4 { n = 0; }
        else if n < 0 { ok = 0; done = 1; }
        else if n == 0 { done = 1; }
        else {
            if !g_buf_append(out_buf, chunk, n) { ok = 0; done = 1; }
        }
    }
    g_raw_free(chunk, 65536);
    syscall(3, fd, 0, 0, 0, 0, 0);
    if !ok { return -1; }
    return 0;
}

fn g_read_fd_all(fd, out_buf) {
    let chunk = g_raw_alloc(65536);
    if !chunk { return -12; }
    let ok = 1;
    let done = 0;
    while !done {
        let n = syscall(0, fd, chunk, 65536, 0, 0, 0);
        if n == -4 { n = 0; }
        else if n < 0 { ok = 0; done = 1; }
        else if n == 0 { done = 1; }
        else {
            if !g_buf_append(out_buf, chunk, n) { ok = 0; done = 1; }
        }
    }
    g_raw_free(chunk, 65536);
    if !ok { return -1; }
    return 0;
}

fn g_write_file(path, ptr, len, mode) {
    // O_WRONLY | O_CREAT | O_TRUNC = 1 | 64 | 512 = 577
    let fd = syscall(2, path, 577, mode, 0, 0, 0);
    if fd < 0 { return fd; }
    let r = 0;
    if len > 0 {
        if g_write_all(fd, ptr, len) < 0 { r = -1; }
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    return r;
}

fn g_write_file_atomic(path, ptr, len, mode) {
    let pid = syscall(39, 0, 0, 0, 0, 0, 0);
    let tmp = g_strjoin3(path, ".tmp.", g_i64_to_str(pid));
    let r = g_write_file(tmp, ptr, len, mode);
    if r < 0 {
        g_unlink(tmp);
        return r;
    }
    let rr = g_rename(tmp, path);
    if rr < 0 {
        g_unlink(tmp);
        return rr;
    }
    return 0;
}

fn g_append_file(path, ptr, len, mode) {
    // O_WRONLY | O_CREAT | O_APPEND = 1 | 64 | 1024 = 1089
    let fd = syscall(2, path, 1089, mode, 0, 0, 0);
    if fd < 0 { return fd; }
    let r = 0;
    if len > 0 {
        if g_write_all(fd, ptr, len) < 0 { r = -1; }
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    return r;
}

// Directory listing via getdents64 (syscall 217).
// Returns a g_vec of entry records (16 bytes each: [0]=name, [8]=d_type), skipping "." and "..".
fn g_listdir(path) {
    // O_RDONLY | O_DIRECTORY = 65536
    let fd = syscall(2, path, 65536, 0, 0, 0, 0);
    if fd < 0 { return 0; }
    let v = g_vec_new(32);
    let buf = g_raw_alloc(32768);
    if !v || !buf {
        if buf { g_raw_free(buf, 32768); }
        syscall(3, fd, 0, 0, 0, 0, 0);
        return 0;
    }
    let done = 0;
    while !done {
        let n = syscall(217, fd, buf, 32768, 0, 0, 0);
        if n <= 0 {
            done = 1;
        } else {
            let off = 0;
            while off < n {
                let reclen = g_le16(buf + off + 16);
                let dtype = load8(buf + off + 18);
                let name = buf + off + 19;
                if !g_streq(name, ".") && !g_streq(name, "..") {
                    let rec = g_alloc(16);
                    store64(rec, g_strdup(name));
                    store64(rec + 8, dtype);
                    g_vec_push(v, rec);
                }
                if reclen <= 0 { off = n; } else { off = off + reclen; }
            }
        }
    }
    g_raw_free(buf, 32768);
    syscall(3, fd, 0, 0, 0, 0, 0);
    return v;
}

// ---- Environment & Clock ----

fn g_env_init(argc, argv) {
    g_envp = argv + (argc + 1) * 8;
    return 0;
}

fn g_getenv(name) {
    if !g_envp || !name { return 0; }
    let nlen = g_strlen(name);
    let i = 0;
    while load64(g_envp + i * 8) {
        let entry = load64(g_envp + i * 8);
        if g_strncmp(entry, name, nlen) == 0 && load8(entry + nlen) == 61 {
            return entry + nlen + 1;
        }
        i = i + 1;
    }
    return 0;
}

fn g_now_sec() {
    let ts = g_alloc(16);
    if syscall(228, 0, ts, 0, 0, 0, 0) < 0 { return 0; }
    return load64(ts);
}
