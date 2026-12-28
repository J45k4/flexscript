// Git INI configuration parser and writer (.git/config, ~/.gitconfig).

import "hash.flex";

// Config entry record (32 bytes):
// [0]=section (lowercase), [8]=subsection (exact or 0), [16]=key (lowercase), [24]=value

fn g_str_lower(s) {
    let n = g_strlen(s);
    let out = g_alloc(n + 1);
    let i = 0;
    while i < n {
        let c = load8(s + i);
        if c >= 65 && c <= 90 { c = c + 32; }
        store8(out + i, c);
        i = i + 1;
    }
    store8(out + n, 0);
    return out;
}

fn gc_parse_value(p, end) {
    // Skip leading whitespace
    while p < end && (load8(p) == 32 || load8(p) == 9) { p = p + 1; }
    let out = g_buf_new(64);
    let in_q = 0;
    let last_nonws = 0;
    while p < end {
        let c = load8(p);
        if c == 13 || c == 10 { p = end; }
        else if !in_q && (c == 35 || c == 59) { p = end; } // '#' or ';' comment
        else if c == 34 { // '"'
            in_q = !in_q;
            p = p + 1;
            last_nonws = g_buf_len(out);
        } else if c == 92 && p + 1 < end { // backslash escape
            p = p + 1;
            let e = load8(p);
            if e == 110 { g_buf_push(out, 10); }
            else if e == 116 { g_buf_push(out, 9); }
            else if e == 98 { g_buf_push(out, 8); }
            else { g_buf_push(out, e); }
            p = p + 1;
            last_nonws = g_buf_len(out);
        } else {
            g_buf_push(out, c);
            p = p + 1;
            if in_q || (c != 32 && c != 9) {
                last_nonws = g_buf_len(out);
            }
        }
    }
    let s = g_strndup(g_buf_data(out), last_nonws);
    g_buf_free(out);
    return s;
}

fn git_config_parse(data, len) {
    let entries = g_vec_new(32);
    let cur_sec = "";
    let cur_sub = 0;
    let pos = 0;
    while pos < len {
        let line_start = pos;
        while pos < len && load8(data + pos) != 10 { pos = pos + 1; }
        let line_end = pos;
        if pos < len { pos = pos + 1; }
        if line_end > line_start && load8(data + line_end - 1) == 13 {
            line_end = line_end - 1;
        }
        let p = line_start;
        while p < line_end && (load8(data + p) == 32 || load8(data + p) == 9) { p = p + 1; }
        if p < line_end {
            let c = load8(data + p);
            if c == 35 || c == 59 {
                // comment line
            } else if c == 91 { // '[' section header
                p = p + 1;
                let s0 = p;
                while p < line_end && load8(data + p) != 93 && load8(data + p) != 32 && load8(data + p) != 9 && load8(data + p) != 34 {
                    p = p + 1;
                }
                cur_sec = g_str_lower(g_strndup(data + s0, p - s0));
                cur_sub = 0;
                while p < line_end && (load8(data + p) == 32 || load8(data + p) == 9) { p = p + 1; }
                if p < line_end && load8(data + p) == 34 {
                    p = p + 1;
                    let sb = g_buf_new(64);
                    while p < line_end && load8(data + p) != 34 {
                        if load8(data + p) == 92 && p + 1 < line_end {
                            p = p + 1;
                        }
                        g_buf_push(sb, load8(data + p));
                        p = p + 1;
                    }
                    cur_sub = g_buf_to_str(sb);
                    g_buf_free(sb);
                }
            } else {
                // key = value (or bare key = "true")
                let k0 = p;
                while p < line_end && load8(data + p) != 61 && load8(data + p) != 32 && load8(data + p) != 9 && load8(data + p) != 35 && load8(data + p) != 59 {
                    p = p + 1;
                }
                if p > k0 {
                    let key = g_str_lower(g_strndup(data + k0, p - k0));
                    while p < line_end && (load8(data + p) == 32 || load8(data + p) == 9) { p = p + 1; }
                    let val = "true";
                    if p < line_end && load8(data + p) == 61 {
                        val = gc_parse_value(data + p + 1, data + line_end);
                    }
                    let rec = g_alloc(32);
                    store64(rec, cur_sec);
                    store64(rec + 8, cur_sub);
                    store64(rec + 16, key);
                    store64(rec + 24, val);
                    g_vec_push(entries, rec);
                }
            }
        }
    }
    return entries;
}

fn git_config_list_file(path) {
    let buf = g_buf_new(4096);
    if g_read_file(path, buf) < 0 {
        g_buf_free(buf);
        return g_vec_new(4);
    }
    let res = git_config_parse(g_buf_data(buf), g_buf_len(buf));
    g_buf_free(buf);
    return res;
}

fn gc_sub_eq(a, b) {
    if !a && !b { return 1; }
    if !a || !b { return 0; }
    return g_streq(a, b);
}

fn git_config_get_file(path, section, subsection, key) {
    let entries = git_config_list_file(path);
    let sec_l = g_str_lower(section);
    let key_l = g_str_lower(key);
    let found = 0;
    let i = 0;
    let n = g_vec_len(entries);
    while i < n {
        let rec = g_vec_get(entries, i);
        if g_streq(load64(rec), sec_l) && gc_sub_eq(load64(rec + 8), subsection) && g_streq(load64(rec + 16), key_l) {
            found = load64(rec + 24);
        }
        i = i + 1;
    }
    g_vec_free(entries);
    return found;
}

fn git_config_global_path() {
    let home = g_getenv("HOME");
    if !home { return 0; }
    return g_path_join(home, ".gitconfig");
}

fn git_config_get(git_dir, section, subsection, key) {
    if git_dir {
        let local_path = g_path_join(git_dir, "config");
        let v = git_config_get_file(local_path, section, subsection, key);
        if v { return v; }
    }
    let gp = git_config_global_path();
    if gp {
        let v = git_config_get_file(gp, section, subsection, key);
        if v { return v; }
    }
    return git_config_get_file("/etc/gitconfig", section, subsection, key);
}

// Parse dotted key like "user.name" or "remote.origin.url" into (sec, sub, key) stored in out3 (24 bytes).
fn git_config_split_key(full, out3) {
    let first_dot = g_strchr(full, 46);
    if !first_dot { return 0; }
    let last_dot = g_strrchr(full, 46);
    let sec = g_strndup(full, first_dot - full);
    let key = g_strdup(last_dot + 1);
    let sub = 0;
    if last_dot > first_dot {
        sub = g_strndup(first_dot + 1, last_dot - first_dot - 1);
    }
    store64(out3, sec);
    store64(out3 + 8, sub);
    store64(out3 + 16, key);
    return 1;
}

// A remote URL can contain literal comment markers, quotes and backslashes.
// Preserve them when a later config edit rewrites the file during clone.
fn gc_write_value(out, s, subsection) {
    let n = g_strlen(s);
    let quote = subsection || (n && (load8(s) == 32 || load8(s + n - 1) == 32));
    let i = 0;
    while !quote && i < n {
        let b = load8(s + i);
        quote = b == 35 || b == 59 || b == 34 || b == 92 || b == 10 || b == 9 || b == 8;
        i = i + 1;
    }
    if !quote { return g_buf_append(out, s, n); }
    g_buf_push(out, 34);
    i = 0;
    while i < n {
        let b = load8(s + i);
        if b == 34 || b == 92 { g_buf_push(out, 92); }
        else if b == 10 { g_buf_push(out, 92); b = 110; }
        else if !subsection && b == 9 { g_buf_push(out, 92); b = 116; }
        else if !subsection && b == 8 { g_buf_push(out, 92); b = 98; }
        g_buf_push(out, b);
        i = i + 1;
    }
    return g_buf_push(out, 34);
}

fn gc_write_entries(path, entries) {
    let out = g_buf_new(4096);
    let n = g_vec_len(entries);
    let emitted = g_alloc(n * 8 + 8);
    g_memset(emitted, 0, n * 8 + 8);

    let i = 0;
    while i < n {
        if !load64(emitted + i * 8) {
            let r0 = g_vec_get(entries, i);
            let sec = load64(r0);
            let sub = load64(r0 + 8);
            g_buf_puts(out, "[");
            g_buf_puts(out, sec);
            if sub {
                g_buf_push(out, 32);
                gc_write_value(out, sub, 1);
            }
            g_buf_puts(out, "]\n");
            let j = i;
            while j < n {
                if !load64(emitted + j * 8) {
                    let r = g_vec_get(entries, j);
                    if g_streq(load64(r), sec) && gc_sub_eq(load64(r + 8), sub) {
                        store64(emitted + j * 8, 1);
                        g_buf_puts(out, "\t");
                        g_buf_puts(out, load64(r + 16));
                        g_buf_puts(out, " = ");
                        gc_write_value(out, load64(r + 24), 0);
                        g_buf_puts(out, "\n");
                    }
                }
                j = j + 1;
            }
        }
        i = i + 1;
    }
    let rc = g_write_file_atomic(path, g_buf_data(out), g_buf_len(out), 420);
    g_buf_free(out);
    return rc;
}

fn git_config_set_file(path, section, subsection, key, value) {
    let entries = git_config_list_file(path);
    let sec_l = g_str_lower(section);
    let key_l = g_str_lower(key);
    let updated = 0;
    let i = 0;
    let n = g_vec_len(entries);
    while i < n {
        let rec = g_vec_get(entries, i);
        if g_streq(load64(rec), sec_l) && gc_sub_eq(load64(rec + 8), subsection) && g_streq(load64(rec + 16), key_l) {
            store64(rec + 24, g_strdup(value));
            updated = 1;
        }
        i = i + 1;
    }
    if !updated {
        let rec = g_alloc(32);
        store64(rec, sec_l);
        if subsection { store64(rec + 8, g_strdup(subsection)); } else { store64(rec + 8, 0); }
        store64(rec + 16, key_l);
        store64(rec + 24, g_strdup(value));
        g_vec_push(entries, rec);
    }
    let rc = gc_write_entries(path, entries);
    g_vec_free(entries);
    return rc;
}

fn git_config_unset_section(path, section, subsection) {
    let entries = git_config_list_file(path);
    let sec_l = g_str_lower(section);
    let kept = g_vec_new(32);
    let i = 0;
    let n = g_vec_len(entries);
    while i < n {
        let rec = g_vec_get(entries, i);
        if !(g_streq(load64(rec), sec_l) && gc_sub_eq(load64(rec + 8), subsection)) {
            g_vec_push(kept, rec);
        }
        i = i + 1;
    }
    let rc = gc_write_entries(path, kept);
    g_vec_free(entries);
    g_vec_free(kept);
    return rc;
}

fn git_config_list_subsections(path, section) {
    let entries = git_config_list_file(path);
    let sec_l = g_str_lower(section);
    let subs = g_vec_new(16);
    let i = 0;
    let n = g_vec_len(entries);
    while i < n {
        let rec = g_vec_get(entries, i);
        let sub = load64(rec + 8);
        if g_streq(load64(rec), sec_l) && sub {
            let dup = 0;
            let j = 0;
            while j < g_vec_len(subs) {
                if g_streq(g_vec_get(subs, j), sub) { dup = 1; }
                j = j + 1;
            }
            if !dup { g_vec_push(subs, sub); }
        }
        i = i + 1;
    }
    g_vec_free(entries);
    return subs;
}
