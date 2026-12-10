// Auto-discovered fn test_*() suite testing libs/test.flex assertions and hooks.

import "test";
import "helper.flex";

global g_before_all = 0;
global g_after_all = 0;
global g_before_each = 0;
global g_after_each = 0;

fn before_all() {
    g_before_all = g_before_all + 1;
    return 0;
}

fn after_all() {
    g_after_all = g_after_all + 1;
    ft_require_eq(g_before_all, 1, "before_all ran once");
    ft_require_eq(g_before_each, g_after_each, "before_each/after_each balanced");
    return 0;
}

fn before_each() {
    g_before_each = g_before_each + 1;
    return 0;
}

fn after_each() {
    g_after_each = g_after_each + 1;
    return 0;
}

fn test_hooks_and_helpers() {
    ft_eq(g_before_all, 1, "before_all ran before first test");
    ft_ge(g_before_each, 1, "before_each ran");
    ft_eq(test_helper_add(19, 23), helper_answer(), "parameterized helper callable");
    return 0;
}

fn test_integer_assertions() {
    ft_ok(1, "nonzero is true");
    ft_eq(0, 0, "zero");
    ft_eq(-42, -42, "negative");
    ft_eq(9223372036854775807, 0x7fffffffffffffff, "INT64_MAX");
    ft_eq(0x8000000000000000, -9223372036854775807 - 1, "INT64_MIN");
    ft_ne(10, 20, "inequality");
    ft_lt(-5, 0, "less than");
    ft_le(5, 5, "less or equal");
    ft_gt(10, -10, "greater than");
    ft_ge(0, 0, "greater or equal");
    return 0;
}

fn test_string_assertions() {
    ft_str_eq("hello", "hello", "equal strings");
    ft_str_eq("", "", "empty strings");
    ft_str_eq(0, 0, "null strings");
    ft_str_ne("alpha", "beta", "different strings");
    ft_str_ne("alpha", 0, "non-null vs null");
    ft_str_has("flexscript test runner", "test", "substring present");
    ft_str_starts("flexscript", "flex", "prefix match");
    return 0;
}

fn test_bytes_and_require() {
    let a = "abcd\n";
    let b = "abcd\n";
    ft_bytes_eq(a, b, 5, "matching byte buffers");
    ft_bytes_eq(0, 0, 0, "zero-length byte comparison");
    ft_assert(1 == 1, "ft_assert passes");
    ft_require(2 + 2 == 4, "ft_require passes");
    ft_require_eq(6 * 7, 42, "ft_require_eq passes");
    ft_require_str_eq("ok", "ok", "ft_require_str_eq passes");
    return 0;
}

fn test_skip_case() {
    ft_skip("intentional skip check");
    return 0;
}
