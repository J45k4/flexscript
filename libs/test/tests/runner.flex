// End-to-end integration tests for tools/flextest.flex (build/flextest).

import "test";
import "test/proc.flex";

fn run_flextest(args_vec, timeout_ms) {
    let cmd = ft_vec_new();
    let bin = "build/flextest";
    ft_require(ft_isreg(bin), "build/flextest must exist");
    ft_vec_push(cmd, ft_path_abs(bin));
    let i = 0;
    while i < ft_vec_len(args_vec) {
        ft_vec_push(cmd, ft_vec_get(args_vec, i));
        i = i + 1;
    }
    return ft_proc_run(cmd, 0, timeout_ms);
}

fn make_fixture_project() {
    let root = ft_temp_dir("ft-runner-proj-");
    ft_require(root != 0, "created temp project");
    let tdir = ft_path_join(root, "tests");
    let fdir = ft_path_join(tdir, "fixtures");
    ft_mkdir_p(fdir);

    ft_write_file(
        ft_path_join(tdir, "support.flex"),
        "fn test_helper(x) { return x + 1; }\n",
        -1, 420
    );

    ft_write_file(
        ft_path_join(tdir, "good.flex"),
        "import \"test\";\nimport \"support.flex\";\nfn test_ok_math() { ft_eq(test_helper(41), 42, \"helper ok\"); return 0; }\nfn test_ok_str() { ft_str_eq(\"abc\", \"abc\", \"str ok\"); return 0; }\n",
        -1, 420
    );

    ft_write_file(
        ft_path_join(tdir, "bad.flex"),
        "import \"test\";\nfn test_bad_math() { ft_eq(2 + 2, 5, \"bad math\"); return 0; }\n",
        -1, 420
    );

    ft_write_file(
        ft_path_join(tdir, "crash.flex"),
        "fn test_div_zero() { return 1 / 0; }\n",
        -1, 420
    );

    ft_write_file(
        ft_path_join(tdir, "hang.flex"),
        "fn test_infinite() { while 1 { syscall(7, 0, 0, 100, 0, 0, 0); } return 0; }\n",
        -1, 420
    );

    ft_write_file(
        ft_path_join(fdir, "ignored.flex"),
        "this is invalid flexscript syntax @@@;\n",
        -1, 420
    );

    ft_write_file(
        ft_path_join(root, "extra_test.flex"),
        "import \"test\";\nfn test_colocated() { ft_ok(1, \"colocated ok\"); return 0; }\n",
        -1, 420
    );

    return root;
}

fn test_list_and_fixtures_ignored() {
    let proj = make_fixture_project();
    let args = ft_vec_new();
    ft_vec_push(args, "--list");
    ft_vec_push(args, proj);
    let r = run_flextest(args, 15000);
    ft_eq(ft_proc_status(r), 0, "--list exits 0");
    let out = ft_proc_stdout(r);
    ft_str_has(out, "good.flex [test_ok_math, test_ok_str]", "good.flex listed");
    ft_str_has(out, "extra_test.flex [test_colocated]", "extra_test.flex listed");
    ft_eq(ft_p_has(out, "support.flex"), 0, "support module not listed");
    ft_eq(ft_p_has(out, "ignored.flex"), 0, "fixtures/ ignored");
    ft_rm_rf(proj);
    return 0;
}

fn test_filter_and_modes() {
    let proj = make_fixture_project();
    let args = ft_vec_new();
    ft_vec_push(args, "--mode");
    ft_vec_push(args, "all");
    ft_vec_push(args, "--filter");
    ft_vec_push(args, "good.flex");
    ft_vec_push(args, "-v");
    ft_vec_push(args, proj);
    let r = run_flextest(args, 30000);
    ft_eq(ft_proc_status(r), 0, "--mode all on good.flex exits 0");
    let out = ft_proc_stdout(r);
    ft_str_has(out, "[native]", "native mode ran");
    ft_str_has(out, "[jit]", "jit mode ran");
    ft_str_has(out, "[interpret]", "interpret mode ran");
    ft_str_has(out, "Passed: 3, Failed: 0, Total: 3", "all 3 modes passed");

    // Function-level filter across project
    let args2 = ft_vec_new();
    ft_vec_push(args2, "--filter");
    ft_vec_push(args2, "test_colocated");
    ft_vec_push(args2, proj);
    let r2 = run_flextest(args2, 15000);
    ft_eq(ft_proc_status(r2), 0, "function-level filter exits 0");
    ft_str_has(ft_proc_stdout(r2), "Passed: 1, Failed: 0, Total: 1", "only colocated test ran");
    ft_rm_rf(proj);
    return 0;
}

fn test_failure_crash_timeout_isolation() {
    let proj = make_fixture_project();
    let args = ft_vec_new();
    ft_vec_push(args, "--timeout");
    ft_vec_push(args, "300");
    ft_vec_push(args, proj);
    let r = run_flextest(args, 30000);
    ft_eq(ft_proc_status(r), 1, "suite with bad/crash/hang exits 1");
    let out = ft_proc_stdout(r);
    ft_str_has(out, "PASS ", "passing tests still ran");
    ft_str_has(out, "FAIL (exit 1)", "bad.flex reported exit 1");
    ft_str_has(out, "got 4 (0x0000000000000004), expected 5 (0x0000000000000005)", "actual/expected printed");
    ft_str_has(out, "CRASH (signal 8)", "crash.flex reported SIGFPE");
    ft_str_has(out, "TIMEOUT ", "hang.flex reported timeout");
    ft_str_has(out, "Passed: 2, Failed: 3, Total: 5", "all 5 tests accounted for");

    // Fail-fast stops after first failure (bad.flex comes before crash/extra/good/hang)
    let ff_args = ft_vec_new();
    ft_vec_push(ff_args, "-x");
    ft_vec_push(ff_args, "--timeout");
    ft_vec_push(ff_args, "300");
    ft_vec_push(ff_args, proj);
    let r_ff = run_flextest(ff_args, 15000);
    ft_eq(ft_proc_status(r_ff), 1, "fail-fast exits 1");
    ft_str_has(ft_proc_stdout(r_ff), "Failed: 1, Total: 2", "fail-fast stopped after first failure");
    ft_rm_rf(proj);
    return 0;
}

fn test_json_output() {
    let proj = make_fixture_project();
    let args = ft_vec_new();
    ft_vec_push(args, "--json");
    ft_vec_push(args, "--filter");
    ft_vec_push(args, "test_ok_math");
    ft_vec_push(args, proj);
    let r = run_flextest(args, 15000);
    ft_eq(ft_proc_status(r), 0, "--json exits 0 on pass");
    let out = ft_proc_stdout(r);
    ft_str_starts(out, "{\"ok\":true,", "json starts with ok:true");
    ft_str_has(out, "\"passed\":1,\"failed\":0,\"total\":1", "json counts");
    ft_str_has(out, "\"status\":\"pass\"", "json result status");
    ft_rm_rf(proj);
    return 0;
}
