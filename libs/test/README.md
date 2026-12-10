# `test` — Flexscript testing library & `flextest` runner

Self-hosted unit and integration testing for ordinary `.flex` code, working identically across native ELF binaries, `flexscript run --jit`, and `flexscript run --interpret`.

## Recommended Layout

Put tests in a separate `tests/` directory (with test data under `tests/fixtures/`):

```
my_pkg/
  my_pkg.flex
  tests/
    basic.flex          # auto-discovered by flextest
    helpers.flex        # skipped by flextest if it has no fn main() or fn test_*()
    fixtures/           # ignored by flextest
      sample.json
```

`flextest` discovers all `.flex` files inside any `tests/` directory (excluding `fixtures/`) as well as colocated `*_test.flex` files.

## Quickstart

### 1. Auto-discovered `fn test_*()` functions (recommended)

```flex
import "test";
import "../my_pkg.flex";

fn before_each() {
    // optional setup before each test_*()
    return 0;
}

fn test_addition() {
    ft_eq(1 + 2, 3, "1 + 2 should equal 3");
    ft_str_eq("flex", "flex", "strings match");
    return 0;
}
```

Supported zero-argument lifecycle hooks: `before_all()`, `after_all()`, `before_each()`, `after_each()`. Functions with parameters (such as `fn test_helper(x)`) are treated as helpers and not invoked as test cases.

### 2. Standalone `fn main(argc, argv)` tests

```flex
import "test";

fn main(argc, argv) {
    ft_init(argc, argv);

    if ft_case("basic") {
        ft_ok(1, "truthy");
        ft_eq(6 * 7, 42, "answer");
        ft_end();
    }

    return ft_summary();
}
```

## Running with `flextest`

Build the runner:

```sh
flexscript tools/flextest.flex -o build/flextest
```

Run tests:

```sh
./build/flextest libs/test/tests
./build/flextest -v --mode all libs/test/tests/assertions.flex
./build/flextest --filter test_string libs/test/tests
./build/flextest --json libs/test/tests
./build/flextest --list .
```

### `flextest` CLI Options

| Flag | Description |
| --- | --- |
| `--compiler <path>` | Compiler binary (default: `$FLEXSCRIPT` or `flexscript`) |
| `--mode <native\|jit\|interpret\|all>` | Execution mode (default: `native`) |
| `-f, --filter <substr>` | Run only matching files or `test_*()` functions |
| `--timeout <ms>` | Per-test timeout in milliseconds (default: `30000`) |
| `-x, --fail-fast` | Stop after the first failure |
| `-v, --verbose` | Print passing test output |
| `--json` | Emit a machine-readable JSON report |
| `--list` | List discovered test files and functions without running |
| `--keep-temp` | Keep temporary build/wrapper directory |

## `libs/test.flex` API

All symbols use the `ft_` prefix and pure Linux x86-64 syscalls (zero FFI).

### Assertions

- **Non-fatal** (record failure and continue):
  - `ft_ok(cond, msg)`
  - `ft_fail(msg)`
  - `ft_eq(actual, expected, msg)` / `ft_ne(actual, unexpected, msg)`
  - `ft_lt(a, b, msg)` / `ft_le(a, b, msg)` / `ft_gt(a, b, msg)` / `ft_ge(a, b, msg)`
  - `ft_str_eq(actual, expected, msg)` / `ft_str_ne(actual, unexpected, msg)`
  - `ft_str_has(haystack, needle, msg)` / `ft_str_starts(s, prefix, msg)`
  - `ft_bytes_eq(a, b, len, msg)`
- **Fatal** (call `ft_summary()` and exit `1` immediately):
  - `ft_assert(cond, msg)` / `ft_require(cond, msg)`
  - `ft_require_eq(actual, expected, msg)`
  - `ft_require_str_eq(actual, expected, msg)`

### Case Grouping & Lifecycle

- `ft_init(argc, argv)` — parses `--filter`/`-f`, `--verbose`/`-v`, `--json`, `--fail-fast`/`-x`
- `ft_case(name)` — starts a named case (returns `0` if filtered out)
- `ft_skip(reason)` — marks the active case as skipped
- `ft_end()` — ends the active case and records pass/fail/skip
- `ft_summary()` — prints summary (text or JSON) and returns `0` on pass, `1` on fail
- `ft_passed()`, `ft_failed()`, `ft_skipped()`, `ft_assertions()`, `ft_case_failed()`
- `ft_set_filter(s)`, `ft_set_verbose(v)`, `ft_set_json(v)`, `ft_set_fail_fast(v)`, `ft_should_run(name)`

## `libs/test/proc.flex` API

Optional helper module (`import "test/proc.flex";`) for filesystem and subprocess tests:

- **Subprocess**: `ft_proc_run(argv_vec, cwd, timeout_ms)`, `ft_proc_status(r)`, `ft_proc_timed_out(r)`, `ft_proc_stdout(r)`, `ft_proc_stdout_len(r)`, `ft_proc_stderr(r)`, `ft_proc_stderr_len(r)`, `ft_proc_ms(r)`, `ft_proc_now_ms()`
- **Filesystem**: `ft_temp_dir(prefix)`, `ft_mkdir_p(path)`, `ft_rm_rf(path)`, `ft_dir_entries(path)`, `ft_exists(path)`, `ft_isdir(path)`, `ft_isreg(path)`, `ft_islink(path)`, `ft_read_file(path, size_out_ptr)`, `ft_write_file(path, data, len, mode)`
- **Paths & Env**: `ft_env_init(argc, argv)`, `ft_getenv(key)`, `ft_setenv(key, value)`, `ft_getcwd()`, `ft_path_join(a, b)`, `ft_path_dir(p)`, `ft_path_base(p)`, `ft_path_abs(p)`, `ft_find_exe(name)`, `ft_self_exe()`
- **Containers & Buffers**: `ft_vec_new()`, `ft_vec_push(v, item)`, `ft_vec_len(v)`, `ft_vec_get(v, i)`, `ft_vec_set(v, i, item)`, `ft_vec_sort_strings(v)`, `ft_buf_new()`, `ft_buf_append(b, ptr, n)`, `ft_buf_str(b, s)`, `ft_buf_byte(b, ch)`, `ft_buf_data(b)`, `ft_buf_len(b)`, `ft_buf_json_str(b, s)`
