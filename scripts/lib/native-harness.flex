// The ELF tests also run with an empty PATH. Use native syscalls for
// the private, flat fixture directory so the test tools stay standalone.
import "harness.flex";

fn tn_init(compiler) {
    t_checks=0;
    t_compiler=h_absolute(compiler);
    t_work=h_temp();
    t_fixture=h_join(t_work,"test.flex");
    t_binary=h_join(t_work,"program");
    return 0;
}

fn tn_done() {
    let files=h_entries(t_work);
    let i=0;
    while i<h_count(files) {
        let path=h_join(t_work,h_at(files,i));
        h_assert(!syscall(87,path,0,0,0,0,0),h_cat("cannot unlink fixture ",path));
        i=i+1;
    }
    h_assert(!syscall(84,t_work,0,0,0,0,0),"cannot remove native test directory");
    h_print(1,h_cat3(t_compiler,": ",h_cat(h_int(t_checks)," checks passed\n")));
    return t_checks;
}
