// Standalone applications vendor a pinned library snapshot, like sync-gui.
import "lib/json.flex";
fn main(argc,argv) {
    h_environment(argc,argv);h_assert(argc==2 || (argc==3 && h_equal(load64(argv+16),"--check")),"Usage: sync-render PLATFORM-DIRECTORY [--check]");
    let target=load64(argv+8);let checking=argc==3;h_assert(h_isdir(target),"Platform directory must exist");
    let sources=h_args("libs/render.flex","libs/render/device.flex","libs/render/numeric.flex","libs/render/camera.flex","libs/render/scene.flex","lib/ffi-words.flex");
    h_add(sources,"libs/render/orbit.flex");h_add(sources,"libs/render/studio.flex");h_add(sources,"libs/render/capture.flex");h_add(sources,"lib/f64.flex");
    h_add(sources,"libs/render/shaders/water-vertex.seta");h_add(sources,"libs/render/shaders/water-fragment.seta");h_add(sources,"libs/render/shaders/atmosphere-vertex.seta");h_add(sources,"libs/render/shaders/atmosphere-fragment.seta");
    h_add(sources,"libs/render/mesh.flex");h_add(sources,"libs/render/matrix.flex");
    h_add(sources,"libs/render/targets.flex");h_add(sources,"libs/render/pipeline.flex");
    h_add(sources,"libs/render/vr.flex");
    h_add(sources,"libs/render/view.flex");
    h_add(sources,"libs/render/ui.flex");h_add(sources,"libs/render/sketch.flex");
    h_add(sources,"libs/render/webgpu.flex");h_add(sources,"libs/render/shaders-compiled.flex");
    h_add(sources,"lib/native.flex");h_add(sources,"lib/ffi-words-call.flex");h_add(sources,"libs/math/fixed3.flex");
    h_add(sources,"lib/platform/host.flex");h_add(sources,"lib/platform/desktop.flex");h_add(sources,"lib/ffi.flex");
    let files=j_object();let i=0;while i<h_count(sources) {
        let source=h_at(sources,i);let prefix=5;if h_starts(source,"lib/") {prefix=4;}
        let name=h_slice(source+prefix,h_len(source)-prefix);
        let content=h_read(source);let original=h_sha_bytes(content,h_len(content));
        if h_equal(source,"libs/render/scene.flex") {content=h_replace(content,"../../lib/ffi-words.flex","../ffi-words.flex");}
        if h_equal(source,"libs/render/orbit.flex") {content=h_replace(content,"../../lib/f64.flex","../f64.flex");}
        if h_equal(source,"libs/render/webgpu.flex") {content=h_replace(content,"../../lib/platform/","../platform/");}
        let digest=h_sha_bytes(content,h_len(content));let entry=j_object();
        j_set(entry,"upstreamPath",j_string(source));j_set(entry,"upstreamSha256",j_string(original));j_set(entry,"sha256",j_string(digest));j_set(files,name,entry);
        let dest=h_join(target,name);if checking {h_assert(h_equal(digest,h_sha(dest)),h_cat("Renderer snapshot differs: ",name));}
        else {h_mkdir(h_dir(dest));h_save(dest,content);}i=i+1;
    }
    let meta=j_object();j_set(meta,"library",j_string("Flexscript libs/render"));j_set(meta,"source",j_string("https://github.com/J45k4/flexscript"));j_set(meta,"snapshot",j_string("SHA256 pins each file before and after relocating lib/ imports to the platform root."));j_set(meta,"files",files);
    let provenance=h_join(target,"render-library-provenance.json");if checking {h_assert(h_equal(j_dump(j_parse(h_read(provenance))),j_dump(meta)),"Renderer provenance differs");}else {j_save(provenance,meta);}
    h_print(1,"Renderer library snapshot verified.\n");return 0;
}
