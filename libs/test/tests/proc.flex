// Tests for libs/test/proc.flex filesystem and subprocess helpers.

import "test";
import "test/proc.flex";

fn test_filesystem_helpers() {
    let tmp = ft_temp_dir("ft-proc-test-");
    ft_require(tmp != 0, "ft_temp_dir created directory");
    ft_ok(ft_exists(tmp), "temp dir exists");
    ft_ok(ft_isdir(tmp), "temp dir is a directory");

    let nested = ft_path_join(tmp, "a/b");
    ft_eq(ft_mkdir_p(nested), 0, "ft_mkdir_p succeeds");
    ft_ok(ft_isdir(nested), "nested dir exists");

    let f1 = ft_path_join(nested, "zeta.txt");
    let f2 = ft_path_join(nested, "alpha.txt");
    ft_eq(ft_write_file(f1, "hello", 5, 420), 0, "write zeta.txt");
    ft_eq(ft_write_file(f2, "world!", 6, 420), 0, "write alpha.txt");
    ft_ok(ft_isreg(f1), "zeta.txt is regular file");

    let entries = ft_dir_entries(nested);
    ft_require(entries != 0, "ft_dir_entries succeeded");
    ft_require_eq(ft_vec_len(entries), 2, "two directory entries");
    ft_str_eq(ft_vec_get(entries, 0), "alpha.txt", "entries sorted: alpha first");
    ft_str_eq(ft_vec_get(entries, 1), "zeta.txt", "entries sorted: zeta second");

    let sz = ft_p_alloc(8);
    let content = ft_read_file(f1, sz);
    ft_str_eq(content, "hello", "read_file content");
    ft_eq(load64(sz), 5, "read_file size");

    ft_eq(ft_rm_rf(tmp), 0, "ft_rm_rf succeeds");
    ft_eq(ft_exists(tmp), 0, "temp dir removed");
    return 0;
}

fn test_subprocess_ok_and_fail() {
    let args = ft_vec_new();
    ft_vec_push(args, "sh");
    ft_vec_push(args, "-c");
    ft_vec_push(args, "printf 'out-msg'; printf 'err-msg' >&2; exit 0");
    let r = ft_proc_run(args, 0, 5000);
    ft_eq(ft_proc_status(r), 0, "exit status 0");
    ft_eq(ft_proc_timed_out(r), 0, "not timed out");
    ft_str_eq(ft_proc_stdout(r), "out-msg", "stdout captured");
    ft_str_eq(ft_proc_stderr(r), "err-msg", "stderr captured");

    let fail_args = ft_vec_new();
    ft_vec_push(fail_args, "sh");
    ft_vec_push(fail_args, "-c");
    ft_vec_push(fail_args, "exit 17");
    let r2 = ft_proc_run(fail_args, 0, 5000);
    ft_eq(ft_proc_status(r2), 17, "non-zero exit captured");
    return 0;
}

fn test_subprocess_timeout() {
    let args = ft_vec_new();
    ft_vec_push(args, "sleep");
    ft_vec_push(args, "5");
    let r = ft_proc_run(args, 0, 100);
    ft_eq(ft_proc_timed_out(r), 1, "sleep timed out");
    ft_eq(ft_proc_status(r), -1000, "timeout status code");
    return 0;
}
