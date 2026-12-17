// Run from the checkout or installed share/flexscript directory.
import "../../scripts/lib/build.flex";
fn main(argc,argv) {
    h_environment(argc,argv);
    let fallback=h_getenv("FLEX");if !fallback || !load8(fallback) {fallback="flexscript";}
    let compiler=h_executable(b_option(argc,argv,"--compiler",fallback));
    h_assert(compiler,"Flexscript compiler required");
    h_mkdir("build/relay");
    h_ok(h_args(compiler,"--target","wasm32","examples/relay/src/view.flex","-o","build/relay/relay.wasm"));
    let i=1;
    while i<argc {
        if h_equal(load64(argv+i*8),"--build-only") {return 0;}
        i=i+1;
    }
    let bun=h_executable("bun");h_assert(bun,"Bun required to host Relay");
    let args=h_args(bun,"examples/relay/src/serve.js",0,0,0,0);
    syscall(59,bun,args+8,h_env,0,0,0);h_die("Cannot launch Relay");return 1;
}
