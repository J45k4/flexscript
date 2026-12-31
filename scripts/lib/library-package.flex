import "build.flex";
fn lp_bundle(dist,version) {
    h_assert(b_valid_version(version),"invalid library version");h_mkdir(dist);
    let name=h_cat3("flexscript-libraries-",version,".tar.gz");
    let args=h_args("tar","--sort=name","--mtime=@0","--owner=0","--group=0","--numeric-owner");
    h_add(args,"-czf");h_add(args,h_join(dist,name));
    h_add(args,"VERSION");h_add(args,"compiler/transform-sdk.flex");h_add(args,"libs");h_add(args,"lib");h_add(args,"examples/monolith");h_add(args,"docs/monolith.md");
    h_add(args,"platform/wasm");
    h_add(args,"platform/windows");
    h_add(args,"platform/macos");
    h_add(args,"tools/flextest.flex");h_add(args,"docs/projects.md");
    h_add(args,"examples/ui/counter.flex");h_add(args,"examples/ui/counter-view.flex");h_add(args,"examples/ui/desktop-counter.flex");h_add(args,"docs/ui.md");
    h_add(args,"examples/online");h_add(args,"scripts/play-online.flex");
    h_add(args,"scripts/build-ssh-arm64.flex");h_add(args,"tests/ssh/arm64-proof.flex");
    h_add(args,"examples/tls-connect.flex");h_add(args,"examples/https-get.flex");h_add(args,"tools/flexhttps.flex");
    h_add(args,"examples/https-server.flex");h_add(args,"tests/https-server");
    h_add(args,"docs/networking.md");h_add(args,"tests/https");h_add(args,"tests/crypto");
    h_add(args,"examples/http-client.flex");
    h_add(args,"examples/relay");h_add(args,"docs/game-multiplayer.md");
    h_add(args,"examples/render");h_add(args,"docs/render.md");h_add(args,"docs/wasm.md");
    h_add(args,"scripts/test-render.flex");h_add(args,"tests/render");h_add(args,"tests/assets/fixtures");
    h_add(args,"scripts/gen-engine-film.py");h_add(args,"scripts/gen-engine-rays.py");
    h_add(args,"docs/game.md");h_add(args,"examples/seta/ragdoll.seta");
    h_add(args,"examples/thread");
    h_add(args,"examples/web-services");h_add(args,"docs/web-services.md");
    h_add(args,"tests/web-services");h_add(args,"scripts/verify-web.sh");h_add(args,"scripts/verify-sync-models.sh");h_add(args,"scripts/verify-models.sh");h_add(args,"scripts/test-web.py");
    h_add(args,"scripts/install.flex");h_add(args,"scripts/lib/build.flex");h_add(args,"scripts/lib/json.flex");h_add(args,"scripts/lib/host.flex");
    h_ok(args);return name;
}
