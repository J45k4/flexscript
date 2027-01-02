import "lib/harness.flex";
import "lib/library-package.flex";
fn tl_compile(compiler,source,binary,status) {
    h_compile(compiler,source,binary);h_check(h_run(h_args(binary,0,0,0,0,0)),status,"");t_checks=t_checks+1;return 0;
}
fn suite(compiler) {
    t_init(compiler);let original=h_getenv("FLEXSCRIPT_LIB");
    let root=h_join(t_work,"libraries with spaces");h_mkdir(h_join(root,"probe"));
    h_save(h_join(root,"probe.flex"),"import \"probe/number.flex\"; fn probe(){return number();}");
    h_save(h_join(root,"probe/number.flex"),"fn number(){return 31;}");
    let source=h_join(t_work,"app/main.flex");h_mkdir(h_dir(source));
    // A same-named directory is not an exact local source-file override.
    h_mkdir(h_join(t_work,"app/probe"));
    h_save(source,"import \"probe\"; import \"probe.flex\"; fn main(){return probe();}");
    h_setenv("FLEXSCRIPT_LIB",root);tl_compile(t_compiler,source,t_binary,31);
    h_check(h_run(h_args(t_compiler,"run","--interpret",source,0,0)),31,"");t_checks=t_checks+1;
    h_check(h_run(h_args(t_compiler,"run","--jit",source,0,0)),31,"");t_checks=t_checks+1;
    h_check(h_run(h_args(t_compiler,source,0,0,0,0)),31,"");t_checks=t_checks+1;
    h_save(source,"import \"probe/number.flex\"; fn main(){return number();}");tl_compile(t_compiler,source,t_binary,31);
    // Exact local files take precedence over the configured library directory.
    h_save(h_join(t_work,"app/probe.flex"),"fn probe(){return 7;}");
    h_save(source,"import \"probe.flex\"; fn main(){return probe();}");tl_compile(t_compiler,source,t_binary,7);
    // Explicit relative paths must not fall back to a library with that name.
    h_save(source,"import \"./probe/number.flex\"; fn main(){return number();}");t_reject(source,t_binary,"cannot open source");
    h_setenv("FLEXSCRIPT_LIB",0);
    let installer=h_join(t_work,"install");h_compile(t_compiler,"scripts/install.flex",installer);
    let prefix=h_join(t_work,"installed prefix");h_ok(h_args(installer,"--compiler",t_compiler,"--prefix",prefix,0));
    let installed=h_join(prefix,"bin/flexscript");
    let agent_tests=h_join(t_work,"flextest");h_compile(installed,"tools/flextest.flex",agent_tests);
    h_save(source,"import \"game\"; fn main(){return game_ticks_due(1000000,60);}");
    tl_compile(installed,source,t_binary,60);
    // Only copied app sources and the installed prefix are used from here.
    h_save(source,h_read(h_join(prefix,"share/flexscript/examples/web-services/tools.flex")));
    h_compile(installed,source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    h_save(source,h_read(h_join(prefix,"share/flexscript/examples/web-services/sync.flex")));
    h_compile(installed,source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    t_assert(h_equal(h_read("libs/monolith/sync.js"),h_read(h_join(prefix,"share/flexscript/libs/monolith/sync.js"))),"installed sync module");
    h_save(source,h_read("examples/monolith/counter.flex"));
    h_compile(installed,source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    h_check(h_run(h_args(installed,"run",source,"--help",0,0)),0,"Usage: app [PORT [STATE-PATH]]\nBinds only 127.0.0.1.\n");t_checks=t_checks+1;
    h_save(source,h_read("examples/monolith/todo.flex"));h_compile(installed,source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    h_save(h_join(h_dir(source),"counter-view.flex"),h_read("examples/ui/counter-view.flex"));
    h_save(source,h_read("examples/ui/counter.flex"));h_compile(installed,source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    h_save(source,h_read("examples/ui/desktop-counter.flex"));h_compile(installed,source,t_binary);h_check(h_run(h_args("env","SDL_VIDEODRIVER=dummy",t_binary,"2",0,0)),0,0);t_checks=t_checks+1;
    h_save(source,h_read("examples/ui/counter.flex"));
    h_check(h_run(h_args(installed,"run",source,"--help",0,0)),0,"Usage: app [PORT [STATE-PATH]]\nBinds only 127.0.0.1.\n");t_checks=t_checks+1;
    let link=h_join(t_work,"compiler-link");h_assert(syscall(88,installed,link,0,0,0,0)==0,"compiler symlink failed");
    h_compile(link,source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    // Installed libraries and a configured root work without URL downloads.
    h_check(h_run(h_args(installed,"run","--no-url-imports",source,"--help",0)),0,"Usage: app [PORT [STATE-PATH]]\nBinds only 127.0.0.1.\n");t_checks=t_checks+1;
    let bundle=lp_bundle(h_join(t_work,"dist"),b_version());let archive=h_join(h_join(t_work,"dist"),bundle);
    let hash=h_sha(archive);lp_bundle(h_join(t_work,"dist"),b_version());t_assert(h_equal(hash,h_sha(archive)),"library bundle is not reproducible");
    let extracted=h_join(t_work,"extracted bundle");h_mkdir(extracted);h_ok(h_args("tar","-xzf",archive,"-C",extracted,0));
    let bundled_installer=h_join(t_work,"bundle-install");h_compile(t_compiler,h_join(extracted,"scripts/install.flex"),bundled_installer);
    let second=h_join(t_work,"bundle prefix");h_check(h_wait(h_spawn(h_args(bundled_installer,"--compiler",t_compiler,"--prefix",second,0),"",extracted)),0,0);
    h_compile(h_join(second,"bin/flexscript"),source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    h_save(source,"import \"game\"; import \"render/geometry.flex\"; fn main(){return game_backlog(1,3,gp_limit(1));}");
    tl_compile(h_join(second,"bin/flexscript"),source,t_binary,4);
    let share=h_join(second,"share/flexscript");let sdk=h_join(second,"bin/flexscript");
    // Both scene entry points and the browser adapter ship in the SDK.
    h_save(source,h_cat3("import \"engine\"; import \"game\"; fn main(){let e=engine_create(64,48,4,ENGINE_SOFTWARE);if !e{return 1;}",
        "let p=engine_group(e,0);let id=engine_add(e,0,engine_box(e,900,900,100),engine_material(e,0xcca455));",
        "let ok=id && engine_fps_attach(engine_fps_create(e),p,1650) && engine_position(e,p,0,-1650,3500) && engine_render(e) && engine_pick(e,32,24)==id && engine_focus_at(e,32,24)==3450;engine_close(e);return !ok;}"));
    tl_compile(sdk,source,t_binary,0);
    // Cross-compile with only the installed libraries and target runtime.
    h_ok(h_args(sdk,"--target","windows-x86_64",h_join(share,"tests/windows/rays.flex"),"-o",t_binary));
    let pe=h_read(t_binary);
    t_assert(h_file_size>=64 && load8(pe)==77 && load8(pe+1)==90,"installed Windows engine target");
    t_assert(h_exists(h_join(share,"platform/wasm/libs/engine.flex")) &&
             h_exists(h_join(share,"platform/wasm/libs/gui/backends/windows/refresh.flex")) &&
             h_exists(h_join(share,"lib/platform/desktop.flex")) && h_exists(h_join(share,"tests/render/desktop.flex")) &&
             h_exists(h_join(share,"libs/engine/fps.flex")) && h_exists(h_join(share,"libs/engine/web-fps.js")) &&
             h_exists(h_join(share,"tests/render/fps.flex")) &&
             h_exists(h_join(share,"libs/engine/film-compiled.flex")) && h_exists(h_join(share,"libs/engine/occlusion.flex")) &&
             h_exists(h_join(share,"libs/engine/rays-compiled.flex")) && h_exists(h_join(share,"libs/engine/rays.comp")) &&
             h_exists(h_join(share,"libs/engine/rays.flex")) && h_exists(h_join(share,"libs/engine/ray-film.flex")) &&
             h_exists(h_join(share,"scripts/gen-engine-rays.py")) && h_exists(h_join(share,"scripts/gen-engine-film.py")) &&
             h_exists(h_join(share,"tests/render/rays.flex")) && h_exists(h_join(share,"tests/render/ray-kitchen.flex")) &&
             h_exists(h_join(share,"tests/render/glass.flex")) && h_exists(h_join(share,"examples/render/glass.flex")) &&
             h_exists(h_join(share,"libs/engine/ray-scene.flex")) && h_exists(h_join(share,"lib/vulkan.flex")) &&
             h_exists(h_join(share,"libs/engine/web.js")) && h_exists(h_join(share,"libs/engine/webgl.js")) &&
             h_exists(h_join(share,"libs/engine/passes.js")) &&
             h_exists(h_join(share,"libs/engine/webgpu.js")) && h_exists(h_join(share,"examples/render/orrery-page.flex")) &&
             h_exists(h_join(share,"examples/render/meridian.webp")) &&
             h_exists(h_join(share,"scripts/test-render.flex")) && h_exists(h_join(share,"tests/render/engine.flex")),
             "bundled retained renderer, presenter and checks");
    t_assert(h_exists(h_join(share,"libs/engine/ray-common.flex")) && h_exists(h_join(share,"libs/scene/bins.flex")) &&
             h_exists(h_join(share,"libs/engine/web-tree.flex")) && h_exists(h_join(share,"libs/engine/web-rays.flex")) &&
             h_exists(h_join(share,"libs/engine/web-rays.js")) && h_exists(h_join(share,"libs/engine/rays.wgsl")) &&
             h_exists(h_join(share,"tests/render/web-rays.mjs")) && h_exists(h_join(share,"tests/render/web-tree.mjs")),
             "bundled WebGPU tracing, Wasm acceleration and browser checks");
    t_assert(h_exists(h_join(share,"examples/render/kitchen-page.flex")) &&
             h_exists(h_join(share,"examples/render/kitchen.html")) && h_exists(h_join(share,"examples/render/kitchen-web.flex")) &&
             h_exists(h_join(share,"examples/render/sunroom.webp")), "bundled Sunroom viewer and photograph");
    h_compile(sdk,h_join(share,"examples/render/kitchen.flex"),t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    t_assert(h_exists(h_join(share,"libs/game/destruction.flex")) &&
             h_exists(h_join(share,"libs/engine/destruction.flex")) &&
             h_exists(h_join(share,"examples/render/impact-page.flex")) &&
             h_exists(h_join(share,"tests/render/impact.mjs")), "bundled destruction example and checks");
    h_compile(sdk,h_join(share,"examples/render/impact.flex"),t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    t_assert(h_exists(h_join(share,"libs/human.flex")) && h_exists(h_join(share,"libs/human/ragdoll.flex")) &&
             h_exists(h_join(share,"libs/human/eyes.flex")) &&
             h_exists(h_join(share,"examples/render/atelier-cast.webp")) && h_exists(h_join(share,"examples/render/atelier-page.flex")) &&
             h_exists(h_join(share,"tests/render/human.flex")) && h_exists(h_join(share,"tests/render/atelier.mjs")),
             "bundled character builder, studio and checks");
    h_compile(sdk,h_join(share,"examples/render/atelier.flex"),t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    let location=h_args(sdk,"--print-sdk",0,0,0,0);
    t_assert(h_equal(h_real(h_trim(h_out(h_ok(location)))),h_real(share)),"installed SDK location");
    h_setenv("FLEXSCRIPT_LIB",h_join(prefix,"share/flexscript/libs/"));
    t_assert(h_equal(h_real(h_trim(h_out(h_ok(location)))),h_real(h_join(prefix,"share/flexscript"))),"explicit SDK location");
    h_setenv("FLEXSCRIPT_LIB",0);
    // Both the project driver and the test runner must work with just the
    // installed bundle, outside the source checkout and without PATH changes.
    let projects=h_join(t_work,"project tests");
    h_mkdir(h_join(projects,"tests"));
    h_save(h_join(projects,"flexscript.json"),"{}");
    h_save(h_join(projects,"tests/project.flex"),h_read("tests/tooling/project.flex"));
    h_save(h_join(projects,"tests/cad-project.flex"),h_read("tests/tooling/cad-project.flex"));
    let project_tests=h_wait(h_spawn(h_args(sdk,"test","-v",0,0,0),"",projects));
    if h_status(project_tests) {h_print(2,h_out(project_tests));}
    h_check(project_tests,0,0);t_checks=t_checks+1;
    // Resolve the public crypto import entirely from the installed bundle.
    h_save(source,h_read(h_join(share,"libs/crypto/examples/seal.flex")));
    tl_compile(sdk,source,t_binary,0);
    // The TLS and HTTPS examples must resolve from the installed prefix
    // when the application is copied away from its source directory.
    h_save(source,h_read(h_join(share,"examples/tls-connect.flex")));
    h_compile(sdk,source,t_binary);h_elf(t_binary,1);t_checks=t_checks+1;
    h_save(source,h_read(h_join(share,"examples/https-get.flex")));
    h_compile(sdk,source,t_binary);h_elf(t_binary,1);t_checks=t_checks+1;
    h_save(source,h_read(h_join(share,"examples/https-server.flex")));
    h_compile(sdk,source,t_binary);h_elf(t_binary,1);
    h_check(h_run(h_args(t_binary,"--help",0,0,0,0)),0,0);t_checks=t_checks+1;
    t_assert(h_exists(h_join(share,"tests/https-server/run.sh")) && h_exists(h_join(share,"libs/https/proofs/server.flex")),"bundled HTTPS server verification suite");
    h_compile(sdk,h_join(share,"tools/flexhttps.flex"),t_binary);h_elf(t_binary,1);
    h_check(h_run(h_args(t_binary,"--help",0,0,0,0)),0,0);t_checks=t_checks+1;
    t_assert(h_exists(h_join(share,"libs/https/proofs/all.flex")) && h_exists(h_join(share,"tests/https/run.sh")),"bundled HTTPS verification suite");
    // Load the complete SSH package without a socket or credentials.
    h_save(source,"import \"ssh\"; fn main(){return ssh_authenticated(0) || ssh_verify_key(0,0);}");
    tl_compile(sdk,source,t_binary,0);
    // Resolve the static Git profile and its transform SDK from the bundle.
    h_save(source,"import \"git\"; extend \"git/no-http.flex\"; fn main(){let refs=g_vec_new(32);let rc=git_ls_remote(\"https://127.0.0.1:1/repo\",refs,0);g_vec_free(refs);return rc!=-1 || !g_streq(g_get_err(),\"HTTP(S) remotes require the full flexgit build\");}");
    tl_compile(sdk,source,t_binary,0);h_elf(t_binary,1);
    h_compile(sdk,h_join(share,"libs/ssh/examples/client.flex"),t_binary);h_elf(t_binary,1);t_checks=t_checks+1;
    h_compile(sdk,h_join(share,"libs/ssh/examples/echo-server.flex"),t_binary);h_elf(t_binary,1);t_checks=t_checks+1;
    // Cross-build from the installed tree, without using checkout imports.
    let cross=h_join(t_work,"build-ssh-arm64");
    h_compile(sdk,h_join(share,"scripts/build-ssh-arm64.flex"),cross);
    h_check(h_wait(h_spawn(h_args(cross,sdk,"libs/ssh/examples/client.flex","-o",t_binary,0),"",share)),0,"");
    let arm=h_read(t_binary);
    t_assert(h_file_size>=64 && (load64(arm+16)&0xffffffff)==0xb70003,"bundled SSH ARM64 PIE");
    t_assert(h_exists(h_join(share,"tests/ssh/arm64-proof.flex")),"bundled SSH ARM64 contracts");
    // Both agent JSON backends and the example must work from the bundle.
    h_ok(h_args(agent_tests,"--compiler",sdk,"--mode","all",h_join(share,"libs/agent/tests")));t_checks=t_checks+1;
    h_save(source,h_read(h_join(share,"libs/agent/examples/offline.flex")));
    h_check(h_run(h_args(sdk,"run","--restricted",source,0,0)),0,"The product is 42\n");t_checks=t_checks+1;
    // Both native Codex entry points resolve from the installed bundle.
    // No credential file or external service is needed for this smoke test.
    h_save(source,h_read(h_join(share,"libs/agent/examples/codex.flex")));
    h_compile(sdk,source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    h_save(source,"import \"agent/codex/host.flex\"; fn main(){let c=codex_client(\"fixture\",\"account\",\"auto\");if !c {return 1;}return codex_free(c);}");
    tl_compile(sdk,source,t_binary,0);
    t_assert(h_exists(h_join(share,"docs/game-multiplayer.md")),"multiplayer guide bundled");
    t_assert(h_exists(h_join(share,"libs/game/net/host.js")) && h_exists(h_join(share,"libs/game/net/client.js")),"game socket adapters bundled");
    t_assert(h_equal(h_read("libs/webrtc/web.js"),h_read(h_join(share,"libs/webrtc/web.js"))) &&
             h_equal(h_read("platform/wasm-host.js"),h_read(h_join(share,"platform/wasm-host.js"))),"installed WebRTC and Wasm adapters");
    h_save(source,"import \"webrtc\"; fn main(){return rtc_available() || rtc_offer(RTC_ORDERED);}");
    tl_compile(sdk,source,t_binary,0);
    h_ok(h_args(sdk,"--target","wasm32",source,"-o",h_join(t_work,"peer.wasm")));
    h_save(source,"import \"game\"; import \"game/socket.flex\"; fn main(){return !game_client(1,1,0) || !game_server(1,1,1,1,0,0);}");
    tl_compile(h_join(second,"bin/flexscript"),source,t_binary,0);
    h_compile(h_join(second,"bin/flexscript"),h_join(share,"examples/relay/run.flex"),t_binary);
    h_check(h_wait(h_spawn(h_args(t_binary,"--compiler",h_join(second,"bin/flexscript"),"--build-only",0,0),"",share)),0,0);
    t_assert(h_exists(h_join(share,"build/relay/relay.wasm")),"installed Relay builds outside the checkout");
    // Run the installed launcher from a writable, unrelated project.
    let project=h_join(t_work,"new game");h_mkdir(project);
    h_save(h_join(project,"my game.flex"),h_read(h_join(share,"examples/online/chase.flex")));
    let online=h_args(sdk,h_join(share,"scripts/play-online.flex"),"my game.flex","--compiler",sdk,"--build-only");
    h_check(h_wait(h_spawn(online,"",project)),0,0);
    t_assert(h_exists(h_join(project,"build/online/game.wasm")),"installed one-file multiplayer game");
    t_assert(h_exists(h_join(share,"libs/game/net/index.html")) && h_exists(h_join(share,"libs/game/net/play.js")),"default multiplayer view bundled");
    t_assert(h_exists(h_join(second,"share/flexscript/docs/game.md")),"game documentation bundled");
    let ragdoll=h_join(second,"share/flexscript/examples/seta/ragdoll.seta");
    let adapter=h_join(second,"share/flexscript/libs/game/ragdoll-platform.flex");
    h_ok(h_args(h_join(second,"bin/flexscript"),"--platform",adapter,ragdoll,"-o",t_binary));
    h_ok(h_args(t_binary,0,0,0,0,0));t_checks=t_checks+1;
    h_save(source,"import \"game/fracture-mesh.flex\"; import \"game/spatial.flex\"; fn main(){return !fracture_shapes(fracture_grid(3,2,1),2) || !fracture_mesher() || !game_spatial(game_solids(4),4,1000,4);}");
    tl_compile(h_join(second,"bin/flexscript"),source,t_binary,0);
    h_save(source,"import \"game/native.flex\"; fn main(){return !game_view();}");
    tl_compile(h_join(second,"bin/flexscript"),source,t_binary,0);
    h_save(source,h_read(h_join(second,"share/flexscript/examples/web-services/tools.flex")));
    h_compile(h_join(second,"bin/flexscript"),source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    h_save(source,h_read(h_join(second,"share/flexscript/examples/web-services/sync.flex")));
    h_compile(h_join(second,"bin/flexscript"),source,t_binary);h_elf(t_binary,0);t_checks=t_checks+1;
    t_assert(h_equal(h_read("libs/monolith/sync-store.js"),h_read(h_join(second,"share/flexscript/libs/monolith/sync-store.js"))),"bundled sync store");
    h_setenv("FLEXSCRIPT_LIB",original);return t_done();
}
fn main(argc,argv) {return t_entry(argc,argv);}
