// Subprocess execution, filesystem, path, and environment helpers for Flexscript tests.
// Pure ordinary Flexscript using Linux x86-64 syscalls and zero FFI.
// Self-contained and safe to import alongside libs/test.flex or standalone.

global ft__p_arena_head = 0;
global ft__p_arena_used = 0;
global ft__p_arena_cap = 0;
global ft__p_envp = 0;
global ft__p_ts = 0;

// ---- Memory & string primitives ----

fn ft_p_alloc(n) {
    if n <= 0 { n = 8; }
    n = ((n + 7) / 8) * 8;
    if !ft__p_arena_head || n > ft__p_arena_cap - ft__p_arena_used {
        let cap = 1048576;
        if cap < n + 16 {
            cap = ((n + 16 + 4095) / 4096) * 4096;
        }
        let block = alloc(cap);
        if block < 0 {
            syscall(1, 2, "ft_proc: memory allocation failed\n", 34, 0, 0, 0);
            syscall(60, 1, 0, 0, 0, 0, 0);
        }
        store64(block, ft__p_arena_head);
        store64(block + 8, cap);
        ft__p_arena_head = block;
        ft__p_arena_cap = cap - 16;
        ft__p_arena_used = 0;
    }
    let p = ft__p_arena_head + 16 + ft__p_arena_used;
    ft__p_arena_used = ft__p_arena_used + n;
    return p;
}

fn ft_p_zero(p, n) {
    let i = 0;
    while i < n {
        store8(p + i, 0);
        i = i + 1;
    }
    return p;
}

fn ft_p_copy(dst, src, n) {
    let i = 0;
    while i < n {
        store8(dst + i, load8(src + i));
        i = i + 1;
    }
    return dst;
}

fn ft_p_strlen(s) {
    if !s { return 0; }
    let n = 0;
    while load8(s + n) { n = n + 1; }
    return n;
}

fn ft_p_streq(a, b) {
    if !a || !b { return a == b; }
    let i = 0;
    while load8(a + i) && load8(a + i) == load8(b + i) {
        i = i + 1;
    }
    return load8(a + i) == load8(b + i);
}

fn ft_p_strcmp(a, b) {
    if !a && !b { return 0; }
    if !a { return -1; }
    if !b { return 1; }
    let i = 0;
    while load8(a + i) && load8(a + i) == load8(b + i) {
        i = i + 1;
    }
    return load8(a + i) - load8(b + i);
}

fn ft_p_starts(s, pre) {
    if !s || !pre { return 0; }
    let i = 0;
    while load8(pre + i) {
        if load8(s + i) != load8(pre + i) { return 0; }
        i = i + 1;
    }
    return 1;
}

fn ft_p_ends(s, suf) {
    if !s || !suf { return 0; }
    let n = ft_p_strlen(s);
    let m = ft_p_strlen(suf);
    if m > n { return 0; }
    let i = 0;
    while i < m {
        if load8(s + n - m + i) != load8(suf + i) { return 0; }
        i = i + 1;
    }
    return 1;
}

fn ft_p_has(s, needle) {
    if !s || !needle { return 0; }
    let n = ft_p_strlen(s);
    let m = ft_p_strlen(needle);
    if m == 0 { return 1; }
    if m > n { return 0; }
    let i = 0;
    while i <= n - m {
        let j = 0;
        let ok = 1;
        while j < m && ok {
            if load8(s + i + j) != load8(needle + j) { ok = 0; }
            j = j + 1;
        }
        if ok { return 1; }
        i = i + 1;
    }
    return 0;
}

fn ft_p_slice(s, n) {
    if n < 0 { n = 0; }
    let p = ft_p_alloc(n + 1);
    if n > 0 && s { ft_p_copy(p, s, n); }
    store8(p + n, 0);
    return p;
}

fn ft_p_dup(s) {
    if !s { return 0; }
    return ft_p_slice(s, ft_p_strlen(s));
}

fn ft_p_cat(a, b) {
    let na = ft_p_strlen(a);
    let nb = ft_p_strlen(b);
    let p = ft_p_alloc(na + nb + 1);
    if na > 0 { ft_p_copy(p, a, na); }
    if nb > 0 { ft_p_copy(p + na, b, nb); }
    store8(p + na + nb, 0);
    return p;
}

fn ft_p_cat3(a, b, c) {
    return ft_p_cat(ft_p_cat(a, b), c);
}

fn ft_p_int(n) {
    let p = ft_p_alloc(32);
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

fn ft_p_parse_int(s) {
    if !s || !load8(s) { return -1; }
    let i = 0;
    let n = 0;
    while load8(s + i) {
        let c = load8(s + i);
        if c < 48 || c > 57 { return -1; }
        if n > (9223372036854775807 - (c - 48)) / 10 { return -1; }
        n = n * 10 + (c - 48);
        i = i + 1;
    }
    return n;
}

fn ft__p_hex(p, n) {
    let digits = "0123456789abcdef";
    let out = ft_p_alloc(n * 2 + 1);
    let i = 0;
    while i < n {
        let b = load8(p + i);
        store8(out + i * 2, load8(digits + ((b >> 4) & 15)));
        store8(out + i * 2 + 1, load8(digits + (b & 15)));
        i = i + 1;
    }
    store8(out + n * 2, 0);
    return out;
}

// ---- Dynamic byte buffers ----

fn ft_buf_new() {
    let b = ft_p_alloc(24);
    store64(b, 0);
    store64(b + 8, 0);
    store64(b + 16, 0);
    return b;
}

fn ft_buf_append(b, ptr, n) {
    if n <= 0 { return b; }
    let size = load64(b + 8);
    let cap = load64(b + 16);
    if size + n + 1 > cap {
        let next = 128;
        while next < size + n + 1 { next = next * 2; }
        let data = ft_p_alloc(next);
        if size > 0 { ft_p_copy(data, load64(b), size); }
        store64(b, data);
        store64(b + 16, next);
    }
    ft_p_copy(load64(b) + size, ptr, n);
    store64(b + 8, size + n);
    store8(load64(b) + size + n, 0);
    return b;
}

fn ft_buf_byte(b, ch) {
    let p = ft_p_alloc(1);
    store8(p, ch);
    return ft_buf_append(b, p, 1);
}

fn ft_buf_str(b, s) {
    if !s { return b; }
    return ft_buf_append(b, s, ft_p_strlen(s));
}

fn ft_buf_data(b) {
    if !load64(b) {
        let data = ft_p_alloc(1);
        store8(data, 0);
        store64(b, data);
        store64(b + 16, 1);
    }
    return load64(b);
}

fn ft_buf_len(b) {
    return load64(b + 8);
}

fn ft_buf_json_str(b, s) {
    ft_buf_byte(b, 34);
    if s {
        let i = 0;
        let digits = "0123456789abcdef";
        while load8(s + i) {
            let c = load8(s + i);
            if c == 34 { ft_buf_str(b, "\\\""); }
            else if c == 92 { ft_buf_str(b, "\\\\"); }
            else if c == 10 { ft_buf_str(b, "\\n"); }
            else if c == 13 { ft_buf_str(b, "\\r"); }
            else if c == 9 { ft_buf_str(b, "\\t"); }
            else if c < 32 {
                ft_buf_str(b, "\\u00");
                ft_buf_byte(b, load8(digits + ((c >> 4) & 15)));
                ft_buf_byte(b, load8(digits + (c & 15)));
            } else {
                ft_buf_byte(b, c);
            }
            i = i + 1;
        }
    }
    ft_buf_byte(b, 34);
    return b;
}

// ---- Growable vectors ----
// Layout: [data_ptr, len, cap]

fn ft_vec_new() {
    let v = ft_p_alloc(24);
    let cap = 16;
    store64(v, ft_p_alloc(cap * 8));
    store64(v + 8, 0);
    store64(v + 16, cap);
    return v;
}

fn ft_vec_len(v) { return load64(v + 8); }

fn ft_vec_get(v, i) { return load64(load64(v) + i * 8); }

fn ft_vec_set(v, i, item) {
    store64(load64(v) + i * 8, item);
    return 0;
}

fn ft_vec_push(v, item) {
    let n = load64(v + 8);
    let cap = load64(v + 16);
    if n >= cap {
        let next = cap * 2;
        let data = ft_p_alloc(next * 8);
        let i = 0;
        let old = load64(v);
        while i < n {
            store64(data + i * 8, load64(old + i * 8));
            i = i + 1;
        }
        store64(v, data);
        store64(v + 16, next);
    }
    store64(load64(v) + n * 8, item);
    store64(v + 8, n + 1);
    return v;
}

fn ft_vec_sort_strings(v) {
    let n = ft_vec_len(v);
    let i = 1;
    while i < n {
        let key = ft_vec_get(v, i);
        let j = i - 1;
        while j >= 0 && ft_p_strcmp(ft_vec_get(v, j), key) > 0 {
            ft_vec_set(v, j + 1, ft_vec_get(v, j));
            j = j - 1;
        }
        ft_vec_set(v, j + 1, key);
        i = i + 1;
    }
    return 0;
}

// ---- Environment & Paths ----

fn ft__p_ensure_env() {
    if ft__p_envp { return 0; }
    let sz_ptr = ft_p_alloc(8);
    let data = ft_read_file("/proc/self/environ", sz_ptr);
    let v = ft_vec_new();
    if data {
        let len = load64(sz_ptr);
        let i = 0;
        let start = 0;
        while i < len {
            if load8(data + i) == 0 {
                if i > start {
                    ft_vec_push(v, ft_p_slice(data + start, i - start));
                }
                start = i + 1;
            }
            i = i + 1;
        }
        if start < len {
            ft_vec_push(v, ft_p_slice(data + start, len - start));
        }
    }
    let count = ft_vec_len(v);
    let env = ft_p_alloc((count + 1) * 8);
    let i = 0;
    while i < count {
        store64(env + i * 8, ft_vec_get(v, i));
        i = i + 1;
    }
    store64(env + count * 8, 0);
    ft__p_envp = env;
    return 0;
}

fn ft_env_init(argc, argv) {
    if argc >= 0 && argv {
        ft__p_envp = argv + (argc + 1) * 8;
    } else {
        ft__p_ensure_env();
    }
    let action = ft_p_zero(ft_p_alloc(32), 32);
    store64(action, 1);
    syscall(13, 13, action, 0, 8, 0, 0);
    return 0;
}

fn ft_getenv(key) {
    ft__p_ensure_env();
    if !ft__p_envp || !key { return 0; }
    let n = ft_p_strlen(key);
    let i = 0;
    while load64(ft__p_envp + i * 8) {
        let s = load64(ft__p_envp + i * 8);
        if ft_p_starts(s, key) && load8(s + n) == 61 {
            return s + n + 1;
        }
        i = i + 1;
    }
    return 0;
}

fn ft_setenv(key, value) {
    ft__p_ensure_env();
    let v = ft_vec_new();
    let n = ft_p_strlen(key);
    if ft__p_envp {
        let i = 0;
        while load64(ft__p_envp + i * 8) {
            let s = load64(ft__p_envp + i * 8);
            if !(ft_p_starts(s, key) && load8(s + n) == 61) {
                ft_vec_push(v, s);
            }
            i = i + 1;
        }
    }
    if value {
        ft_vec_push(v, ft_p_cat3(key, "=", value));
    }
    let count = ft_vec_len(v);
    let env = ft_p_alloc((count + 1) * 8);
    let i = 0;
    while i < count {
        store64(env + i * 8, ft_vec_get(v, i));
        i = i + 1;
    }
    store64(env + count * 8, 0);
    ft__p_envp = env;
    return 0;
}

fn ft_getcwd() {
    let buf = ft_p_alloc(4096);
    if syscall(79, buf, 4096, 0, 0, 0, 0) <= 0 { return "."; }
    return buf;
}

fn ft_path_join(a, b) {
    if !a || !load8(a) || ft_p_streq(a, ".") { return ft_p_dup(b); }
    if !b || !load8(b) { return ft_p_dup(a); }
    if load8(b) == 47 { return ft_p_dup(b); }
    let na = ft_p_strlen(a);
    if load8(a + na - 1) == 47 {
        return ft_p_cat(a, b);
    }
    return ft_p_cat3(a, "/", b);
}

fn ft_path_dir(path) {
    let i = ft_p_strlen(path) - 1;
    while i >= 0 && load8(path + i) != 47 { i = i - 1; }
    if i < 0 { return "."; }
    if i == 0 { return "/"; }
    return ft_p_slice(path, i);
}

fn ft_path_base(path) {
    let n = ft_p_strlen(path);
    let i = n - 1;
    while i >= 0 && load8(path + i) != 47 { i = i - 1; }
    return ft_p_dup(path + i + 1);
}

fn ft_path_abs(path) {
    if !path || !load8(path) { return ft_getcwd(); }
    if load8(path) == 47 { return ft_p_dup(path); }
    return ft_path_join(ft_getcwd(), path);
}

fn ft_self_exe() {
    let buf = ft_p_alloc(4096);
    let n = syscall(89, "/proc/self/exe", buf, 4095, 0, 0, 0);
    if n <= 0 { return 0; }
    store8(buf + n, 0);
    return buf;
}

fn ft_find_exe(name) {
    if !name { return 0; }
    if ft_p_has(name, "/") { return name; }
    let path = ft_getenv("PATH");
    if !path { path = "/usr/local/bin:/usr/bin:/bin"; }
    let i = 0;
    let start = 0;
    while 1 {
        let ch = load8(path + i);
        if !ch || ch == 58 {
            let part = ft_p_slice(path + start, i - start);
            if !load8(part) { part = "."; }
            let cand = ft_path_join(part, name);
            if syscall(21, cand, 1, 0, 0, 0, 0) == 0 {
                return cand;
            }
            if !ch { return name; }
            start = i + 1;
        }
        i = i + 1;
    }
    return name;
}

// ---- Filesystem ----

fn ft_exists(path) {
    return syscall(21, path, 0, 0, 0, 0, 0) == 0;
}

fn ft_isdir(path) {
    let st = ft_p_alloc(144);
    if syscall(4, path, st, 0, 0, 0, 0) < 0 { return 0; }
    return (load64(st + 24) & 61440) == 16384;
}

fn ft_isreg(path) {
    let st = ft_p_alloc(144);
    if syscall(4, path, st, 0, 0, 0, 0) < 0 { return 0; }
    return (load64(st + 24) & 61440) == 32768;
}

fn ft_islink(path) {
    let st = ft_p_alloc(144);
    if syscall(6, path, st, 0, 0, 0, 0) < 0 { return 0; }
    return (load64(st + 24) & 61440) == 40960;
}

fn ft_mkdir_p(path) {
    if !path || !load8(path) || ft_isdir(path) { return 0; }
    let n = ft_p_strlen(path);
    let i = n - 1;
    while i > 0 && load8(path + i) != 47 { i = i - 1; }
    if i > 0 {
        let r_parent = ft_mkdir_p(ft_p_slice(path, i));
        if r_parent < 0 { return r_parent; }
    }
    let r = syscall(83, path, 448, 0, 0, 0, 0);
    if r == 0 || (r == -17 && ft_isdir(path)) { return 0; }
    return -1;
}

fn ft_temp_dir(prefix) {
    if !prefix { prefix = "flextest-"; }
    let rnd = ft_p_alloc(8);
    if syscall(318, rnd, 8, 0, 0, 0, 0) != 8 { return 0; }
    let base = ft_getenv("TMPDIR");
    if !base || !load8(base) { base = "/tmp"; }
    let path = ft_path_join(base, ft_p_cat(prefix, ft__p_hex(rnd, 8)));
    if syscall(83, path, 448, 0, 0, 0, 0) != 0 { return 0; }
    return path;
}

fn ft_dir_entries(path) {
    let fd = syscall(2, path, 0x90000, 0, 0, 0, 0);
    if fd < 0 { return 0; }
    let v = ft_vec_new();
    let buf = ft_p_alloc(32768);
    let more = 1;
    while more {
        let n = syscall(217, fd, buf, 32768, 0, 0, 0);
        if n <= 0 {
            more = 0;
        } else {
            let i = 0;
            while i < n {
                let reclen = load8(buf + i + 16) | (load8(buf + i + 17) << 8);
                if reclen < 20 || reclen > n - i {
                    i = n;
                    more = 0;
                } else {
                    let name = buf + i + 19;
                    if !ft_p_streq(name, ".") && !ft_p_streq(name, "..") {
                        ft_vec_push(v, ft_p_dup(name));
                    }
                    i = i + reclen;
                }
            }
        }
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    ft_vec_sort_strings(v);
    return v;
}

fn ft_rm_rf(path) {
    if !path || !load8(path) { return 0; }
    let st = ft_p_alloc(144);
    if syscall(6, path, st, 0, 0, 0, 0) < 0 { return 0; }
    let kind = load64(st + 24) & 61440;
    if kind == 16384 {
        let entries = ft_dir_entries(path);
        if entries {
            let i = 0;
            let n = ft_vec_len(entries);
            while i < n {
                ft_rm_rf(ft_path_join(path, ft_vec_get(entries, i)));
                i = i + 1;
            }
        }
        return syscall(84, path, 0, 0, 0, 0, 0);
    }
    return syscall(87, path, 0, 0, 0, 0, 0);
}

fn ft_read_file(path, size_out_ptr) {
    let fd = syscall(2, path, 0x80000, 0, 0, 0, 0);
    if fd < 0 { return 0; }
    let b = ft_buf_new();
    let scratch = ft_p_alloc(65536);
    let more = 1;
    let err = 0;
    while more {
        let n = syscall(0, fd, scratch, 65536, 0, 0, 0);
        if n > 0 {
            if ft_buf_len(b) + n > 67108864 {
                err = 1;
                more = 0;
            } else {
                ft_buf_append(b, scratch, n);
            }
        } else if n == -4 {
        } else {
            if n < 0 { err = 1; }
            more = 0;
        }
    }
    syscall(3, fd, 0, 0, 0, 0, 0);
    if err { return 0; }
    if size_out_ptr { store64(size_out_ptr, ft_buf_len(b)); }
    return ft_buf_data(b);
}

fn ft_write_file(path, data, len, mode) {
    if len < 0 { len = ft_p_strlen(data); }
    let fd = syscall(2, path, 0x80241, mode, 0, 0, 0);
    if fd < 0 { return -1; }
    let i = 0;
    while i < len {
        let k = syscall(1, fd, data + i, len - i, 0, 0, 0);
        if k == -4 {
        } else if k <= 0 {
            syscall(3, fd, 0, 0, 0, 0, 0);
            return -1;
        } else {
            i = i + k;
        }
    }
    if syscall(3, fd, 0, 0, 0, 0, 0) != 0 { return -1; }
    return 0;
}

// ---- Subprocess execution ----
// Result struct (48 bytes):
//   0: status (0..255 exit, -sig on signal, -1000 on timeout, -1001 on spawn fail)
//   8: timed_out (0 or 1)
//  16: stdout_buf
//  24: stderr_buf
//  32: elapsed_ms

fn ft_proc_now_ms() {
    if !ft__p_ts { ft__p_ts = ft_p_alloc(16); }
    if syscall(228, 1, ft__p_ts, 0, 0, 0, 0) < 0 { return 0; }
    return load64(ft__p_ts) * 1000 + load64(ft__p_ts + 8) / 1000000;
}

fn ft__p_restore_sigpipe() {
    let action = ft_p_zero(ft_p_alloc(32), 32);
    syscall(13, 13, action, 0, 8, 0, 0);
    return 0;
}

fn ft__p_drain_fd(fd, buf) {
    let scratch = ft_p_alloc(8192);
    let reading = 1;
    while reading {
        let n = syscall(0, fd, scratch, 8192, 0, 0, 0);
        if n > 0 {
            if ft_buf_len(buf) + n <= 33554432 {
                ft_buf_append(buf, scratch, n);
            }
        } else if n == -4 {
        } else {
            reading = 0;
            if n == 0 || n == -5 {
                return 1;
            }
        }
    }
    return 0;
}

fn ft_proc_run(argv_vec, cwd, timeout_ms) {
    ft__p_ensure_env();
    let res = ft_p_zero(ft_p_alloc(48), 48);
    let out_buf = ft_buf_new();
    let err_buf = ft_buf_new();
    store64(res + 16, out_buf);
    store64(res + 24, err_buf);

    let count = ft_vec_len(argv_vec);
    if count <= 0 {
        store64(res, -1001);
        return res;
    }

    let exe = ft_find_exe(ft_vec_get(argv_vec, 0));
    let c_argv = ft_p_alloc((count + 1) * 8);
    let i = 0;
    while i < count {
        store64(c_argv + i * 8, ft_vec_get(argv_vec, i));
        i = i + 1;
    }
    store64(c_argv + count * 8, 0);

    let pipes = ft_p_alloc(16);
    if syscall(293, pipes, 0x80000, 0, 0, 0, 0) != 0 || syscall(293, pipes + 8, 0x80000, 0, 0, 0, 0) != 0 {
        store64(res, -1001);
        return res;
    }

    let start_ms = ft_proc_now_ms();
    let pid = syscall(57, 0, 0, 0, 0, 0, 0);
    if pid < 0 {
        syscall(3, load64(pipes) & 0xffffffff, 0, 0, 0, 0, 0);
        syscall(3, load64(pipes) >> 32, 0, 0, 0, 0, 0);
        syscall(3, load64(pipes + 8) & 0xffffffff, 0, 0, 0, 0, 0);
        syscall(3, load64(pipes + 8) >> 32, 0, 0, 0, 0, 0);
        store64(res, -1001);
        return res;
    }

    if pid == 0 {
        ft__p_restore_sigpipe();
        syscall(157, 1, 9, 0, 0, 0, 0);
        syscall(109, 0, 0, 0, 0, 0, 0);
        syscall(33, load64(pipes) >> 32, 1, 0, 0, 0, 0);
        syscall(33, load64(pipes + 8) >> 32, 2, 0, 0, 0, 0);
        syscall(3, load64(pipes) & 0xffffffff, 0, 0, 0, 0, 0);
        syscall(3, load64(pipes) >> 32, 0, 0, 0, 0, 0);
        syscall(3, load64(pipes + 8) & 0xffffffff, 0, 0, 0, 0, 0);
        syscall(3, load64(pipes + 8) >> 32, 0, 0, 0, 0, 0);
        syscall(436, 3, 0xffffffff, 0, 0, 0, 0);
        if cwd && syscall(80, cwd, 0, 0, 0, 0, 0) < 0 {
            syscall(60, 126, 0, 0, 0, 0, 0);
        }
        let env = ft__p_envp;
        if !env {
            let empty_env = ft_p_alloc(8);
            store64(empty_env, 0);
            env = empty_env;
        }
        syscall(59, exe, c_argv, env, 0, 0, 0);
        syscall(60, 127, 0, 0, 0, 0, 0);
    }

    // Parent
    syscall(3, load64(pipes) >> 32, 0, 0, 0, 0, 0);
    syscall(3, load64(pipes + 8) >> 32, 0, 0, 0, 0, 0);
    let out_fd = load64(pipes) & 0xffffffff;
    let err_fd = load64(pipes + 8) & 0xffffffff;
    syscall(72, out_fd, 4, 2048, 0, 0, 0);
    syscall(72, err_fd, 4, 2048, 0, 0, 0);

    let status = -999;
    let timed_out = 0;
    let wstatus = ft_p_alloc(8);
    let pollfds = ft_p_alloc(16);

    while status == -999 || out_fd >= 0 || err_fd >= 0 {
        if status == -999 {
            let w = syscall(61, pid, wstatus, 1, 0, 0, 0);
            if w == pid {
                let s = load64(wstatus) & 0xffff;
                let code = (s >> 8) & 255;
                if s & 127 { code = -(s & 127); }
                status = code;
            }
        }
        if out_fd >= 0 {
            if ft__p_drain_fd(out_fd, out_buf) {
                syscall(3, out_fd, 0, 0, 0, 0, 0);
                out_fd = -1;
            }
        }
        if err_fd >= 0 {
            if ft__p_drain_fd(err_fd, err_buf) {
                syscall(3, err_fd, 0, 0, 0, 0, 0);
                err_fd = -1;
            }
        }
        if status == -999 && timeout_ms > 0 && ft_proc_now_ms() - start_ms > timeout_ms {
            syscall(62, -pid, 9, 0, 0, 0, 0);
            syscall(62, pid, 9, 0, 0, 0, 0);
            syscall(61, pid, wstatus, 0, 0, 0, 0);
            status = -1000;
            timed_out = 1;
            if out_fd >= 0 { syscall(3, out_fd, 0, 0, 0, 0, 0); out_fd = -1; }
            if err_fd >= 0 { syscall(3, err_fd, 0, 0, 0, 0, 0); err_fd = -1; }
        } else if status == -999 || out_fd >= 0 || err_fd >= 0 {
            store64(pollfds, (out_fd & 0xffffffff) | (1 << 32));
            store64(pollfds + 8, (err_fd & 0xffffffff) | (1 << 32));
            syscall(7, pollfds, 2, 10, 0, 0, 0);
        }
    }

    let elapsed = ft_proc_now_ms() - start_ms;
    if elapsed < 0 { elapsed = 0; }
    store64(res, status);
    store64(res + 8, timed_out);
    store64(res + 32, elapsed);
    return res;
}

fn ft_proc_status(r) { return load64(r); }
fn ft_proc_timed_out(r) { return load64(r + 8); }
fn ft_proc_stdout(r) { return ft_buf_data(load64(r + 16)); }
fn ft_proc_stdout_len(r) { return ft_buf_len(load64(r + 16)); }
fn ft_proc_stderr(r) { return ft_buf_data(load64(r + 24)); }
fn ft_proc_stderr_len(r) { return ft_buf_len(load64(r + 24)); }
fn ft_proc_ms(r) { return load64(r + 32); }
