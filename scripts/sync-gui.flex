// Run from the Flexscript root. A standalone app vendors this library snapshot;
// updates originate here, never in the application's platform copy.
import "lib/json.flex";
// Include just the transitive imports of gui.flex. The optional drawing
// library and the application's presentation code are separate.
fn gui_sources() {
    let names=h_args("gui.flex","gui/window.flex","gui/canvas.flex","gui/gl.flex","gui/metrics.flex","gui/platform.flex");
    h_add(names,"gui/presentation.flex");h_add(names,"gui/wait.flex");
    h_add(names,"gui/backends/windows/refresh.flex");
    h_add(names,"gui/clipboard.flex");h_add(names,"gui/text-input.flex");
    h_add(names,"gui/renderer/gl.flex");h_add(names,"gui/text/atlas.flex");
    h_add(names,"gui/text/font.flex");h_add(names,"gui/text/shaping.flex");h_add(names,"gui/text/carets.flex");
    let wayland=h_args("client","clipboard","cursor","display","gui","ime");
    h_add(wayland,"input");h_add(wayland,"keyboard");h_add(wayland,"presentation");
    h_add(wayland,"protocols");h_add(wayland,"sdl-observer");h_add(wayland,"toplevel");
    h_add(wayland,"client-callback");h_add(wayland,"input-callback");h_add(wayland,"sdl-observer-callback");
    let i=0;
    while i<h_count(wayland) {
        h_add(names,h_cat3("gui/backends/wayland/",h_at(wayland,i),".flex"));i=i+1;
    }
    h_add(names,"bytes.flex");h_add(names,"ffi.flex");h_add(names,"ffi-words.flex");h_add(names,"ffi-words-call.flex");h_add(names,"native.flex");
    h_add(names,"platform/host.flex");h_add(names,"platform/desktop.flex");
    return names;
}
fn main(argc,argv) {
    h_environment(argc,argv);
    h_assert(argc==2 || (argc==3 && h_equal(load64(argv+16),"--check")),"Usage: sync-gui PLATFORM-DIRECTORY [--check]");
    let target=load64(argv+8);let checking=argc==3;
    h_assert(h_isdir(target),"Platform directory must already exist");
    let files=j_object();let names=gui_sources();let index=0;
    while index<h_count(names) {
        let name=h_at(names,index);let source=h_join("lib",name);
        if h_starts(name,"gui") {source=h_join("libs",name);}
        let dest=h_join(target,name);let content=h_read(source);
        // The standalone layout puts lib/ modules alongside gui.flex.
        if h_starts(name,"gui/") {
            content=h_replace(content,"import \"../../../../lib/","import \"../../../");
            content=h_replace(content,"import \"../../../lib/","import \"../../");
            content=h_replace(content,"import \"../../lib/","import \"../");
        }
        let digest=h_sha_bytes(content,h_len(content));
        j_set(files,name,j_string(digest));
        if checking {h_assert(h_equal(digest,h_sha(dest)),h_cat("GUI snapshot differs: ",name));}
        else {h_mkdir(h_dir(dest));h_save(dest,content);}
        index=index+1;
    }
    let metadata=j_object();j_set(metadata,"library",j_string("Flexscript libs/gui"));
    j_set(metadata,"source",j_string("https://github.com/J45k4/flexscript"));
    j_set(metadata,"snapshot",j_string("SHA256 pins each file after relocating lib/ imports to the platform root."));
    j_set(metadata,"files",files);let provenance=h_join(target,"gui-provenance.json");
    if checking {
        let stored=j_parse(h_read(provenance));
        h_assert(h_equal(j_dump(stored),j_dump(metadata)),"GUI provenance differs; sync the snapshot");
    }else {j_save(provenance,metadata);}
    h_print(1,"GUI library snapshot verified.\n");return 0;
}
