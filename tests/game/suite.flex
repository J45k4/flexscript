import "../../scripts/lib/build.flex";
// Exercise the standalone layout in an empty directory outside this tree.
// Check every manifest after all writes so shared files must agree.
fn game_test_snapshot(compiler) {
    let dest=h_temp();
    let names=h_args("sync-gui","sync-render","sync-game",0,0,0);
    let i=0;
    while i<h_count(names) {
        let name=h_at(names,i);let tool=h_join(dest,name);
        h_compile(compiler,h_cat3("scripts/",name,".flex"),tool);
        h_ok(h_args(tool,dest,0,0,0,0));i=i+1;
    }
    i=0;
    while i<h_count(names) {
        h_ok(h_args(h_join(dest,h_at(names,i)),dest,"--check",0,0,0));i=i+1;
    }
    let source=h_join(dest,"standalone.flex");let binary=h_join(dest,"standalone");
    h_save(source,"import \"render.flex\"; import \"game/loop.flex\"; import \"game/multiplayer.flex\"; import \"render/geometry/residency.flex\"; fn main(){let m=alloc(64);return render_identity(m)!=m || game_ticks_due(1000000,60)!=60 || gp_limit(0)!=2048 || !game_server(1,2,2,2,30,0);}");
    h_compile(compiler,source,binary);h_ok(h_args(binary,0,0,0,0,0));
    h_save(source,"import \"game/fracture-mesh.flex\"; import \"game/spatial.flex\"; import \"game/spatial-audio.flex\"; fn main(){let m=sa_create(24000,8);let p=game_vector(alloc(24),0,0,-3430);let c=sa_clip(alloc(8),4,24000,-1);return !sa_emit(sa_emitter(m,c,p,800,1000,3)) || sa_pending(m)!=1 || !fracture_shapes(fracture_grid(3,2,1),2) || !fracture_mesher() || !game_spatial(game_solids(4),4,1000,4);}");
    h_compile(compiler,source,binary);h_ok(h_args(binary,0,0,0,0,0));
    h_save(source,"import \"game/destruction.flex\"; fn main(){let d=destruction_create(4);return !destruction_begin_box(d,2000,2000,2000,4,42) || destruction_prepare(d,64)!=1 || destruction_count(d)!=4;}");
    h_compile(compiler,source,binary);h_ok(h_args(binary,0,0,0,0,0));
    h_save(source,h_read("examples/online/chase.flex"));
    h_compile(compiler,source,binary);h_ok(h_args(binary,0,0,0,0,0));
    // Both imports in the example must work from the exported tree.
    let example=h_join(dest,"example.seta");
    h_save(example,h_read("examples/seta/ragdoll.seta"));
    h_ok(h_args(compiler,"--platform",h_join(dest,"game/ragdoll-platform.flex"),example,"-o",binary));
    h_ok(h_args(binary,0,0,0,0,0));
    h_remove(dest);return 0;
}
fn game_test_pair(compiler,name) {
    let source=h_cat3("tests/game/",name,".flex");
    let out=h_cat("build/game/",name);
    h_compile(compiler,source,out);
    h_ok(h_args(out,0,0,0,0,0));
    h_ok(h_args(compiler,"--target","wasm32",source,"-o",h_cat(out,".wasm")));
    return 0;
}
fn game_test_seta(compiler) {
    let platform="libs/game/ragdoll-platform.flex";let source="tests/game/ragdoll.seta";
    let out="build/game/ragdoll-actor";
    h_ok(h_args(compiler,"--platform",platform,source,"-o",out));
    h_ok(h_args(out,0,0,0,0,0));
    // The restricted VM uses software floating point for the solver.
    let vm=h_args(compiler,"run","--restricted","--jit","--fuel=8000000000","--timeout-ms=120000");
    h_add(vm,"--platform");h_add(vm,platform);h_add(vm,source);
    let timeout=h_timeout;h_timeout=130000;h_ok(vm);h_timeout=timeout;
    let wasm=h_args(compiler,"--platform",platform,"--target","wasm32",source);
    h_add(wasm,"-o");h_add(wasm,h_cat(out,".wasm"));h_ok(wasm);
    return 0;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    let compiler=b_option(argc,argv,"--compiler",0);
    h_assert(compiler,"Use scripts/test-game.flex to select a compiler");
    h_mkdir("build/game");
    game_test_pair(compiler,"multiplayer");
    game_test_pair(compiler,"online");
    h_compile(compiler,"tests/game/net-peer.flex","build/game/net-peer");
    h_compile(compiler,"examples/relay/run.flex","build/game/run-relay");
    h_ok(h_args("build/game/run-relay","--compiler",compiler,"--build-only",0,0));
    h_print(1,h_out(h_ok(h_args("bun","tests/game/multiplayer.mjs",0,0,0,0))));
    h_ok(h_args(compiler,"scripts/play-online.flex","examples/online/chase.flex","--compiler",compiler,"--build-only"));
    h_print(1,h_out(h_ok(h_args("bun","tests/game/online.mjs",0,0,0,0))));
    // The portable runtime and socket client do not need native GUI callbacks.
    let opt=1;while opt<argc {
        if h_equal(load64(argv+opt*8),"--multiplayer") {return 0;}
        opt=opt+1;
    }
    let stages=h_args("glsl","glsl-es","wgsl",0,0,0);
    let stage=0;
    while stage<3 {
        let target=h_at(stages,stage);
        h_ok(h_args(compiler,"--target",target,"libs/render/shaders/atmosphere-weather.seta","-o",h_cat("build/game/weather.",target)));
        stage=stage+1;
    }
    game_test_snapshot(compiler);
    game_test_pair(compiler,"core");
    game_test_pair(compiler,"destruction");
    game_test_pair(compiler,"spatial-audio");
    game_test_pair(compiler,"ragdoll");
    game_test_seta(compiler);
    h_ok(h_args("bun","tests/game/wasm.js",0,0,0,0));
    h_print(1,"Standalone snapshots, weather shaders, game engine and SetaScript ragdolls passed on native and Wasm.\n");
    return 0;
}
