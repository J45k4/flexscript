// flextest: Native Flexscript test runner.
// Discovers tests in tests/ directories and *_test.flex files, supports both
// fn test_*() auto-discovery and standalone fn main() tests, isolates each
// test in a subprocess with timeout/crash handling, and supports native, jit,
// and interpret execution modes.

import "../libs/test/proc.flex";

global fx_compiler = 0;
global fx_mode = 0;
global fx_filter = 0;
global fx_timeout = 30000;
global fx_fail_fast = 0;
global fx_verbose = 0;
global fx_json = 0;
global fx_list = 0;
global fx_keep_temp = 0;
global fx_temp = 0;
global fx_wrap_seq = 0;

// ---- Output helpers ----

fn fx_print(s) {
    if !s { return 0; }
    let n = ft_p_strlen(s);
    let i = 0;
    while i < n {
        let k = syscall(1, 1, s + i, n - i, 0, 0, 0);
        if k == -4 {
        } else if k <= 0 {
            return -1;
        } else {
            i = i + k;
        }
    }
    return 0;
}

fn fx_eprint(s) {
    if !s { return 0; }
    let n = ft_p_strlen(s);
    let i = 0;
    while i < n {
        let k = syscall(1, 2, s + i, n - i, 0, 0, 0);
        if k == -4 {
        } else if k <= 0 {
            return -1;
        } else {
            i = i + k;
        }
    }
    return 0;
}

fn fx_usage() {
    fx_print("Usage: flextest [options] [path...]\n");
    fx_print("\n");
    fx_print("Options:\n");
    fx_print("  --compiler <path>            Compiler binary (default: $FLEXSCRIPT or flexscript)\n");
    fx_print("  --mode <native|jit|interpret|all>  Execution mode (default: native)\n");
    fx_print("  -f, --filter <substr>        Run only matching files or test_*() functions\n");
    fx_print("  --timeout <ms>               Per-test timeout in ms (default: 30000)\n");
    fx_print("  -x, --fail-fast              Stop after first failure\n");
    fx_print("  -v, --verbose                Show passing test output\n");
    fx_print("  --json                       Emit machine-readable JSON report\n");
    fx_print("  --list                       List discovered tests without running\n");
    fx_print("  --default-root <dir>         Discover under this directory when no paths are given\n");
    fx_print("  --plan-file <file>           Write the selected suite paths as JSON and stop\n");
    fx_print("  --keep-temp                  Preserve temporary build directory\n");
    fx_print("  -h, --help                   Show this help\n");
    return 0;
}

fn fx_setup_libs() {
    let cur = ft_getenv("FLEXSCRIPT_LIB");
    if cur && load8(cur) { return 0; }
    if ft_isreg("libs/test.flex") {
        ft_setenv("FLEXSCRIPT_LIB", ft_path_abs("libs"));
        return 0;
    }
    let exe = ft_self_exe();
    if exe {
        let dir = ft_path_dir(exe);
        let cand = ft_path_join(dir, "../libs");
        if ft_isreg(ft_path_join(cand, "test.flex")) {
            ft_setenv("FLEXSCRIPT_LIB", ft_path_abs(cand));
            return 0;
        }
    }
    return 0;
}

// ---- Discovery ----
// Discovered item (16 bytes): [path, explicit]

fn fx_item_new(path, is_explicit) {
    let it = ft_p_alloc(16);
    store64(it, path);
    store64(it + 8, is_explicit);
    return it;
}

fn fx_should_skip_dir(name) {
    if !name || !load8(name) { return 1; }
    if load8(name) == 46 { return 1; }
    if ft_p_streq(name, "build") { return 1; }
    if ft_p_streq(name, "dist") { return 1; }
    if ft_p_streq(name, "workdir") { return 1; }
    if ft_p_streq(name, "fixtures") { return 1; }
    if ft_p_streq(name, "__pycache__") { return 1; }
    if ft_p_streq(name, "node_modules") { return 1; }
    return 0;
}

fn fx_walk(dir, in_tests_dir, out_items) {
    let entries = ft_dir_entries(dir);
    if !entries { return 0; }
    let i = 0;
    let n = ft_vec_len(entries);
    while i < n {
        let name = ft_vec_get(entries, i);
        let full = ft_path_join(dir, name);
        if !ft_islink(full) && ft_isdir(full) {
            if !fx_should_skip_dir(name) {
                let child_in_tests = in_tests_dir || ft_p_streq(name, "tests");
                fx_walk(full, child_in_tests, out_items);
            }
        } else if ft_isreg(full) && ft_p_ends(name, ".flex") {
            if in_tests_dir || ft_p_ends(name, "_test.flex") {
                ft_vec_push(out_items, fx_item_new(full, 0));
            }
        }
        i = i + 1;
    }
    return 0;
}

fn fx_path_in_tests(path) {
    if ft_p_starts(path, "tests/") || ft_p_has(path, "/tests/") { return 1; }
    let base = ft_path_base(path);
    if ft_p_streq(base, "tests") { return 1; }
    return 0;
}

fn fx_sort_discovered(items) {
    let n = ft_vec_len(items);
    let i = 1;
    while i < n {
        let key = ft_vec_get(items, i);
        let key_p = load64(key);
        let j = i - 1;
        while j >= 0 && ft_p_strcmp(load64(ft_vec_get(items, j)), key_p) > 0 {
            ft_vec_set(items, j + 1, ft_vec_get(items, j));
            j = j - 1;
        }
        ft_vec_set(items, j + 1, key);
        i = i + 1;
    }
    return 0;
}

// ---- Source Scanner ----
// ScanInfo struct (64 bytes):
//   0: has_main
//   8: imports_test
//  16: has_before_all
//  24: has_after_all
//  32: has_before_each
//  40: has_after_each
//  48: test_fns (vec of strings)

fn fx_is_space(c) {
    return c == 32 || c == 9 || c == 10 || c == 13;
}

fn fx_is_ident_start(c) {
    return (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 95;
}

fn fx_is_ident_char(c) {
    return fx_is_ident_start(c) || (c >= 48 && c <= 57);
}

fn fx_skip_ws_and_comments(src, pos, len) {
    while pos < len {
        let c = load8(src + pos);
        if fx_is_space(c) {
            pos = pos + 1;
        } else if c == 47 && pos + 1 < len && load8(src + pos + 1) == 47 {
            pos = pos + 2;
            while pos < len && load8(src + pos) != 10 {
                pos = pos + 1;
            }
        } else {
            return pos;
        }
    }
    return pos;
}

fn fx_is_test_import(s) {
    if ft_p_streq(s, "test") { return 1; }
    if ft_p_streq(s, "test.flex") { return 1; }
    if ft_p_streq(s, "test/core.flex") { return 1; }
    if ft_p_ends(s, "/test.flex") { return 1; }
    if ft_p_ends(s, "/test/core.flex") { return 1; }
    return 0;
}

fn fx_scan_source(src, len) {
    let info = ft_p_zero(ft_p_alloc(64), 64);
    let test_fns = ft_vec_new();
    store64(info + 48, test_fns);

    let depth = 0;
    let i = 0;
    while i < len {
        let c = load8(src + i);
        if fx_is_space(c) {
            i = i + 1;
        } else if c == 47 && i + 1 < len && load8(src + i + 1) == 47 {
            i = i + 2;
            while i < len && load8(src + i) != 10 { i = i + 1; }
        } else if c == 34 {
            i = i + 1;
            while i < len && load8(src + i) != 34 {
                if load8(src + i) == 92 && i + 1 < len { i = i + 2; }
                else { i = i + 1; }
            }
            if i < len { i = i + 1; }
        } else if c == 123 {
            depth = depth + 1;
            i = i + 1;
        } else if c == 125 {
            if depth > 0 { depth = depth - 1; }
            i = i + 1;
        } else if fx_is_ident_start(c) {
            let start = i;
            while i < len && fx_is_ident_char(load8(src + i)) { i = i + 1; }
            let word = ft_p_slice(src + start, i - start);
            if depth == 0 && ft_p_streq(word, "import") {
                let p = fx_skip_ws_and_comments(src, i, len);
                if p < len && load8(src + p) == 34 {
                    p = p + 1;
                    let s_start = p;
                    while p < len && load8(src + p) != 34 {
                        if load8(src + p) == 92 && p + 1 < len { p = p + 2; }
                        else { p = p + 1; }
                    }
                    let imp = ft_p_slice(src + s_start, p - s_start);
                    if fx_is_test_import(imp) {
                        store64(info + 8, 1);
                    }
                    if p < len { p = p + 1; }
                    i = p;
                }
            } else if depth == 0 && ft_p_streq(word, "fn") {
                let p = fx_skip_ws_and_comments(src, i, len);
                if p < len && fx_is_ident_start(load8(src + p)) {
                    let n_start = p;
                    while p < len && fx_is_ident_char(load8(src + p)) { p = p + 1; }
                    let fname = ft_p_slice(src + n_start, p - n_start);
                    p = fx_skip_ws_and_comments(src, p, len);
                    if p < len && load8(src + p) == 40 {
                        let q = fx_skip_ws_and_comments(src, p + 1, len);
                        let zero_args = q < len && load8(src + q) == 41;
                        if ft_p_streq(fname, "main") {
                            store64(info, 1);
                        } else if zero_args {
                            if ft_p_streq(fname, "before_all") { store64(info + 16, 1); }
                            else if ft_p_streq(fname, "after_all") { store64(info + 24, 1); }
                            else if ft_p_streq(fname, "before_each") { store64(info + 32, 1); }
                            else if ft_p_streq(fname, "after_each") { store64(info + 40, 1); }
                            else if ft_p_starts(fname, "test_") {
                                ft_vec_push(test_fns, fname);
                            }
                        }
                        i = p + 1;
                    } else {
                        i = p;
                    }
                }
            }
        } else {
            i = i + 1;
        }
    }
    return info;
}

// ---- Wrapper Generation ----

fn fx_write_wrapper(abs_test_path, info, selected_fns) {
    fx_wrap_seq = fx_wrap_seq + 1;
    let wrap_path = ft_path_join(fx_temp, ft_p_cat3("wrap_", ft_p_int(fx_wrap_seq), ".flex"));
    let b = ft_buf_new();
    ft_buf_str(b, "// Auto-generated by flextest.\n");
    ft_buf_str(b, "import \"test\";\n");
    ft_buf_str(b, "import ");
    ft_buf_json_str(b, abs_test_path);
    ft_buf_str(b, ";\n\n");
    ft_buf_str(b, "fn main(argc, argv) {\n");
    ft_buf_str(b, "    ft_init(argc, argv);\n");
    if load64(info + 16) {
        ft_buf_str(b, "    before_all();\n");
    }
    let i = 0;
    let n = ft_vec_len(selected_fns);
    while i < n {
        let tname = ft_vec_get(selected_fns, i);
        ft_buf_str(b, "    if ft_case(");
        ft_buf_json_str(b, tname);
        ft_buf_str(b, ") {\n");
        if load64(info + 32) {
            ft_buf_str(b, "        before_each();\n");
        }
        ft_buf_str(b, "        ");
        ft_buf_str(b, tname);
        ft_buf_str(b, "();\n");
        if load64(info + 40) {
            ft_buf_str(b, "        after_each();\n");
        }
        ft_buf_str(b, "        ft_end();\n");
        ft_buf_str(b, "    }\n");
        i = i + 1;
    }
    if load64(info + 24) {
        ft_buf_str(b, "    after_all();\n");
    }
    ft_buf_str(b, "    return ft_summary();\n");
    ft_buf_str(b, "}\n");
    if ft_write_file(wrap_path, ft_buf_data(b), ft_buf_len(b), 420) != 0 {
        return 0;
    }
    return wrap_path;
}

// ---- Test Execution ----
// RunResult struct (56 bytes):
//   0: file
//   8: mode
//  16: status_str ("pass"|"fail"|"crash"|"timeout"|"compile_error")
//  24: exit_code
//  32: ms
//  40: stdout
//  48: stderr

fn fx_run_one(display_path, entry_src, mode, pass_test_flags, pass_filter) {
    let rr = ft_p_zero(ft_p_alloc(56), 56);
    store64(rr, display_path);
    store64(rr + 8, mode);

    let start_ms = ft_proc_now_ms();
    let run_args = ft_vec_new();

    if ft_p_streq(mode, "native") {
        fx_wrap_seq = fx_wrap_seq + 1;
        let bin_path = ft_path_join(fx_temp, ft_p_cat("bin_", ft_p_int(fx_wrap_seq)));
        let comp_args = ft_vec_new();
        ft_vec_push(comp_args, fx_compiler);
        ft_vec_push(comp_args, entry_src);
        ft_vec_push(comp_args, "-o");
        ft_vec_push(comp_args, bin_path);
        let cres = ft_proc_run(comp_args, 0, fx_timeout);
        if ft_proc_timed_out(cres) {
            store64(rr + 16, "timeout");
            store64(rr + 24, -1000);
            store64(rr + 32, ft_proc_now_ms() - start_ms);
            store64(rr + 40, ft_proc_stdout(cres));
            store64(rr + 48, ft_proc_stderr(cres));
            return rr;
        }
        if ft_proc_status(cres) != 0 {
            store64(rr + 16, "compile_error");
            store64(rr + 24, ft_proc_status(cres));
            store64(rr + 32, ft_proc_now_ms() - start_ms);
            store64(rr + 40, ft_proc_stdout(cres));
            store64(rr + 48, ft_proc_stderr(cres));
            return rr;
        }
        ft_vec_push(run_args, bin_path);
    } else if ft_p_streq(mode, "jit") {
        ft_vec_push(run_args, fx_compiler);
        ft_vec_push(run_args, "run");
        ft_vec_push(run_args, "--jit");
        ft_vec_push(run_args, entry_src);
    } else {
        ft_vec_push(run_args, fx_compiler);
        ft_vec_push(run_args, "run");
        ft_vec_push(run_args, "--interpret");
        ft_vec_push(run_args, entry_src);
    }

    if pass_test_flags {
        if fx_verbose { ft_vec_push(run_args, "--verbose"); }
        if fx_fail_fast { ft_vec_push(run_args, "--fail-fast"); }
        if pass_filter && fx_filter && load8(fx_filter) {
            ft_vec_push(run_args, "--filter");
            ft_vec_push(run_args, fx_filter);
        }
    }

    let res = ft_proc_run(run_args, 0, fx_timeout);
    let st = ft_proc_status(res);
    let elapsed = ft_proc_now_ms() - start_ms;
    if elapsed < 0 { elapsed = 0; }
    store64(rr + 24, st);
    store64(rr + 32, elapsed);
    store64(rr + 40, ft_proc_stdout(res));
    store64(rr + 48, ft_proc_stderr(res));

    if ft_proc_timed_out(res) {
        store64(rr + 16, "timeout");
    } else if st < 0 {
        store64(rr + 16, "crash");
    } else if st != 0 {
        store64(rr + 16, "fail");
    } else {
        store64(rr + 16, "pass");
    }
    return rr;
}

fn fx_print_result_text(rr, show_mode) {
    let file = load64(rr);
    let mode = load64(rr + 8);
    let status = load64(rr + 16);
    let code = load64(rr + 24);
    let ms = load64(rr + 32);
    let out = load64(rr + 40);
    let err = load64(rr + 48);

    let b = ft_buf_new();
    if ft_p_streq(status, "pass") {
        ft_buf_str(b, "PASS ");
    } else if ft_p_streq(status, "compile_error") {
        ft_buf_str(b, "COMPILE_ERR ");
    } else if ft_p_streq(status, "timeout") {
        ft_buf_str(b, "TIMEOUT ");
    } else if ft_p_streq(status, "crash") {
        ft_buf_str(b, "CRASH (signal ");
        ft_buf_str(b, ft_p_int(-code));
        ft_buf_str(b, ") ");
    } else {
        ft_buf_str(b, "FAIL (exit ");
        ft_buf_str(b, ft_p_int(code));
        ft_buf_str(b, ") ");
    }
    ft_buf_str(b, file);
    if show_mode {
        ft_buf_str(b, " [");
        ft_buf_str(b, mode);
        ft_buf_str(b, "]");
    }
    ft_buf_str(b, " (");
    ft_buf_str(b, ft_p_int(ms));
    ft_buf_str(b, "ms)\n");
    fx_print(ft_buf_data(b));

    let failed = !ft_p_streq(status, "pass");
    if failed || fx_verbose {
        if out && load8(out) {
            fx_print(out);
            if load8(out + ft_p_strlen(out) - 1) != 10 { fx_print("\n"); }
        }
        if err && load8(err) {
            fx_print(err);
            if load8(err + ft_p_strlen(err) - 1) != 10 { fx_print("\n"); }
        }
    }
    return 0;
}

// ---- Main ----

fn main(argc, argv) {
    ft_env_init(argc, argv);

    let env_comp = ft_getenv("FLEXSCRIPT");
    if env_comp && load8(env_comp) { fx_compiler = env_comp; }
    else { fx_compiler = "flexscript"; }
    fx_mode = "native";

    let inputs = ft_vec_new();
    let default_root = 0;
    let plan_file = 0;
    let i = 1;
    while i < argc {
        let arg = load64(argv + i * 8);
        if ft_p_streq(arg, "--help") || ft_p_streq(arg, "-h") {
            fx_usage();
            return 0;
        } else if ft_p_streq(arg, "--verbose") || ft_p_streq(arg, "-v") {
            fx_verbose = 1;
        } else if ft_p_streq(arg, "--json") {
            fx_json = 1;
        } else if ft_p_streq(arg, "--list") {
            fx_list = 1;
        } else if ft_p_streq(arg, "--fail-fast") || ft_p_streq(arg, "-x") {
            fx_fail_fast = 1;
        } else if ft_p_streq(arg, "--keep-temp") {
            fx_keep_temp = 1;
        } else if ft_p_streq(arg, "--plan-file") {
            i = i + 1;
            if i >= argc { fx_eprint("flextest: --plan-file requires a path\n"); return 2; }
            plan_file = load64(argv + i * 8);
        } else if ft_p_streq(arg, "--default-root") {
            i = i + 1;
            if i >= argc { fx_eprint("flextest: --default-root requires a directory\n"); return 2; }
            default_root = load64(argv + i * 8);
        } else if ft_p_streq(arg, "--compiler") {
            i = i + 1;
            if i >= argc { fx_eprint("flextest: --compiler requires a path\n"); return 2; }
            fx_compiler = load64(argv + i * 8);
        } else if ft_p_starts(arg, "--compiler=") {
            fx_compiler = arg + 11;
        } else if ft_p_streq(arg, "--mode") {
            i = i + 1;
            if i >= argc { fx_eprint("flextest: --mode requires a value\n"); return 2; }
            fx_mode = load64(argv + i * 8);
        } else if ft_p_starts(arg, "--mode=") {
            fx_mode = arg + 7;
        } else if ft_p_streq(arg, "--filter") || ft_p_streq(arg, "-f") {
            i = i + 1;
            if i >= argc { fx_eprint("flextest: --filter requires a pattern\n"); return 2; }
            fx_filter = load64(argv + i * 8);
        } else if ft_p_starts(arg, "--filter=") {
            fx_filter = arg + 9;
        } else if ft_p_streq(arg, "--timeout") {
            i = i + 1;
            if i >= argc { fx_eprint("flextest: --timeout requires milliseconds\n"); return 2; }
            fx_timeout = ft_p_parse_int(load64(argv + i * 8));
            if fx_timeout < 0 { fx_eprint("flextest: invalid --timeout value\n"); return 2; }
        } else if ft_p_starts(arg, "--timeout=") {
            fx_timeout = ft_p_parse_int(arg + 10);
            if fx_timeout < 0 { fx_eprint("flextest: invalid --timeout value\n"); return 2; }
        } else if load8(arg) == 45 {
            fx_eprint(ft_p_cat3("flextest: unknown option: ", arg, "\n"));
            return 2;
        } else {
            ft_vec_push(inputs, arg);
        }
        i = i + 1;
    }

    if !ft_p_streq(fx_mode, "native") && !ft_p_streq(fx_mode, "jit") && !ft_p_streq(fx_mode, "interpret") && !ft_p_streq(fx_mode, "all") {
        fx_eprint(ft_p_cat3("flextest: invalid --mode: ", fx_mode, "\n"));
        return 2;
    }

    let project_tests = !ft_vec_len(inputs) && default_root;
    if project_tests { ft_vec_push(inputs, default_root); }
    else if !ft_vec_len(inputs) { ft_vec_push(inputs, "."); }

    fx_setup_libs();

    let discovered = ft_vec_new();
    i = 0;
    while i < ft_vec_len(inputs) {
        let p = ft_vec_get(inputs, i);
        if !ft_exists(p) {
            fx_eprint(ft_p_cat3("flextest: path not found: ", p, "\n"));
            return 2;
        }
        if ft_isdir(p) {
            fx_walk(p, project_tests || fx_path_in_tests(p), discovered);
        } else if ft_isreg(p) {
            ft_vec_push(discovered, fx_item_new(p, 1));
        } else {
            fx_eprint(ft_p_cat3("flextest: unsupported path: ", p, "\n"));
            return 2;
        }
        i = i + 1;
    }
    fx_sort_discovered(discovered);

    // Build runnable plan
    // PlanEntry (40 bytes): [display_path, abs_path, is_wrapped, info, selected_fns]
    let plan = ft_vec_new();
    let size_buf = ft_p_alloc(8);
    i = 0;
    while i < ft_vec_len(discovered) {
        let it = ft_vec_get(discovered, i);
        let dpath = load64(it);
        let is_explicit = load64(it + 8);
        let src = ft_read_file(dpath, size_buf);
        if !src {
            fx_eprint(ft_p_cat3("flextest: cannot read file: ", dpath, "\n"));
            return 2;
        }
        let info = fx_scan_source(src, load64(size_buf));
        let has_main = load64(info);
        let test_fns = load64(info + 48);

        if !has_main && ft_vec_len(test_fns) == 0 {
            if is_explicit {
                fx_eprint(ft_p_cat3("flextest: no fn main() or zero-arg fn test_*() found in ", dpath, "\n"));
                return 2;
            }
        } else {
            let file_matches = !fx_filter || !load8(fx_filter) || ft_p_has(dpath, fx_filter);
            if has_main {
                let imports_test = load64(info + 8);
                if file_matches || imports_test {
                    let pe = ft_p_zero(ft_p_alloc(40), 40);
                    store64(pe, dpath);
                    store64(pe + 8, ft_path_abs(dpath));
                    store64(pe + 16, 0);
                    store64(pe + 24, info);
                    store64(pe + 32, file_matches);
                    ft_vec_push(plan, pe);
                }
            } else {
                let selected = ft_vec_new();
                let k = 0;
                while k < ft_vec_len(test_fns) {
                    let fn_name = ft_vec_get(test_fns, k);
                    if file_matches || ft_p_has(fn_name, fx_filter) {
                        ft_vec_push(selected, fn_name);
                    }
                    k = k + 1;
                }
                if ft_vec_len(selected) > 0 {
                    let pe = ft_p_zero(ft_p_alloc(40), 40);
                    store64(pe, dpath);
                    store64(pe + 8, ft_path_abs(dpath));
                    store64(pe + 16, 1);
                    store64(pe + 24, info);
                    store64(pe + 32, selected);
                    ft_vec_push(plan, pe);
                }
            }
        }
        i = i + 1;
    }

    if fx_list {
        i = 0;
        while i < ft_vec_len(plan) {
            let pe = ft_vec_get(plan, i);
            let dpath = load64(pe);
            let is_wrapped = load64(pe + 16);
            fx_print(dpath);
            if is_wrapped {
                let selected = load64(pe + 32);
                fx_print(" [");
                let k = 0;
                while k < ft_vec_len(selected) {
                    if k > 0 { fx_print(", "); }
                    fx_print(ft_vec_get(selected, k));
                    k = k + 1;
                }
                fx_print("]");
            } else {
                fx_print(" [main]");
            }
            fx_print("\n");
            i = i + 1;
        }
        return 0;
    }

    // The build driver needs the same selection as the actual run. Keep
    // filtering here and let --list and --help take precedence over a plan.
    if plan_file {
        let b = ft_buf_new();
        ft_buf_str(b, "[");
        i = 0;
        while i < ft_vec_len(plan) {
            if i { ft_buf_str(b, ","); }
            ft_buf_json_str(b, load64(ft_vec_get(plan, i)));
            i = i + 1;
        }
        ft_buf_str(b, "]\n");
        if ft_write_file(plan_file, ft_buf_data(b), ft_buf_len(b), 384) != 0 {
            fx_eprint("flextest: cannot write plan file\n");
            return 2;
        }
        return 0;
    }

    if ft_vec_len(plan) == 0 {
        if fx_json {
            fx_print("{\"ok\":false,\"passed\":0,\"failed\":0,\"total\":0,\"ms\":0,\"results\":[]}\n");
        } else {
            fx_eprint("flextest: no matching tests found\n");
        }
        return 1;
    }

    fx_temp = ft_temp_dir("flextest-");
    if !fx_temp {
        fx_eprint("flextest: failed to create temporary directory\n");
        return 2;
    }

    let modes = ft_vec_new();
    if ft_p_streq(fx_mode, "all") {
        ft_vec_push(modes, "native");
        ft_vec_push(modes, "jit");
        ft_vec_push(modes, "interpret");
    } else {
        ft_vec_push(modes, fx_mode);
    }
    let show_mode = ft_vec_len(modes) > 1;

    let suite_start = ft_proc_now_ms();
    let results = ft_vec_new();
    let passed = 0;
    let failed = 0;
    let stop = 0;

    i = 0;
    while i < ft_vec_len(plan) && !stop {
        let pe = ft_vec_get(plan, i);
        let dpath = load64(pe);
        let apath = load64(pe + 8);
        let is_wrapped = load64(pe + 16);
        let info = load64(pe + 24);

        let entry_src = apath;
        let pass_flags = load64(info + 8);
        let pass_filter = 0;
        if is_wrapped {
            entry_src = fx_write_wrapper(apath, info, load64(pe + 32));
            if !entry_src {
                fx_eprint(ft_p_cat3("flextest: failed to write wrapper for ", dpath, "\n"));
                if !fx_keep_temp { ft_rm_rf(fx_temp); }
                return 2;
            }
            pass_flags = 1;
        } else if load64(info + 8) && !load64(pe + 32) {
            pass_filter = 1;
        }

        let m = 0;
        while m < ft_vec_len(modes) && !stop {
            let mode = ft_vec_get(modes, m);
            let rr = fx_run_one(dpath, entry_src, mode, pass_flags, pass_filter);
            ft_vec_push(results, rr);
            if ft_p_streq(load64(rr + 16), "pass") {
                passed = passed + 1;
            } else {
                failed = failed + 1;
                if fx_fail_fast { stop = 1; }
            }
            if !fx_json {
                fx_print_result_text(rr, show_mode);
            }
            m = m + 1;
        }
        i = i + 1;
    }

    let total_ms = ft_proc_now_ms() - suite_start;
    if total_ms < 0 { total_ms = 0; }
    let total = passed + failed;
    let ok = failed == 0 && total > 0;

    if fx_json {
        let jb = ft_buf_new();
        ft_buf_str(jb, "{\"ok\":");
        if ok { ft_buf_str(jb, "true"); } else { ft_buf_str(jb, "false"); }
        ft_buf_str(jb, ",\"passed\":");
        ft_buf_str(jb, ft_p_int(passed));
        ft_buf_str(jb, ",\"failed\":");
        ft_buf_str(jb, ft_p_int(failed));
        ft_buf_str(jb, ",\"total\":");
        ft_buf_str(jb, ft_p_int(total));
        ft_buf_str(jb, ",\"ms\":");
        ft_buf_str(jb, ft_p_int(total_ms));
        ft_buf_str(jb, ",\"results\":[");
        i = 0;
        while i < ft_vec_len(results) {
            if i > 0 { ft_buf_byte(jb, 44); }
            let rr = ft_vec_get(results, i);
            ft_buf_str(jb, "{\"file\":");
            ft_buf_json_str(jb, load64(rr));
            ft_buf_str(jb, ",\"mode\":");
            ft_buf_json_str(jb, load64(rr + 8));
            ft_buf_str(jb, ",\"status\":");
            ft_buf_json_str(jb, load64(rr + 16));
            ft_buf_str(jb, ",\"exit_code\":");
            ft_buf_str(jb, ft_p_int(load64(rr + 24)));
            ft_buf_str(jb, ",\"ms\":");
            ft_buf_str(jb, ft_p_int(load64(rr + 32)));
            ft_buf_str(jb, ",\"stdout\":");
            ft_buf_json_str(jb, load64(rr + 40));
            ft_buf_str(jb, ",\"stderr\":");
            ft_buf_json_str(jb, load64(rr + 48));
            ft_buf_byte(jb, 125);
            i = i + 1;
        }
        ft_buf_str(jb, "]}\n");
        fx_print(ft_buf_data(jb));
    } else {
        let sb = ft_buf_new();
        ft_buf_str(sb, "\nPassed: ");
        ft_buf_str(sb, ft_p_int(passed));
        ft_buf_str(sb, ", Failed: ");
        ft_buf_str(sb, ft_p_int(failed));
        ft_buf_str(sb, ", Total: ");
        ft_buf_str(sb, ft_p_int(total));
        ft_buf_str(sb, " (");
        ft_buf_str(sb, ft_p_int(total_ms));
        ft_buf_str(sb, "ms)\n");
        fx_print(ft_buf_data(sb));
    }

    if !fx_keep_temp {
        ft_rm_rf(fx_temp);
    }

    if ok { return 0; }
    return 1;
}
