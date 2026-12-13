// Like the game launcher, run the long-lived part in a native executable.
// The interpreter budget is independent of test duration and capture size.
import "lib/build.flex";
fn main(argc,argv) {
    h_environment(argc,argv);
    let fallback=h_getenv("FLEX");if !fallback || !load8(fallback) {fallback="flexscript";}
    let compiler=h_executable(b_option(argc,argv,"--compiler",fallback));
    h_assert(compiler,"Flexscript compiler required");
    h_mkdir("build/game");
    let suite="build/game/test-suite";
    h_compile(compiler,"tests/game/suite.flex",suite);
    let args=h_args(suite,"--compiler",compiler,0,0,0);
    let i=1;while i<argc {h_add(args,load64(argv+i*8));i=i+1;}
    syscall(59,suite,args+8,h_env,0,0,0);h_die("Cannot launch game tests");return 1;
}
