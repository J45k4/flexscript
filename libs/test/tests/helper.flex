// Support module with no fn main() and a parameterized test_* helper.
// flextest must NOT treat this file as a runnable test.

fn test_helper_add(a, b) {
    return a + b;
}

fn helper_answer() {
    return 42;
}
