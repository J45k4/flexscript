// Standalone fn main(argc, argv) test using libs/test.flex directly.

import "test";

fn main(argc, argv) {
    ft_init(argc, argv);

    if ft_case("standalone_case_1") {
        ft_eq(1 + 2, 3, "basic addition");
        ft_str_eq("flex", "flex", "string equality");
        ft_end();
    }

    if ft_case("standalone_case_2") {
        ft_lt(1, 2, "ordering");
        ft_ok(1, "truthy");
        ft_end();
    }

    if ft_case("standalone_skip") {
        ft_skip("demonstrate skip");
        ft_end();
    }

    ft_require_eq(ft_failed(), 0, "no failed cases");
    ft_require(ft_assertions() >= 4, "assertions counted");
    return ft_summary();
}
