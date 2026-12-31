// Explicit, portable subset for applications using their own renderer and hosts.
// Run from the Flexscript root. No compiler or repository discovery.
import "lib/json.flex";
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==2 || (argc==3 && h_equal(load64(argv+16),"--check")),"Usage: sync-game PLATFORM-DIRECTORY [--check]");
    let target=load64(argv+8);let checking=argc==3;
    h_assert(h_isdir(target),"Platform directory must exist");
    let sources=h_args("game/loop.flex","game/input.flex","game/audio.flex","game/multiplayer.flex","game/world/origin.flex","render/sun.flex");
    h_add(sources,"game/replay.flex");h_add(sources,"game/spatial-audio.flex");
    h_add(sources,"game/net/records.flex");h_add(sources,"game/net/authority.flex");
    h_add(sources,"game/net/replica.flex");h_add(sources,"game/online.flex");h_add(sources,"game/net/view.flex");
    h_add(sources,"math/fixed3.flex");h_add(sources,"game/vector.flex");h_add(sources,"game/controller.flex");
    h_add(sources,"game/scene.flex");h_add(sources,"game/spatial.flex");h_add(sources,"game/fracture.flex");
    h_add(sources,"game/fracture-volume.flex");h_add(sources,"game/fracture-mesh.flex");
    h_add(sources,"game/physics.flex");
    h_add(sources,"game/destruction.flex");
    h_add(sources,"game/destruction/body.flex");
    h_add(sources,"game/destruction/contact.flex");
    h_add(sources,"game/destruction/fracture.flex");
    h_add(sources,"game/destruction/ground.flex");
    h_add(sources,"game/destruction/simulation.flex");
    h_add(sources,"game/destruction/soil.flex");
    h_add(sources,"game/destruction/solid.flex");
    h_add(sources,"game/destruction/solve.flex");
    h_add(sources,"game/destruction/steps.flex");
    h_add(sources,"game/destruction/support.flex");
    h_add(sources,"game/destruction/world.flex");
    h_add(sources,"physics/articulation.flex");h_add(sources,"physics/api.flex");h_add(sources,"physics/solver.flex");
    h_add(sources,"physics/color.flex");h_add(sources,"physics/collision.flex");h_add(sources,"physics/convex.flex");
    h_add(sources,"physics/epa.flex");h_add(sources,"physics/precise.flex");h_add(sources,"physics/layout.flex");
    h_add(sources,"physics/math.flex");
    h_add(sources,"lib/f32.flex");h_add(sources,"lib/f64.flex");h_add(sources,"lib/gpu.flex");h_add(sources,"lib/lowering.flex");
    h_add(sources,"game/ragdoll.flex");h_add(sources,"game/ragdoll-platform.flex");h_add(sources,"game/ragdoll.seta");
    h_add(sources,"render/geometry/residency.flex");h_add(sources,"render/geometry/attributes.flex");
    h_add(sources,"render/geometry/clusters.flex");h_add(sources,"render/geometry/transform.flex");
    h_add(sources,"render/geometry/pages.flex");h_add(sources,"render/geometry/hierarchy.flex");
    h_add(sources,"render/shaders/atmosphere-weather.seta");
    let meta=j_object();let files=j_object();let i=0;
    j_set(meta,"source",j_string("https://github.com/J45k4/flexscript"));
    j_set(meta,"snapshot",j_string("SHA256 per file after relocating lib/ dependencies to the platform root."));
    j_set(meta,"files",files);
    while i<h_count(sources) {
        let name=h_at(sources,i);let source=h_join("libs",name);
        if h_starts(name,"lib/") {source=name;name=name+4;}
        let dest=h_join(target,name);let content=h_read(source);
        if h_equal(name,"physics/math.flex") {content=h_replace(content,"../../lib/f32.flex","../f32.flex");}
        let bytes=h_len(content);let digest=h_sha_bytes(content,bytes);
        j_set(files,name,j_string(digest));
        if checking {h_assert(h_equal(digest,h_sha(dest)),h_cat("Game snapshot differs: ",name));}
        else {h_mkdir(h_dir(dest));h_save_bytes(dest,content,bytes,420);}
        i=i+1;
    }
    let file=h_join(target,"game-provenance.json");
    if checking {h_assert(h_equal(j_dump(j_parse(h_read(file))),j_dump(meta)),"Game provenance differs");}
    else {j_save(file,meta);}
    h_print(1,"Game library snapshot verified.\n");return 0;
}
