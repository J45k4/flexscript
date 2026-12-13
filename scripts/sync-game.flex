// Explicit, portable subset for applications using their own renderer and hosts.
// Run from the Flexscript root. No compiler or repository discovery.
import "lib/json.flex";
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==2 || (argc==3 && h_equal(load64(argv+16),"--check")),"Usage: sync-game PLATFORM-DIRECTORY [--check]");
    let target=load64(argv+8);let checking=argc==3;
    h_assert(h_isdir(target),"Platform directory must exist");
    let sources=h_args("game/loop.flex","game/input.flex","game/audio.flex","game/multiplayer.flex","game/world/origin.flex","render/sun.flex");
    h_add(sources,"render/geometry/residency.flex");h_add(sources,"render/geometry/attributes.flex");
    h_add(sources,"render/geometry/clusters.flex");h_add(sources,"render/geometry/transform.flex");
    h_add(sources,"render/geometry/pages.flex");h_add(sources,"render/geometry/hierarchy.flex");
    h_add(sources,"render/shaders/atmosphere-weather.seta");
    let meta=j_object();let files=j_object();let i=0;
    j_set(meta,"source",j_string("https://github.com/J45k4/flexscript"));
    j_set(meta,"snapshot",j_string("Flexscript source snapshot. Paths relative to libs/. SHA256 per file, no rewrites."));
    j_set(meta,"files",files);
    while i<h_count(sources) {
        let name=h_at(sources,i);let source=h_join("libs",name);let dest=h_join(target,name);
        let content=h_read(source);let bytes=h_file_size;let digest=h_sha_bytes(content,bytes);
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
