// Install from a source checkout or the release source-library bundle.
import "lib/build.flex";
fn install_copy(source,destination) {
    if h_isdir(source) {
        h_mkdir(destination);let entries=h_entries(source);let i=0;
        while i<h_count(entries) {let name=h_at(entries,i);install_copy(h_join(source,name),h_join(destination,name));i=i+1;}
    }else {
        let bytes=h_read(source);h_save_bytes(destination,bytes,h_file_size,420);
    }return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let compiler=b_option(argc,argv,"--compiler",0);let prefix=b_option(argc,argv,"--prefix",0);
    h_assert(compiler && prefix,"Usage: install --compiler PATH --prefix PREFIX (from checkout or library bundle root)");
    compiler=h_real(compiler);prefix=h_absolute(prefix);
    h_check(h_run(h_args(compiler,"--version",0,0,0,0)),0,0);
    let destination=h_join(prefix,"bin/flexscript");let share=h_join(prefix,"share/flexscript");
    h_assert(!h_equal(compiler,destination),"compiler must be built outside its installation destination");
    h_mkdir(h_dir(destination));h_mkdir(share);
    install_copy("libs",h_join(share,"libs"));install_copy("lib",h_join(share,"lib"));
    install_copy("platform/wasm",h_join(share,"platform/wasm"));
    install_copy("platform/wasm-host.js",h_join(share,"platform/wasm-host.js"));
    install_copy("platform/windows",h_join(share,"platform/windows"));
    h_mkdir(h_join(share,"tests/windows"));
    install_copy("tests/windows/rays.flex",h_join(share,"tests/windows/rays.flex"));
    install_copy("platform/macos",h_join(share,"platform/macos"));
    // The FlexDB schema and query extensions import this standalone hook.
    h_mkdir(h_join(share,"compiler"));
    install_copy("compiler/transform-sdk.flex",h_join(share,"compiler/transform-sdk.flex"));
    install_copy("examples/monolith",h_join(share,"examples/monolith"));
    install_copy("examples/web-services",h_join(share,"examples/web-services"));
    h_mkdir(h_join(share,"examples/ui"));install_copy("examples/ui/counter.flex",h_join(share,"examples/ui/counter.flex"));install_copy("examples/ui/counter-view.flex",h_join(share,"examples/ui/counter-view.flex"));install_copy("examples/ui/desktop-counter.flex",h_join(share,"examples/ui/desktop-counter.flex"));
    install_copy("examples/online",h_join(share,"examples/online"));
    install_copy("examples/tls-connect.flex",h_join(share,"examples/tls-connect.flex"));
    install_copy("examples/https-get.flex",h_join(share,"examples/https-get.flex"));
    install_copy("examples/https-server.flex",h_join(share,"examples/https-server.flex"));
    install_copy("examples/http-client.flex",h_join(share,"examples/http-client.flex"));
    h_mkdir(h_join(share,"tools"));
    install_copy("tools/flextest.flex",h_join(share,"tools/flextest.flex"));
    install_copy("tools/flexhttps.flex",h_join(share,"tools/flexhttps.flex"));
    install_copy("tests/https",h_join(share,"tests/https"));
    install_copy("tests/https-server",h_join(share,"tests/https-server"));
    install_copy("tests/crypto",h_join(share,"tests/crypto"));
    h_assert(syscall(90,h_join(share,"tests/https/run.sh"),493,0,0,0,0)==0,"cannot make HTTPS tests executable");
    h_assert(syscall(90,h_join(share,"tests/https-server/run.sh"),493,0,0,0,0)==0,"cannot make HTTPS server tests executable");
    h_assert(syscall(90,h_join(share,"tests/crypto/run.sh"),493,0,0,0,0)==0,"cannot make crypto tests executable");
    install_copy("examples/relay",h_join(share,"examples/relay"));
    install_copy("examples/render",h_join(share,"examples/render"));
    install_copy("tests/render",h_join(share,"tests/render"));
    install_copy("tests/assets/fixtures",h_join(share,"tests/assets/fixtures"));
    h_mkdir(h_join(share,"examples/seta"));
    install_copy("examples/seta/ragdoll.seta",h_join(share,"examples/seta/ragdoll.seta"));
    h_mkdir(h_join(share,"scripts/lib"));
    install_copy("scripts/play-online.flex",h_join(share,"scripts/play-online.flex"));
    install_copy("scripts/test-render.flex",h_join(share,"scripts/test-render.flex"));
    install_copy("scripts/gen-engine-film.py",h_join(share,"scripts/gen-engine-film.py"));
    install_copy("scripts/gen-engine-rays.py",h_join(share,"scripts/gen-engine-rays.py"));
    install_copy("scripts/build-ssh-arm64.flex",h_join(share,"scripts/build-ssh-arm64.flex"));
    h_mkdir(h_join(share,"tests/ssh"));
    install_copy("tests/ssh/arm64-proof.flex",h_join(share,"tests/ssh/arm64-proof.flex"));
    install_copy("scripts/lib/build.flex",h_join(share,"scripts/lib/build.flex"));
    install_copy("scripts/lib/json.flex",h_join(share,"scripts/lib/json.flex"));
    install_copy("scripts/lib/host.flex",h_join(share,"scripts/lib/host.flex"));
    h_mkdir(h_join(share,"docs"));install_copy("docs/monolith.md",h_join(share,"docs/monolith.md"));
    install_copy("docs/projects.md",h_join(share,"docs/projects.md"));
    install_copy("docs/ui.md",h_join(share,"docs/ui.md"));
    install_copy("docs/networking.md",h_join(share,"docs/networking.md"));
    install_copy("docs/web-services.md",h_join(share,"docs/web-services.md"));
    install_copy("docs/render.md",h_join(share,"docs/render.md"));
    install_copy("docs/platforms.md",h_join(share,"docs/platforms.md"));
    install_copy("docs/windows.md",h_join(share,"docs/windows.md"));
    install_copy("docs/wasm.md",h_join(share,"docs/wasm.md"));
    install_copy("docs/game-multiplayer.md",h_join(share,"docs/game-multiplayer.md"));
    install_copy("docs/game.md",h_join(share,"docs/game.md"));
    // Atomic binary replacement. Library sources are copied before publishing
    // the new compiler; existing compiler processes retain their old inode.
    let temporary=h_cat(destination,".install-next");
    h_assert(!h_exists(temporary),"installation staging file already exists");
    let bytes=h_read(compiler);h_save_bytes(temporary,bytes,h_file_size,493);
    h_assert(syscall(90,temporary,493,0,0,0,0)==0,"cannot make installed compiler executable");
    h_assert(syscall(82,temporary,destination,0,0,0,0)==0,"cannot publish installed compiler");
    h_print(1,h_cat3("Installed ",destination," and source libraries.\n"));return 0;
}
