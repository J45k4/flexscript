import "lib/build.flex";
import "../libs/render/shaders-compiled.flex";
fn test_engine(compiler,argc,argv) {
    let timeout=h_timeout;h_timeout=120000;
    let binary="build/render/test-engine";
    h_ok(h_args(compiler,"tests/render/engine.flex","-o",binary,0,0));
    let args=h_args(binary,"--check-film",compiler,0,0,0);let i=1;let web=0;let rays=0;let gpu=0;
    let scene=h_args("build/render/test-ray-kitchen",0,0,0,0,0);
    while i<argc {
        let arg=load64(argv+i*8);
        if h_equal(arg,"--gpu") || h_equal(arg,"--engine-gl") {h_add(args,"--gpu");gpu=1;}
        if h_equal(arg,"--window") {h_add(args,"--window");h_add(scene,"--window");}
        if h_equal(arg,"--rays") {h_add(args,"--rays");rays=1;}
        if h_equal(arg,"--film") {h_add(args,"--film");}
        if h_equal(arg,"--engine-rdna") {h_add(args,"--rdna");}
        if h_equal(arg,"--benchmark") {h_add(args,"--benchmark");}
        if h_equal(arg,"--web") {web=1;}
        i=i+1;
    }
    h_print(1,h_out(h_ok(args)));
    let people="build/render/test-human";
    h_ok(h_args(compiler,"tests/render/human.flex","-o",people,0,0));
    let profile="build/render/reference.human";
    h_print(1,h_out(h_ok(h_args(people,"--profile",profile,0,0,0))));
    let lib=h_cat("FLEXSCRIPT_LIB=",h_real("libs"));
    let build=h_args("env",lib,compiler,"examples/render/orrery.flex","-o","build/render/orrery");
    h_ok(build);
    h_ok(h_args("env",lib,compiler,"examples/render/kitchen.flex","-o","build/render/kitchen"));
    h_ok(h_args("env",lib,compiler,"examples/render/materials.flex","-o","build/render/materials"));
    h_ok(h_args("env",lib,compiler,"examples/render/glass.flex","-o","build/render/glass"));
    if gpu {h_ok(h_args("build/render/materials","build/render/materials.png","build/render/stock.png",0,0,0));}
    if rays {
        h_ok(h_args("env",lib,compiler,"tests/render/ray-kitchen.flex","-o",h_at(scene,0)));
        h_print(1,h_out(h_ok(scene)));
    }
    h_ok(h_args("env",lib,compiler,"examples/render/impact.flex","-o","build/render/impact"));
    h_ok(h_args("env",lib,compiler,"examples/render/atelier.flex","-o","build/render/atelier"));
    if web {
        let packer="build/render/orrery-page";
        h_ok(h_args(compiler,"examples/render/orrery-page.flex","-o",packer,0,0));
        h_print(1,h_out(h_ok(h_args(packer,"--compiler",compiler,0,0,0))));
        h_print(1,h_out(h_ok(h_args("node","tests/render/web.mjs","build/render/orrery.wasm",0,0,0))));
        packer="build/render/kitchen-page";
        h_ok(h_args(compiler,"examples/render/kitchen-page.flex","-o",packer,0,0));
        h_print(1,h_out(h_ok(h_args(packer,"--compiler",compiler,0,0,0))));
        h_print(1,h_out(h_ok(h_args("node","tests/render/kitchen.mjs","build/render/kitchen.wasm",0,0,0))));
        packer="build/render/impact-page";
        h_ok(h_args(compiler,"examples/render/impact-page.flex","-o",packer,0,0));
        h_print(1,h_out(h_ok(h_args(packer,"--compiler",compiler,0,0,0))));
        h_print(1,h_out(h_ok(h_args("node","tests/render/impact.mjs","build/render/impact.wasm",0,0,0))));
        packer="build/render/atelier-page";
        h_ok(h_args(compiler,"examples/render/atelier-page.flex","-o",packer,0,0));
        h_print(1,h_out(h_ok(h_args(packer,"--compiler",compiler,0,0,0))));
        h_print(1,h_out(h_ok(h_args("node","tests/render/atelier.mjs","build/render/atelier.wasm",profile,0,0))));
        h_ok(h_args(compiler,"--target","wasm32","tests/render/programs-web.flex","-o","build/render/programs.wasm"));
        h_print(1,h_out(h_ok(h_args("node","tests/render/programs.mjs","build/render/programs.wasm",0,0,0))));
    }
    h_timeout=timeout;
    return 1;
}
fn main(argc,argv) {
    h_environment(argc,argv);let compiler=b_option(argc,argv,"--compiler","flexscript");h_mkdir("build/render");
    let names=h_args("custom-vertex","custom-fragment","depth-vertex","depth-fragment",0,0);
    let effects=h_args("water-vertex","water-fragment","atmosphere-vertex","atmosphere-fragment",0,0);
    let targets=h_args("glsl","glsl-es","wgsl",0,0,0);let i=0;
    // Keep every shipped shader in sync with its versioned SetaScript source.
    let builtins=h_args("studio-vertex","studio-fragment","ui-quad-vertex","ui-quad-fragment","atlas-quad-vertex","atlas-quad-fragment");
    h_add(builtins,"sketch-vertex");h_add(builtins,"sketch-fragment");
    h_add(builtins,"engine-vertex");h_add(builtins,"engine-fragment");h_add(builtins,"engine-post");
    h_add(builtins,"engine-bright");h_add(builtins,"engine-blur");h_add(builtins,"engine-sky");
    h_add(builtins,"engine-depth");
    while i<h_count(builtins) {
        let name=h_at(builtins,i);
        let source=h_cat3("libs/render/shaders/",name,".seta");
        let j=0;
        while j<h_count(targets) {
            let target=h_at(targets,j);
            let path=h_cat3("build/render/",name,h_cat(".",target));
            h_ok(h_args(compiler,"--target",target,source,"-o",path));
            let embedded=render_shader_glsl(i);
            if j==1 {embedded=render_shader_gles(i);}
            if j==2 {embedded=render_shader_wgsl(i);}
            h_assert(h_equal(h_read(path),embedded),h_cat("stale embedded shader: ",path));
            j=j+1;
        }
        i=i+1;
    }
    i=0;
    while i<8 {
        let name=0;let source=0;
        if i>=4 {name=h_at(effects,i-4);source=h_cat3("libs/render/shaders/",name,".seta");}
        else {name=h_at(names,i);source=h_cat3("examples/render/",name,".seta");}
        let j=0;while j<3 {let target=h_at(targets,j);let dest=h_cat3("build/render/",name,h_cat(".",target));
            h_ok(h_args(compiler,"--target",target,source,"-o",dest));j=j+1;
        }i=i+1;
    }
    h_ok(h_args(compiler,"tests/render/core.flex","-o","build/render/test-core",0,0));
    let args=h_args("build/render/test-core",0,0,0,0,0);i=1;while i<argc {if h_equal(load64(argv+i*8),"--gpu") {h_add(args,"--gpu");}i=i+1;}
    h_print(1,h_out(h_ok(args)));
    h_ok(h_args(compiler,"tests/render/vr.flex","-o","build/render/test-vr",0,0));
    let vr_args=h_args("build/render/test-vr",0,0,0,0,0);i=1;while i<argc {if h_equal(load64(argv+i*8),"--gpu") {h_add(vr_args,"--gpu");}i=i+1;}
    h_print(1,h_out(h_ok(vr_args)));
    h_ok(h_args(compiler,"examples/render/scene.flex","-o","build/render/demo",0,0));
    test_engine(compiler,argc,argv);return 0;
}
