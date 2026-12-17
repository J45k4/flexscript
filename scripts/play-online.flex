// Build a standalone game's Wasm with this SDK's game library. Resolve
// the SDK from this script, and keep the output in the caller's project.
import "lib/build.flex";
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc>1,"Usage: flexscript scripts/play-online.flex GAME.flex [--build-only] [--compiler PATH]");
    let root=h_dir(h_dir(h_absolute(load64(argv))));
    let source=load64(argv+8);
    let fallback=h_getenv("FLEX");if !fallback || !load8(fallback) {fallback="flexscript";}
    let compiler=h_executable(b_option(argc,argv,"--compiler",fallback));
    let out="build/online/game.wasm";
    h_mkdir("build/online");
    h_setenv("FLEXSCRIPT_LIB",h_join(root,"libs"));
    h_ok(h_args(compiler,"--target","wasm32",source,"-o",out));
    let i=2;
    while i<argc {
        if h_equal(load64(argv+i*8),"--build-only") {return 0;}
        i=i+1;
    }
    let bun=h_executable("bun");
    let args=h_args(bun,h_join(root,"libs/game/net/play.js"),out,0,0,0);
    syscall(59,bun,args+8,h_env,0,0,0);h_die("Bun is required to host a multiplayer game");return 1;
}
